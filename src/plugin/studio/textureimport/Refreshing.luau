--!strict
-- Reads the saved gallery and loads its images.
local Gallery = require(script.Parent.Parent.TextureGalleryStorage)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Refreshing = {}

-- Creates refresh and calls it for the first time.
function Refreshing.create(images: Context.Context)
	local storage = images.storage
	local removed = images.removed

	images.refresh = function(forImport)
		if not storage or images.closed then
			return nil
		end

		if images.loading or images.restoring or (images.busy and not forImport) then
			images.refreshAgain = true
			return nil
		end

		images.refreshAgain = false
		images.loading = true
		local revision = images.galleryRevision
		local saved, skipped = storage.read()
		local issue = if saved then nil else "Studio could not read the From Disk gallery."

		if saved and not images.closed then
			local byId: { [string]: Context.Entry } = {}
			local reservedCount, reservedBytes = 0, 0
			local savedIds: { [string]: boolean } = {}

			for _, record in saved do
				savedIds[record.id] = true
			end

			for _, entry in images.entries do
				-- A write may become visible after confirmation fails. Reuse its
				-- session entry so the File and preview keep their identity.
				byId[entry.id] = entry

				if not entry.saved or savedIds[entry.id] then
					reservedCount += 1
					reservedBytes += entry.bytes
				end
			end

			local restored: { Context.Entry } = {}
			local opened: { Context.Entry } = {}
			local updates: { [Context.Entry]: Gallery.Record } = {}

			for _, record in saved do
				local existing = byId[record.id]
				if existing then
					byId[record.id] = nil
					table.insert(restored, existing)
					updates[existing] = record
				elseif
					reservedCount >= Helpers.Import.maximumEntries
					or reservedBytes + record.bytes > Helpers.Import.maximumBytes
				then
					issue = "Remove a From Disk image to show the remaining saved files."
				else
					local image, corrupt = Gallery.open(record)
					if image then
						local entry: Context.Entry = {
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

					if images.closed or revision ~= images.galleryRevision then
						break
					end
				end
			end

			if images.closed or revision ~= images.galleryRevision then
				for _, entry in opened do
					Helpers.releaseEntry(entry)
				end

				images.refreshAgain = not images.closed
			else
				for entry, record in updates do
					images.adoptMetadata(entry, record)
				end

				for index = #removed, 1, -1 do
					if savedIds[removed[index].entry.id] then
						images.dropRemoved(index, true)
					end
				end

				local ordered: { Context.Entry } = {}
				local nextSaved = 1

				for _, entry in images.entries do
					if not entry.saved then
						table.insert(ordered, entry)
					elseif byId[entry.id] then
						if images.preview.restore(nil, Helpers.texture(entry)) then
							Helpers.releaseEntry(entry)

							if images.selected == entry.id then
								images.selected = nil
								images.status = ""
								images.invalidate()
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

				images.entries, images.bytes = ordered, 0
				for _, entry in images.entries do
					images.bytes += entry.bytes
				end

				if skipped then
					issue = "Some saved From Disk images could not be opened."
				end
			end
		end

		images.loading = false

		if issue and not images.busy and revision == images.galleryRevision then
			images.status = issue
		end

		images.resumeRefresh()
		images.notify()
		return if not images.closed and revision == images.galleryRevision then saved else nil
	end

	task.defer(images.refresh)
end

return Refreshing
