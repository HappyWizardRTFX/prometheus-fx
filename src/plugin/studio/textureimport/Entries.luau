--!strict
-- Finds, updates and forgets opened images.
local Flipbook = require(script.Parent.Parent.FlipbookProperties)
local Gallery = require(script.Parent.Parent.TextureGalleryStorage)
local Settings = require(script.Parent.Parent.SettingsRead)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Entries = {}

-- Creates the functions that work with one image.
function Entries.create(images: Context.Context)
	local storage = images.storage
	local pending = images.pending

	local function findEntry(id: string?): Context.Entry?
		for _, entry in images.entries do
			if entry.id == id then
				return entry
			end
		end

		return nil
	end
	images.findEntry = findEntry

	local function dropRemoved(index: number, releaseImage: boolean)
		local deleted = assert(table.remove(images.removed, index))
		images.removedBytes -= Helpers.retainedBytes(deleted.entry)

		if releaseImage then
			Helpers.releaseEntry(deleted.entry)
		end
	end
	images.dropRemoved = dropRemoved

	local function adoptMetadata(entry: Context.Entry, record: Gallery.Record)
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
			images.preview.setFlipbook(Helpers.texture(entry), patch)
		end
	end
	images.adoptMetadata = adoptMetadata

	local function resumeRefresh()
		if
			images.refreshAgain and not (images.closed or images.loading or images.restoring or images.busy)
		then
			images.refreshAgain = false
			task.defer(images.refresh)
		end
	end
	images.resumeRefresh = resumeRefresh

	local function updateGallery(edit: ({ Gallery.Record }) -> (boolean, string?)): (boolean, string?)
		if not storage then
			return true, nil
		end

		return storage.update(edit, function()
			return not images.closed
		end)
	end
	images.updateGallery = updateGallery

	local function updateRecord(
		entry: Context.Entry,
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
			images.galleryRevision += 1
		elseif not images.closed and (peer or missing) then
			if peer then
				adoptMetadata(entry, peer)
			else
				entry.missing = true
			end

			images.galleryRevision += 1
			images.refreshAgain = true
			resumeRefresh()
		end

		return saved, issue
	end
	images.updateRecord = updateRecord

	local function current(): Context.Entry?
		return findEntry(images.selected)
	end
	images.current = current

	local function release(file: any)
		if pending[file] then
			pending[file] = nil
			Helpers.destroy(file)
		end
	end
	images.release = release

	local function invalidate()
		images.generation += 1
	end
	images.invalidate = invalidate

	local function live(token: number): boolean
		return not images.closed and images.active and token == images.generation
	end
	images.live = live
end

return Entries
