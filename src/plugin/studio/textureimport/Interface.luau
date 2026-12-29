--!strict
-- What Import.new returns.
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(images: Context.Context)
	local removed = images.removed
	local notify = images.notify
	local preview = images.preview
	local findEntry = images.findEntry
	local invalidate = images.invalidate

	return {
		importFiles = images.importFiles,
		select = images.selectEntry,

		-- Editing the Texture ID or Recent clears gallery selection while Try on continues.
		deselect = function()
			if images.selected ~= nil or next(images.selection) ~= nil or images.anchor ~= nil then
				invalidate()
				images.selected = nil
				images.anchor = nil
				table.clear(images.selection)
				images.status = ""
				notify()
			end
		end,

		remove = images.remove,
		restoreEntry = images.restoreEntry,
		findEntry = findEntry,

		canReplayRemoval = function(entry: Context.Entry, redo: boolean): boolean
			local present = findEntry(entry.id)

			if redo then
				return present == entry and not entry.missing
			end

			if present then
				return false
			end

			for index, deleted in removed do
				if deleted.entry == entry then
					if images.hasRoom(deleted.entry) then
						return true
					end

					images.dropRemoved(index, true)
					images.status = "From Disk Undo skipped because the gallery is full."
					notify()

					return false
				end
			end

			return false
		end,

		tryOn = images.tryOn,
		editFlipbook = images.editFlipbook,
		canReplayFlipbook = images.canReplayFlipbook,
		replaceFlipbook = images.replaceFlipbook,
		restore = images.restore,
		upload = images.upload,
		preview = preview,
		availability = images.availability,
		selectionPreview = images.selectionPreview,

		setContext = function(nextTarget: Instance?, visible: boolean)
			if images.closed then
				return
			end

			if images.target ~= nextTarget or images.active ~= visible then
				local opened = visible and not images.active
				invalidate()

				if images.target ~= nextTarget and nextTarget then
					local assigned = preview.texture(nextTarget)
					if assigned then
						for _, entry in images.entries do
							if Helpers.texture(entry) == assigned then
								images.selected, images.anchor, images.selection =
									entry.id, entry.id, { [entry.id] = true }
								break
							end
						end
					end
				end

				images.target, images.active = nextTarget, visible
				preview.focus(images.target)

				if images.busy then
					images.status =
						"Previous import or upload is finishing; its result will not change this context."
				elseif not images.selected then
					images.status = ""
				end

				if opened and not images.busy then
					task.defer(images.refresh)
				end
			end
		end,

		generation = function()
			return images.generation
		end,

		state = function()
			return {
				entries = images.entries,
				selected = images.selected,
				selection = images.selectedEntries(),
				waiting = #images.waitingEntries(),
				bytes = images.bytes,
				busy = images.busy,
				status = images.status,
				permissionBlocked = images.status == Helpers.PERMISSION_BLOCKED,
				current = images.current(),
				active = images.active,
				closed = images.closed,
			}
		end,

		close = function()
			if images.closed then
				return
			end

			images.closed = true

			if images.statusExpiry then
				task.cancel(images.statusExpiry)
				images.statusExpiry = nil
			end

			preview.close()
			invalidate()

			for file in images.pending do
				images.release(file)
			end

			for _, entry in images.entries do
				Helpers.releaseEntry(entry)
			end

			for _, deleted in removed do
				Helpers.releaseEntry(deleted.entry)
			end

			table.clear(images.entries)
			table.clear(removed)
			images.selected = nil
			images.bytes, images.removedBytes = 0, 0
		end,
	}
end

return Interface
