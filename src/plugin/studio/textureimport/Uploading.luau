--!strict
-- Uploads the selected images to Roblox, one after another.
local Helpers = require(script.Parent.Helpers)
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Context = require(script.Parent.Context)

local Uploading = {}

local UPLOAD_FAILED = "Upload unavailable or failed. Use Studio's Asset Manager. "

local PERMISSION_ASKED = "Studio needs your permission to upload images. Click Allow in its window, then click Upload again. "
	.. "You can change the answer in Plugins > Manage Plugins with the Asset Creation switch."

-- Studio raises an error, not a result, when uploads need permission. For a plugin
-- from the Creator Store the call that opens the permission window fails at once.
local function describeRefusedUpload(failure: any): string
	local text = tostring(failure)

	if string.find(text, Helpers.LOCAL_UPLOAD_SETTING, 1, true) then
		return Helpers.PERMISSION_BLOCKED
	end

	local lowered = string.lower(text)

	for _, sign in { "permission", "notallowed", "not allowed", "prompted" } do
		if string.find(lowered, sign, 1, true) then
			return PERMISSION_ASKED
		end
	end

	return UPLOAD_FAILED .. ErrorText.clean(failure)
end

-- What happened to one image. A stop means Roblox would refuse the next image too.
type Outcome = { uploaded: boolean, applied: boolean?, message: string?, stop: boolean? }

-- One press of Upload. Only the last selected image goes on the emitter.
type Job = {
	destination: Context.UploadDestination?,
	sources: { Instance }?,
	last: Context.Entry,
	ownsLast: () -> boolean,
	alone: boolean,
}

local function saysToWait(text: string): boolean
	local lowered = string.lower(text)

	for _, sign in { "rate limit", "ratelimit", "too many", "429", "try again later" } do
		if string.find(lowered, sign, 1, true) then
			return true
		end
	end

	return false
end

-- Creates the image on Roblox, unless an earlier press already created it.
local function createAsset(images: Context.Context, entry: Context.Entry, job: Job): (number?, Outcome?)
	if entry.createdAssetId then
		return entry.createdAssetId, nil
	end

	local decoded: any = nil
	local answered, result, rawId = false, nil :: any, nil :: any
	local ready, failure = pcall(function()
		decoded = Helpers.decode(entry, images.ports)
		assert(decoded, "Image decoding is unavailable")
	end)

	if ready then
		-- Another choice made while the image was prepared cancels a single upload.
		if images.closed or (job.alone and not job.ownsLast()) then
			Helpers.destroy(decoded)
			return nil, { uploaded = false }
		end

		answered, result, rawId = pcall(images.ports.upload, decoded, entry.name)
	end

	Helpers.destroy(decoded)

	if not ready then
		return nil, { uploaded = false, message = UPLOAD_FAILED .. ErrorText.clean(failure) }
	end

	if not answered then
		return nil, { uploaded = false, message = describeRefusedUpload(result), stop = true }
	end

	local id = tonumber(rawId)

	if
		result ~= Enum.CreateAssetResult.Success
		or not id
		or id <= 0
		or id > 9007199254740991
		or id % 1 ~= 0
	then
		local reason = if type(rawId) == "string"
				and rawId ~= ""
				and not id
			then rawId
			else "Upload returned no successful asset ID"

		return nil,
			{
				uploaded = false,
				message = UPLOAD_FAILED .. ErrorText.clean(reason),
				stop = result == Enum.CreateAssetResult.PermissionDenied or saysToWait(reason),
			}
	end

	entry.createdAssetId = id
	return id, nil
end

local function applyToEmitter(images: Context.Context, entry: Context.Entry, id: number, job: Job): Outcome
	local uploadedUri = "rbxassetid://" .. string.format("%.0f", id)

	if job.destination then
		local applied, issue = job.destination(id, entry.flipbook, job.ownsLast)

		if images.closed or not table.find(images.entries, entry) then
			return { uploaded = false }
		end

		if not applied then
			if not entry.assetId then
				images.updateRecord(entry, id, nil, entry.flipbook)
			end

			return {
				uploaded = false,
				applied = false,
				message = if entry.assetId
					then "Could not apply to emitter. " .. (issue or "Click Use on emitter to try again.")
					else "Image uploaded. " .. (issue or "Click Upload to try applying it again."),
			}
		end
	end

	entry.assetId = id
	local message = "Uploaded image: " .. uploadedUri .. ". Copy the ID to use it permanently."

	if job.sources then
		local clean, issue = images.preview.restore(job.sources, Helpers.texture(entry))
		message = if clean
			then "Uploaded and applied: " .. uploadedUri
			else issue or "Stop try-on to show the uploaded image."
	end

	if not images.updateRecord(entry, id, id, entry.flipbook) then
		message ..= " Studio could not save the ID to From Disk."
	end

	return { uploaded = true, applied = job.destination ~= nil, message = message }
end

