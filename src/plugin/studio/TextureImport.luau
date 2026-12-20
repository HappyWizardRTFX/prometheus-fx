--!strict
-- Studio refuses CreateAssetAsync from local plugins until the owner turns this on.
local PERMISSION_BLOCKED =
	'Studio blocks uploads from local plugins. Open File > Studio Settings (Alt+S) > Studio, turn on "Allow Local Plugins To Create Assets", then click Upload again.'
local Http = game:GetService("HttpService")
local Assets = game:GetService("AssetService")
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Platform = require(script.Parent.TexturePlatform)
local Preview = require(script.Parent.TexturePreview)
local Flipbook = require(script.Parent.FlipbookProperties)
local Gallery = require(script.Parent.TextureGalleryStorage)
local Settings = require(script.Parent.SettingsRead)
local Player = require(script.Parent.Parent.Runtime.Player)
local Import = { maximumEntries = Gallery.maximumEntries, maximumBytes = Gallery.maximumBytes }
export type Entry = {
	id: string,
	name: string,
	bytes: number,
	uri: string?,
	file: any,
	image: EditableImage?,
	saved: Gallery.SavedMetadata?,
	missing: boolean?,
	size: Vector2,
	createdAssetId: number?,
	assetId: number?,
	flipbook: Flipbook.Patch?,
}
export type UploadDestination = (number, Flipbook.Patch?, () -> boolean) -> (boolean, string?)
type Removed = { entry: Entry, index: number, diskIndex: number?, selected: boolean }
local function destroy(object: any)
	if object then
		pcall(function()
			object:Destroy()
		end)
	end
end
local function texture(entry: Entry): Preview.Texture
	if entry.uri and entry.uri ~= "" then
		return entry.uri
	end
	local image = assert(entry.image, "From Disk image is unavailable")
	return Content.fromObject(image)
end
local function decode(entry: Entry, ports: Platform.Ports): EditableImage?
	if entry.uri and entry.uri ~= "" then
		return ports.decode(entry.uri)
	end
	local image = entry.image
	if not image then
		return nil
	end
	local size = image.Size
	local pixels = image:ReadPixelsBuffer(Vector2.zero, size)
	local copy = Assets:CreateEditableImage({ Size = size })
	if copy then
		local written, issue = pcall(copy.WritePixelsBuffer, copy, Vector2.zero, size, pixels)
		if not written then
			copy:Destroy()
			error(issue)
		end
	end
	return copy
end
function Import.content(entry: Entry): Content
	local source = texture(entry)
	return if type(source) == "string" then Content.fromUri(source) else source
end
local function releaseEntry(entry: Entry)
	destroy(entry.file)
	destroy(entry.image)
	entry.file, entry.image, entry.uri = nil, nil, nil
end
local function retainedBytes(entry: Entry): number
	return if entry.image then math.max(entry.bytes, entry.size.X * entry.size.Y * 4) else entry.bytes
