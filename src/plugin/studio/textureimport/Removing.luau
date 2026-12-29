--!strict
-- Removes an image and brings it back.
local Gallery = require(script.Parent.Parent.TextureGalleryStorage)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Removing = {}

-- Creates remove.
function Removing.create(images: Context.Context)
	local removed = images.removed
	local notify = images.notify

	local function remove(id: string, retainForUndo: boolean?): boolean
		if images.closed or images.busy or images.restoring then
			return false
		end

		for _, entry in images.entries do
			if entry.id == id then
				local cleaned, why = images.preview.restore(nil, Helpers.texture(entry))
				if not cleaned then
					images.status = why or "Temporary preview cleanup failed."
					notify()
					return false
				end

				local diskIndex: number? = nil

				if entry.saved and not entry.missing then
					local saved, issue = images.updateGallery(function(records)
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
						images.status = issue or "Could not remove this From Disk image."
						notify()
						return false
					end
				end

				local index = table.find(images.entries, entry)
				if images.closed or not index then
					return false
				end

				images.invalidate()
				table.remove(images.entries, index)
				images.bytes -= entry.bytes
				images.galleryRevision += 1

				if retainForUndo and not entry.missing then
					table.insert(removed, {
						entry = entry,
						index = index,
						diskIndex = diskIndex,
						selected = images.selected == id,
					})

					images.removedBytes += Helpers.retainedBytes(entry)
					while
						#removed > Helpers.Import.maximumEntries
						or images.removedBytes > Helpers.Import.maximumBytes
					do
						images.dropRemoved(1, true)
					end
				else
					Helpers.releaseEntry(entry)
				end

				images.selection[id] = nil

				if images.selected == id then
					images.selected = if images.entries[math.min(index, #images.entries)]
						then images.entries[math.min(index, #images.entries)].id
						else nil
				end

				if images.anchor == id then
					images.anchor = images.selected
				end

				images.status = "Image removed from From Disk."
				notify()
				return true
			end
		end

		return false
	end
	images.remove = remove
end

-- Creates restoreEntry.
function Removing.createRestore(images: Context.Context)
	local removed = images.removed
	local notify = images.notify
	local findEntry = images.findEntry
	local dropRemoved = images.dropRemoved

	local function hasRoom(entry: Context.Entry): boolean
		return #images.entries < Helpers.Import.maximumEntries
			and images.bytes + entry.bytes <= Helpers.Import.maximumBytes
	end
	images.hasRoom = hasRoom

	local function applyRestoreEntry(id: string): boolean
		if findEntry(id) then
			return false
		end

		local token = images.generation

		for _, deleted in removed do
			local entry = deleted.entry
			if entry.id ~= id then
				continue
			end

			if not hasRoom(entry) then
				images.status = "Remove another file to make room for this image."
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
						decoded = Helpers.decode(entry, images.ports)
						image = decoded
					end

					return if image then Gallery.capture(id, entry.name, entry.bytes, image) else nil
				end)

				Helpers.destroy(decoded)

				if images.closed or not table.find(removed, deleted) or not hasRoom(entry) then
					return false
				end

				if captured and record then
					local restored =
						Gallery.withMetadata(record, entry.createdAssetId, entry.assetId, entry.flipbook)

					local peerRestored = false
					local saved = images.updateGallery(function(records)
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

						images.refreshAgain = true
						return false
					end
				end
			end

			local removedIndex = table.find(removed, deleted)
			if images.closed or not removedIndex or findEntry(id) or not hasRoom(entry) then
				return false
			end

			local reselect = deleted.selected and images.generation == token
			entry.saved = savedMetadata
			entry.missing = nil
			images.invalidate()
			dropRemoved(removedIndex, false)

			local index = math.min(deleted.index, #images.entries + 1)
			table.insert(images.entries, index, entry)
			images.bytes += entry.bytes
			images.galleryRevision += 1

			if reselect then
				images.selected, images.anchor, images.selection = entry.id, entry.id, { [entry.id] = true }
			end

			images.status = if persistent and not savedMetadata
				then "Image restored to From Disk for this session only."
				else "Image restored to From Disk."

			notify()
			return true
		end

		return false
	end

	local function restoreEntry(id: string): boolean
		if images.closed or images.busy or images.loading or images.restoring then
			return false
		end

		images.restoring = true
		local ok, restored = pcall(applyRestoreEntry, id)
		images.restoring = false
		images.resumeRefresh()

		if not ok and not images.closed then
			images.status = "Could not restore this From Disk image."
			notify()
		end

		return ok and restored == true
	end
	images.restoreEntry = restoreEntry
end

return Removing