local function uploadOne(images: Context.Context, entry: Context.Entry, job: Job): Outcome
	local id, refused = createAsset(images, entry, job)
	if refused then
		return refused
	end

	if images.closed or not table.find(images.entries, entry) then
		return { uploaded = false }
	end

	local assetId = id :: number
	local ok, outcome = pcall(function(): Outcome
		assert(
			images.ports.accessible("rbxassetid://" .. string.format("%.0f", assetId)),
			"Uploaded image is not yet accessible"
		)

		if entry == job.last and job.ownsLast() then
			return applyToEmitter(images, entry, assetId, job)
		end

		if images.closed or not table.find(images.entries, entry) then
			return { uploaded = false }
		end

		entry.assetId = assetId
		local saved = images.updateRecord(entry, assetId, assetId, entry.flipbook)

		return {
			uploaded = true,
			message = if saved then nil else "Studio could not save the ID to From Disk.",
		}
	end)

	if ok then
		return outcome
	end

	if entry.assetId then
		return { uploaded = true }
	end

	if not images.closed and table.find(images.entries, entry) then
		images.updateRecord(entry, assetId, nil, entry.flipbook)
	end

	return {
		uploaded = false,
		message = string.format(
			"Image created (rbxassetid://%.0f). Click Upload to check availability again.",
			assetId
		),
	}
end

-- One line about several images: how many went, what is on the emitter and what failed.
local function describeSeveral(
	total: number,
	uploaded: number,
	applied: string?,
	failed: { { name: string, message: string } },
	stopped: boolean
): string
	local first = failed[1]

	-- The page recognizes these texts and shows how to turn uploads on.
	if
		first
		and (
			first.message == Helpers.PERMISSION_BLOCKED
			or (uploaded == 0 and first.message == PERMISSION_ASKED)
		)
	then
		return first.message
	end

	local parts = {
		if uploaded == total
			then string.format("Uploaded %d image%s.", total, if total == 1 then "" else "s")
			else string.format("Uploaded %d of %d images.", uploaded, total),
	}

	if applied then
		table.insert(parts, string.format("%s is on the emitter.", applied))
	end

	if stopped then
		table.insert(parts, "The rest stay selected.")
	end

	if first then
		local names: { string } = {}

		for _, item in failed do
			table.insert(names, item.name)
		end

		local reason = first.message
		if string.sub(reason, 1, #UPLOAD_FAILED) == UPLOAD_FAILED then
			reason = string.sub(reason, #UPLOAD_FAILED + 1)
		end

		table.insert(parts, string.format("Failed: %s. %s", table.concat(names, ", "), reason))
	end

	return table.concat(parts, " ")
end

-- Creates upload.
function Uploading.create(images: Context.Context)
	local captureUpload = images.captureUpload
	local notify = images.notify
	local current = images.current

	local function uploadSeveral(queue: { Context.Entry }, job: Job)
		local uploaded, stopped = 0, false
		local applied: string? = nil
		local failed: { { name: string, message: string } } = {}

		-- The last selected image may already be on Roblox. It still goes on the emitter.
		local lastId = job.last.assetId
		if lastId and job.destination and job.ownsLast() then
			local outcome = applyToEmitter(images, job.last, lastId, job)

			if outcome.applied then
				applied = job.last.name
			elseif outcome.message then
				table.insert(failed, { name = job.last.name, message = outcome.message })
			end
		end

		for index, entry in queue do
			if images.closed then
				return
			end

			images.status = string.format("Uploading %d of %d...", index, #queue)
			notify()

			local outcome = uploadOne(images, entry, job)

			if outcome.uploaded then
				uploaded += 1
			elseif outcome.message then
				table.insert(failed, { name = entry.name, message = outcome.message })
			end

			if outcome.applied then
				applied = entry.name
			end

			if outcome.stop then
				stopped = true
				break
			end
		end

		images.status = describeSeveral(#queue, uploaded, applied, failed, stopped)
	end

	local function uploadSingle(entry: Context.Entry, job: Job)
		images.status = if entry.createdAssetId
			then "Checking the uploaded image..."
			else "Uploading the selected image..."
		notify()

		local outcome = uploadOne(images, entry, job)

		if outcome.message and (outcome.applied == false or job.ownsLast()) then
			images.status = outcome.message
		end
	end

	local function upload(): boolean
		local entry = current()
		local queue = images.waitingEntries()

		if
			images.closed
			or not images.active
			or images.busy
			or images.restoring
			or not entry
			or #queue == 0
		then
			return false
		end

		images.busy = true
		local token = images.generation
		local destination = if captureUpload then captureUpload() else nil

		local job: Job = {
			destination = destination,
			sources = if destination then images.members() else nil,
			last = entry,
			ownsLast = function()
				return images.live(token) and current() == entry
			end,
			alone = #queue == 1 and queue[1] == entry,
		}

		-- The image for the emitter goes first: the emitter is still the one that was selected.
		local index = table.find(queue, entry)
		if index then
			table.remove(queue, index)
			table.insert(queue, 1, entry)
		end

		task.spawn(function()
			local ok, problem = pcall(function()
				if job.alone then
					uploadSingle(queue[1], job)
				else
					uploadSeveral(queue, job)
				end
			end)

			if not ok and not images.closed then
				images.status = UPLOAD_FAILED .. ErrorText.clean(problem)
			end

			images.busy = false
			images.resumeRefresh()
			notify()
		end)

		return true
	end
	images.upload = upload
end

return Uploading