end
function Import.new(
	changed: () -> (),
	supplied: Platform.Ports?,
	previewOptions: Player.Options?,
	groupTargets: (() -> ({ Instance }?, ((Instance) -> boolean)?))?,
	captureUpload: (() -> UploadDestination?)?,
	storage: Gallery.Store?
)
	local ports = supplied or Platform.new()
	local entries: { Entry } = {}
	local removed: { Removed } = {}
	local pending: { [any]: boolean } = {}
	local selected: string? = nil
	local target: Instance? = nil
	local bytes, removedBytes, generation = 0, 0, 0
	local active, closed, busy = false, false, false
	local loading, restoring, refreshAgain = false, false, false
	local galleryRevision = 0
	local status = ""
	local statusExpiry: thread? = nil
	local function notify()
		if closed then
			return
		end
		if statusExpiry then
			task.cancel(statusExpiry)
			statusExpiry = nil
		end
		if not busy and not selected and status ~= "" then
			statusExpiry = task.delay(4, function()
				statusExpiry = nil
				if not closed and not busy and not selected then
					status = ""
					changed()
				end
			end)
		end
		changed()
	end
	local preview = Preview.new(ports.isolated, function(message)
		status = message
		notify()
	end, previewOptions)
	local function findEntry(id: string?): Entry?
		for _, entry in entries do
			if entry.id == id then
				return entry
			end
		end
		return nil
	end
	local function dropRemoved(index: number, releaseImage: boolean)
		local deleted = assert(table.remove(removed, index))
		removedBytes -= retainedBytes(deleted.entry)
		if releaseImage then
			releaseEntry(deleted.entry)
		end
	end
	local function adoptMetadata(entry: Entry, record: Gallery.Record)
		local metadata = Gallery.savedMetadata(record)
		local previous = entry.saved
		entry.missing = nil
		if Settings.equal(previous, metadata) then
			return
		end
		local created, uploaded, patch = Gallery.metadata(record)
		entry.createdAssetId = created or entry.createdAssetId
		entry.assetId = uploaded or entry.assetId
		entry.saved = metadata
		-- The first confirmation can arrive after a session-only Flipbook edit.
		if (previous or patch) and not Settings.equal(entry.flipbook, patch) then
			entry.flipbook = patch
			preview.setFlipbook(texture(entry), patch)
		end
	end
	local refresh: (boolean?) -> { Gallery.Record }?
	local function resumeRefresh()
		if refreshAgain and not (closed or loading or restoring or busy) then
			refreshAgain = false
			task.defer(refresh)
		end
	end
	local function updateGallery(edit: ({ Gallery.Record }) -> (boolean, string?)): (boolean, string?)
		if not storage then
			return true, nil
		end
		return storage.update(edit, function()
			return not closed
		end)
	end
	local function updateRecord(
		entry: Entry,
		created: number?,
		uploaded: number?,
		patch: Flipbook.Patch?
	): (boolean, string?)
		local previous = entry.saved
		if not previous then
			return true, nil
		end
		local metadata: Gallery.SavedMetadata? = nil
		local peer: Gallery.Record? = nil
		local missing = false
		local saved, issue = updateGallery(function(records)
			for index, existing in records do
				if existing.id == entry.id then
					if not Settings.equal(Gallery.savedMetadata(existing), previous) then
						peer = existing
						return false, "This From Disk image changed in another Studio window."
					end
					local record = Gallery.withMetadata(existing, created, uploaded, patch)
					records[index] = record
					metadata = Gallery.savedMetadata(record)
					return true, nil
				end
			end
			missing = true
			return false, "This image was removed from the From Disk gallery."
		end)
		if saved then
			entry.saved = metadata
			galleryRevision += 1
		elseif not closed and (peer or missing) then
			if peer then
				adoptMetadata(entry, peer)
			else
				entry.missing = true
			end
			galleryRevision += 1
			refreshAgain = true
			resumeRefresh()
		end
		return saved, issue
	end
	local function current(): Entry?
		return findEntry(selected)
	end
	local function release(file: any)
		if pending[file] then
			pending[file] = nil
			destroy(file)
		end
	end
	local function invalidate()
		generation += 1
	end
	local function live(token: number): boolean
		return not closed and active and token == generation
	end
	refresh = function(forImport)
		if not storage or closed then
			return nil
		end
		if loading or restoring or (busy and not forImport) then
			refreshAgain = true
			return nil
		end
		refreshAgain = false
		loading = true
		local revision = galleryRevision
		local saved, skipped = storage.read()
		local issue = if saved then nil else "Studio could not read the From Disk gallery."
		if saved and not closed then
			local byId: { [string]: Entry } = {}
			local reservedCount, reservedBytes = 0, 0
			local savedIds: { [string]: boolean } = {}
			for _, record in saved do
				savedIds[record.id] = true
			end
			for _, entry in entries do
				-- A write may become visible after confirmation fails. Reuse its
				-- session entry so the File and preview keep their identity.
				byId[entry.id] = entry
				if not entry.saved or savedIds[entry.id] then
					reservedCount += 1
					reservedBytes += entry.bytes
				end
			end
			local restored: { Entry } = {}
			local opened: { Entry } = {}
			local updates: { [Entry]: Gallery.Record } = {}
			for _, record in saved do
				local existing = byId[record.id]
				if existing then
					byId[record.id] = nil
					table.insert(restored, existing)
					updates[existing] = record
				elseif
					reservedCount >= Import.maximumEntries
					or reservedBytes + record.bytes > Import.maximumBytes
				then
					issue = "Remove a From Disk image to show the remaining saved files."
				else
					local image, corrupt = Gallery.open(record)
					if image then
						local entry: Entry = {
							id = record.id,
							name = record.name,
							bytes = record.bytes,
							size = image.Size,
							image = image,
						}
						table.insert(restored, entry)
						table.insert(opened, entry)
						updates[entry] = record
						reservedCount += 1
						reservedBytes += record.bytes
					else
						if corrupt then
							storage.quarantine(record)
						end
						skipped = true
					end
					task.wait()
					if closed or revision ~= galleryRevision then
						break
					end
				end
			end
			if closed or revision ~= galleryRevision then
				for _, entry in opened do
					releaseEntry(entry)
				end
				refreshAgain = not closed
			else
				for entry, record in updates do
					adoptMetadata(entry, record)
				end
				for index = #removed, 1, -1 do
					if savedIds[removed[index].entry.id] then
						dropRemoved(index, true)
					end
				end
				local ordered: { Entry } = {}
				local nextSaved = 1
				for _, entry in entries do
					if not entry.saved then
						table.insert(ordered, entry)
					elseif byId[entry.id] then
						if preview.restore(nil, texture(entry)) then
							releaseEntry(entry)
							if selected == entry.id then
								selected = nil
								status = ""
								invalidate()
							end
						else
							entry.saved = nil
							table.insert(ordered, entry)
						end
					elseif restored[nextSaved] then
						table.insert(ordered, restored[nextSaved])
						nextSaved += 1
					end
				end
				for index = nextSaved, #restored do
					table.insert(ordered, restored[index])
				end
				entries, bytes = ordered, 0
				for _, entry in entries do
					bytes += entry.bytes
				end
				if skipped then
					issue = "Some saved From Disk images could not be opened."
				end
			end
		end
		loading = false
		if issue and not busy and revision == galleryRevision then
			status = issue
		end
		resumeRefresh()
		notify()
		return if not closed and revision == galleryRevision then saved else nil
	end
	task.defer(refresh)
	local function members(): { Instance }
		if groupTargets then
			local group, eligible = groupTargets()
			if group then
				local targets = {}
				for _, member in group do
					if not eligible or eligible(member) then
						table.insert(targets, member)
					end
				end
				return targets
			end
		end
		return if target then { target } else {}
	end
	local function selectionPreview(entry: Entry?): (boolean, boolean)
		local any, all = false, true
		local sources = members()
		local selectedTexture = if entry then texture(entry) else nil
		for _, member in sources do
			local assigned = preview.texture(member)
			any = any or assigned ~= nil
			all = all and assigned ~= nil and (selectedTexture == nil or assigned == selectedTexture)
		end
		return any, #sources > 0 and all
	end
	local function availability(): (boolean, string?)
		local safe, explanation = ports.isolated()
		if not safe then
			return false, explanation
		end
		if
			not target
			or not target:IsA("ParticleEmitter")
			or not target:IsDescendantOf(workspace)
			or Preview.temporary(target)
		then
			return false, "Select a working emitter in Workspace."
		end
		return true, nil
	end
	local function importFiles(): boolean
		if closed or not active or busy or restoring then
			return false
		end
		busy = true
		local token = generation
		status = "Choose PNG or JPG files..."
		notify()
		task.spawn(function()
			while loading and not closed do
				task.wait()
			end
			if closed then
				return
			end
			local ok, response = pcall(ports.prompt)
			if ok and type(response) == "table" then
				for _, file in response do
					pending[file] = true
				end
				local savedEntries = table.clone(refresh(true) or {})
				local queue: { { file: any, name: string, bytes: number } } = {}
				local reservedCount, reservedBytes = #entries, bytes
				for _, file in response do
					local readable, name, size = pcall(function()
						return file.Name, file.Size
					end)
					local extension = if readable and type(name) == "string"
						then string.lower(string.match(name, "%.([^%.]+)$") or "")
						else ""
					if closed then
						release(file)
					elseif
						not readable or (extension ~= "png" and extension ~= "jpg" and extension ~= "jpeg")
					then
						status = "Unsupported file. Choose PNG or JPG."
						release(file)
					elseif
						type(size) ~= "number"
						or size ~= size
						or size <= 0
						or size > Import.maximumBytes
					then
						status = "File is empty, unreadable, or exceeds 64 MiB."
						release(file)
					elseif
						reservedCount >= Import.maximumEntries
						or reservedBytes + size > Import.maximumBytes
					then
						status = "From Disk holds up to 16 files or 64 MiB. Remove an image first."
						release(file)
					else
						reservedCount += 1
						reservedBytes += size
						table.insert(queue, { file = file, name = name, bytes = size })
					end
				end
				local imported: { Entry } = {}
				local captured: { [Entry]: Gallery.Record } = {}
				local issue: string? = if #queue < #response then status else nil
				for _, candidate in queue do
					local file = candidate.file
					if closed then
						release(file)
						continue
					end
					local decoded: any = nil
					local valid, failure = pcall(function()
						local uri = file:GetTemporaryId()
						assert(
							type(uri) == "string" and string.sub(uri, 1, 10) == "rbxtemp://",
							"File returned no temporary image address"
						)
						decoded = ports.decode(uri)
						assert(
							decoded
								and typeof(decoded.Size) == "Vector2"
								and decoded.Size.X > 0
								and decoded.Size.Y > 0,
							"Image could not be decoded"
						)
						if not closed then
							local id = Http:GenerateGUID(false)
							local entry: Entry = {
								id = id,
								name = candidate.name,
								bytes = candidate.bytes,
								uri = uri,
								file = file,
								size = decoded.Size,
							}
							table.insert(imported, entry)
							if storage then
								local packed, record =
									pcall(Gallery.capture, id, candidate.name, candidate.bytes, decoded)
								if packed and record and Gallery.canSave(savedEntries, record) then
									captured[entry] = record
									table.insert(savedEntries, record)
								end
							end
						end
					end)
					destroy(decoded)
					if not valid or closed then
						if live(token) then
							issue = "Could not open image: " .. ErrorText.clean(failure)
						end
						release(file)
					end
				end
				if #imported > 0 and not closed then
					local written: { [Entry]: Gallery.SavedMetadata } = {}
					local saved = false
					if next(captured) then
						saved = updateGallery(function(records)
							for _, entry in imported do
								local record = captured[entry]
								if record and Gallery.canSave(records, record) then
									table.insert(records, record)
									written[entry] = Gallery.savedMetadata(record)
								end
							end
							return true, nil
						end)
					end
					if not closed then
						local sessionOnly = 0
						for _, entry in imported do
							entry.saved = if saved then written[entry] else nil
							if storage and not entry.saved then
								sessionOnly += 1
							end
							table.insert(entries, entry)
							bytes += entry.bytes
							pending[entry.file] = nil
						end
						galleryRevision += 1
						if live(token) then
							selected = imported[#imported].id
						end
						if sessionOnly > 0 then
							local warning = if sessionOnly == 1
								then "One image opened for this session only."
								else string.format(
									"%d images opened for this session only.",
									sessionOnly
								)
							issue = if issue then issue .. " " .. warning else warning
						end
					end
				end
				if live(token) then
					status = issue
						or (
							if #imported > 0
								then string.format(
									"Added %d image%s to From Disk.",
									#imported,
									if #imported == 1 then "" else "s"
								)
								else "Import cancelled."
						)
				end
			elseif live(token) then
				status = if ok
					then "Import cancelled."
					else "File import failed: " .. ErrorText.clean(response)
			end
			busy = false
			resumeRefresh()
			notify()
		end)
		return true
	end
	local function restore()
		local cleaned, issue = preview.restore(members(), nil)
		status = if cleaned then "Try on stopped. The emitter shows its own texture." else issue or ""
		notify()
	end
	local function selectEntry(id: string): boolean
		for _, entry in entries do
			if entry.id == id then
				if selected ~= id then
					invalidate()
				end
				selected = id
				status = entry.name
				notify()
				return true
			end
		end
		return false
	end
	local function canReplayFlipbook(entry: Entry, expected: Flipbook.Patch?): boolean
		return not closed
			and not entry.missing
			and entry.flipbook == expected
			and findEntry(entry.id) == entry
	end
	local function replaceFlipbook(entry: Entry, expected: Flipbook.Patch?, patch: Flipbook.Patch?): boolean
		if not canReplayFlipbook(entry, expected) then
			return false
		end
		local saved, issue = updateRecord(entry, entry.createdAssetId, entry.assetId, patch)
		if not saved then
			status = issue or "Could not save this image's flipbook."
			notify()
			return false
		end
		entry.flipbook = patch
		preview.setFlipbook(texture(entry), patch)
		notify()
		return true
	end
	local function editFlipbook(change: Flipbook.Patch): (boolean, string?)
		local entry = current()
		if not entry or not active or closed or busy or restoring then
			return false, "Select a From Disk image first."
		end
		local patch = table.clone(entry.flipbook or {} :: Flipbook.Patch)
		for key, value in change :: any do
			(patch :: any)[key] = value
		end
		local state, issue =
			Flipbook.read(if target and target:IsA("ParticleEmitter") then target else nil, patch)
		if issue then
			return false, issue
		end
		if state and state.FlipbookLayout == Enum.ParticleFlipbookLayout.None then
			patch.speed = nil
		end
		for _, member in members() do
			if member:IsA("ParticleEmitter") then
				local _, problem = Flipbook.read(member, patch)
				if problem then
					return false, problem
				end
			end
		end
		local saved = replaceFlipbook(entry, entry.flipbook, table.freeze(patch))
		return saved, if saved then nil else status
	end
	local function remove(id: string, retainForUndo: boolean?): boolean
		if closed or busy or restoring then
			return false
		end
		for _, entry in entries do
			if entry.id == id then
				local cleaned, why = preview.restore(nil, texture(entry))
				if not cleaned then
					status = why or "Temporary preview cleanup failed."
					notify()
					return false
				end
				local diskIndex: number? = nil
				if entry.saved and not entry.missing then
					local saved, issue = updateGallery(function(records)
						for i, record in records do
							if record.id == id then
								diskIndex = i
								table.remove(records, i)
								break
							end
						end
						return true, nil
					end)
					if not saved then
						status = issue or "Could not remove this From Disk image."
						notify()
						return false
					end
				end
				local index = table.find(entries, entry)
				if closed or not index then
					return false
				end
				invalidate()
				table.remove(entries, index)
				bytes -= entry.bytes
				galleryRevision += 1
				if retainForUndo and not entry.missing then
					table.insert(
						removed,
						{ entry = entry, index = index, diskIndex = diskIndex, selected = selected == id }
					)
					removedBytes += retainedBytes(entry)
					while #removed > Import.maximumEntries or removedBytes > Import.maximumBytes do
						dropRemoved(1, true)
					end
				else
					releaseEntry(entry)
				end
				if selected == id then
					selected = if entries[math.min(index, #entries)]
						then entries[math.min(index, #entries)].id
						else nil
				end
				status = "Image removed from From Disk."
				notify()
				return true
			end
		end
		return false
	end
	local function hasRoom(entry: Entry): boolean
		return #entries < Import.maximumEntries and bytes + entry.bytes <= Import.maximumBytes
	end
	local function applyRestoreEntry(id: string): boolean
		if findEntry(id) then
			return false
		end
		local token = generation
		for _, deleted in removed do
			local entry = deleted.entry
			if entry.id ~= id then
				continue
			end
			if not hasRoom(entry) then
				status = "Remove another file to make room for this image."
				notify()
				return false
			end
			local persistent = entry.saved ~= nil
			local savedMetadata: Gallery.SavedMetadata? = nil
			if persistent then
				local decoded: EditableImage? = nil
				local captured, record = pcall(function()
					local image = entry.image
					if not image then
						decoded = decode(entry, ports)
						image = decoded
					end
					return if image then Gallery.capture(id, entry.name, entry.bytes, image) else nil
				end)
				destroy(decoded)
				if closed or not table.find(removed, deleted) or not hasRoom(entry) then
					return false
				end
				if captured and record then
					local restored =
						Gallery.withMetadata(record, entry.createdAssetId, entry.assetId, entry.flipbook)
					local peerRestored = false
					local saved = updateGallery(function(records)
						for _, currentRecord in records do
							if currentRecord.id == id then
								peerRestored = true
								return false,
									"This From Disk image was already restored in another Studio window."
							end
						end
						if not Gallery.canSave(records, restored) then
							return false, "From Disk saved limit reached."
						end
						table.insert(
							records,
							math.min(deleted.diskIndex or #records + 1, #records + 1),
							restored
						)
						return true, nil
					end)
					if saved then
						savedMetadata = Gallery.savedMetadata(restored)
					elseif peerRestored then
						local index = table.find(removed, deleted)
						if index then
							dropRemoved(index, true)
						end
						refreshAgain = true
						return false
					end
				end
			end
			local removedIndex = table.find(removed, deleted)
			if closed or not removedIndex or findEntry(id) or not hasRoom(entry) then
				return false
			end
			local reselect = deleted.selected and generation == token
			entry.saved = savedMetadata
			entry.missing = nil
			invalidate()
			dropRemoved(removedIndex, false)
			local index = math.min(deleted.index, #entries + 1)
			table.insert(entries, index, entry)
			bytes += entry.bytes
			galleryRevision += 1
			if reselect then
				selected = entry.id
			end
			status = if persistent and not savedMetadata
				then "Image restored to From Disk for this session only."
				else "Image restored to From Disk."
			notify()
			return true
		end
		return false
	end
	local function restoreEntry(id: string): boolean
		if closed or busy or loading or restoring then
			return false
		end
		restoring = true
		local ok, restored = pcall(applyRestoreEntry, id)
		restoring = false
		resumeRefresh()
		if not ok and not closed then
			status = "Could not restore this From Disk image."
			notify()
		end
		return ok and restored == true
	end
	local function tryOn(): boolean
		local entry = current()
		if not active or closed or not entry then
			status = "Select a From Disk image first."
			notify()
			return false
		end
		local sources = members()
		if #sources == 0 then
			status = "Select a working emitter in Workspace."
			notify()
			return false
		end
		local function failed(source: Instance, reason: string): boolean
			status = if #sources > 1 then source.Name .. ": " .. reason else reason
			notify()
			return false
		end
		for _, source in sources do
			local valid, why = preview.validate(source)
			if not valid then
				return failed(source, why or "The emitter is unavailable.")
			end
		end
		local sourceTexture = texture(entry)
		local previous: { [Instance]: { texture: Preview.Texture?, patch: Flipbook.Patch? } } = {}
		for i, source in sources do
			previous[source] = { texture = preview.texture(source), patch = preview.flipbook(source) }
			local ok, message = preview.start(source, sourceTexture, entry.flipbook)
			if not ok then
				for j = i - 1, 1, -1 do
					local member = sources[j]
					local prior = previous[member]
					if prior.texture then
						preview.start(member, prior.texture, prior.patch)
					else
						preview.restore({ member }, nil)
					end
				end
				preview.focus(target)
				return failed(source, message)
			end
		end
		preview.focus(target)
		status = if #sources == 1
			then "Trying on in place."
			else string.format("Trying on %d emitters.", #sources)
		notify()
		return true
	end
	local function upload(): boolean
		local entry = current()
		if closed or not active or busy or restoring or not entry or entry.assetId then
			return false
		end
		busy = true
		local token = generation
		local destination = if captureUpload then captureUpload() else nil
		local sources = if destination then members() else nil
		local function ownsUpload(): boolean
			return live(token) and current() == entry
		end
		status = if entry.createdAssetId
			then "Checking the uploaded image..."
			else "Uploading the selected image..."
		notify()
		task.spawn(function()
			local decoded: any = nil
			local ok, failure = pcall(function(): boolean
				local id = entry.createdAssetId
				if not id then
					decoded = decode(entry, ports)
					assert(decoded, "Image decoding is unavailable")
					if not ownsUpload() then
						return false
					end
					local result, rawId = ports.upload(decoded, entry.name)
					id = tonumber(rawId)
					assert(
						result == Enum.CreateAssetResult.Success
							and id
							and id > 0
							and id <= 9007199254740991
							and id % 1 == 0,
						"Upload returned no successful asset ID"
					)
					if closed or not table.find(entries, entry) then
						return false
					end
					entry.createdAssetId = id
				end
				if closed or not table.find(entries, entry) then
					return false
				end
				local uploadedUri = "rbxassetid://" .. string.format("%.0f", id :: number)
				assert(ports.accessible(uploadedUri), "Uploaded image is not yet accessible")
				if not ownsUpload() then
					if not closed and table.find(entries, entry) then
						entry.assetId = id
						updateRecord(entry, id, id, entry.flipbook)
					end
				else
					if destination then
						local applied, issue = destination(id :: number, entry.flipbook, ownsUpload)
						if closed or not table.find(entries, entry) then
							return false
						end
						if not applied then
							updateRecord(entry, id, nil, entry.flipbook)
							status = "Image uploaded. " .. (issue or "Click Upload to try applying it again.")
							return false
						end
					end
					entry.assetId = id
					local message: string
					if sources then
						local clean, issue = preview.restore(sources, texture(entry))
						message = if clean
							then "Uploaded and applied: " .. uploadedUri
							else issue or "Stop try-on to show the uploaded image."
					else
						message = "Uploaded image: " .. uploadedUri .. ". Copy the ID to use it permanently."
					end
					local saved = updateRecord(entry, id, id, entry.flipbook)
					if ownsUpload() then
						status = if saved
							then message
							else message .. " Studio could not save the ID to From Disk."
					end
				end
				return true
			end)
			destroy(decoded)
			if
				not ok
				and not closed
				and entry.createdAssetId
				and not entry.assetId
				and table.find(entries, entry)
			then
				updateRecord(entry, entry.createdAssetId, nil, entry.flipbook)
			end
			if not ok and live(token) and current() == entry then
				status = if entry.createdAssetId
					then string.format(
						"Image created (rbxassetid://%.0f). Click Upload to check availability again.",
						entry.createdAssetId
					)
					else if string.find(
							tostring(failure),
							"Allow Local Plugins To Create Assets",
							1,
							true
						)
						then PERMISSION_BLOCKED
						else "Upload unavailable or failed. Use Studio's Asset Manager. " .. ErrorText.clean(
							failure
						)
			end
			busy = false
			resumeRefresh()
			notify()
		end)
		return true
	end
	return {
		importFiles = importFiles,
		select = selectEntry,
		-- Editing the Texture ID or Recent clears gallery selection while Try on continues.
		deselect = function()
			if selected ~= nil then
				invalidate()
				selected = nil
				status = ""
				notify()
			end
		end,
		remove = remove,
		restoreEntry = restoreEntry,
		findEntry = findEntry,
		canReplayRemoval = function(entry: Entry, redo: boolean): boolean
			local present = findEntry(entry.id)
			if redo then
				return present == entry and not entry.missing
			end
			if present then
				return false
			end
			for index, deleted in removed do
				if deleted.entry == entry then
					if hasRoom(deleted.entry) then
						return true
					end
					dropRemoved(index, true)
					status = "From Disk Undo skipped because the gallery is full."
					notify()
					return false
				end
			end
			return false
		end,
		tryOn = tryOn,
		editFlipbook = editFlipbook,
		canReplayFlipbook = canReplayFlipbook,
		replaceFlipbook = replaceFlipbook,
		restore = restore,
		upload = upload,
		preview = preview,
		availability = availability,
		selectionPreview = selectionPreview,
		setContext = function(nextTarget: Instance?, visible: boolean)
			if closed then
				return
			end
			if target ~= nextTarget or active ~= visible then
				local opened = visible and not active
				invalidate()
				if target ~= nextTarget and nextTarget then
					local assigned = preview.texture(nextTarget)
					if assigned then
						for _, entry in entries do
							if texture(entry) == assigned then
								selected = entry.id
								break
							end
						end
					end
				end
				target, active = nextTarget, visible
				preview.focus(target)
				if busy then
					status =
						"Previous import or upload is finishing; its result will not change this context."
				elseif not selected then
					status = ""
				end
				if opened and not busy then
					task.defer(refresh)
				end
			end
		end,
		generation = function()
			return generation
		end,
		state = function()
			return {
				entries = entries,
				selected = selected,
				bytes = bytes,
				busy = busy,
				status = status,
				permissionBlocked = status == PERMISSION_BLOCKED,
				current = current(),
				active = active,
				closed = closed,
			}
		end,
		close = function()
			if closed then
				return
			end
			closed = true
			if statusExpiry then
				task.cancel(statusExpiry)
				statusExpiry = nil
			end
			preview.close()
			invalidate()
			for file in pending do
				release(file)
			end
			for _, entry in entries do
				releaseEntry(entry)
			end
			for _, deleted in removed do
				releaseEntry(deleted.entry)
			end
			table.clear(entries)
			table.clear(removed)
			selected = nil
			bytes, removedBytes = 0, 0
		end,
	}
end
return Import
