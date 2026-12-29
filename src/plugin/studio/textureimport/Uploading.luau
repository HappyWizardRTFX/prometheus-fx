--!strict
-- Uploads an image to Roblox.
local Helpers = require(script.Parent.Helpers)
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Context = require(script.Parent.Context)

local Uploading = {}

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

	return "Upload unavailable or failed. Use Studio's Asset Manager. " .. ErrorText.clean(failure)
end

-- Creates upload.
function Uploading.create(images: Context.Context)
	local captureUpload = images.captureUpload
	local ports = images.ports
	local notify = images.notify
	local updateRecord = images.updateRecord
	local current = images.current
	local live = images.live

	local function upload(): boolean
		local entry = current()
		if
			images.closed
			or not images.active
			or images.busy
			or images.restoring
			or not entry
			or entry.assetId
		then
			return false
		end

		images.busy = true
		local token = images.generation
		local destination = if captureUpload then captureUpload() else nil
		local sources = if destination then images.members() else nil

		local function ownsUpload(): boolean
			return live(token) and current() == entry
		end

		images.status = if entry.createdAssetId
			then "Checking the uploaded image..."
			else "Uploading the selected image..."

		notify()
		task.spawn(function()
			local decoded: any = nil
			local refusal: string? = nil
			local ok, failure = pcall(function(): boolean
				local id = entry.createdAssetId
				if not id then
					decoded = Helpers.decode(entry, ports)
					assert(decoded, "Image decoding is unavailable")

					if not ownsUpload() then
						return false
					end

					local answered, result, rawId = pcall(ports.upload, decoded, entry.name)
					if not answered then
						refusal = describeRefusedUpload(result)
						error(result, 0)
					end

					id = tonumber(rawId)
					assert(
						result == Enum.CreateAssetResult.Success
							and id
							and id > 0
							and id <= 9007199254740991
							and id % 1 == 0,
						"Upload returned no successful asset ID"
					)

					if images.closed or not table.find(images.entries, entry) then
						return false
					end

					entry.createdAssetId = id
				end

				if images.closed or not table.find(images.entries, entry) then
					return false
				end

				local uploadedUri = "rbxassetid://" .. string.format("%.0f", id :: number)
				assert(ports.accessible(uploadedUri), "Uploaded image is not yet accessible")

				if not ownsUpload() then
					if not images.closed and table.find(images.entries, entry) then
						entry.assetId = id
						updateRecord(entry, id, id, entry.flipbook)
					end
				else
					if destination then
						local applied, issue = destination(id :: number, entry.flipbook, ownsUpload)

						if images.closed or not table.find(images.entries, entry) then
							return false
						end

						if not applied then
							updateRecord(entry, id, nil, entry.flipbook)
							images.status = "Image uploaded. "
								.. (issue or "Click Upload to try applying it again.")
							return false
						end
					end

					entry.assetId = id
					local message: string

					if sources then
						local clean, issue = images.preview.restore(sources, Helpers.texture(entry))
						message = if clean
							then "Uploaded and applied: " .. uploadedUri
							else issue or "Stop try-on to show the uploaded image."
					else
						message = "Uploaded image: " .. uploadedUri .. ". Copy the ID to use it permanently."
					end

					local saved = updateRecord(entry, id, id, entry.flipbook)

					if ownsUpload() then
						images.status = if saved
							then message
							else message .. " Studio could not save the ID to From Disk."
					end
				end

				return true
			end)

			Helpers.destroy(decoded)

			if
				not ok
				and not images.closed
				and entry.createdAssetId
				and not entry.assetId
				and table.find(images.entries, entry)
			then
				updateRecord(entry, entry.createdAssetId, nil, entry.flipbook)
			end

			if not ok and live(token) and current() == entry then
				images.status = if entry.createdAssetId
					then string.format(
						"Image created (rbxassetid://%.0f). Click Upload to check availability again.",
						entry.createdAssetId
					)
					else refusal
						or "Upload unavailable or failed. Use Studio's Asset Manager. "
							.. ErrorText.clean(failure)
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
