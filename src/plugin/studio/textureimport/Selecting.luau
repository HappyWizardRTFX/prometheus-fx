--!strict
-- Chooses an image and changes its flipbook settings.
local Flipbook = require(script.Parent.Parent.FlipbookProperties)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Selecting = {}

-- Creates the functions that choose and change an image.
function Selecting.create(images: Context.Context)
	local notify = images.notify
	local preview = images.preview
	local members = images.members

	local function restore()
		local cleaned, issue = preview.restore(members(), nil)
		images.status = if cleaned then "Try on stopped. The emitter shows its own texture." else issue or ""
		notify()
	end
	images.restore = restore

	-- Every selected image in gallery order. Opening or removing an image selects one
	-- directly, and that image then is the whole selection.
	local function selectedEntries(): { Context.Entry }
		local last = images.selected
		if last and not images.selection[last] then
			images.selection = { [last] = true }
			images.anchor = last
		end

		local list: { Context.Entry } = {}

		if last then
			for _, entry in images.entries do
				if images.selection[entry.id] then
					table.insert(list, entry)
				end
			end
		end

		return list
	end
	images.selectedEntries = selectedEntries

	-- The selected images that Roblox does not have yet.
	local function waitingEntries(): { Context.Entry }
		local list: { Context.Entry } = {}

		for _, entry in selectedEntries() do
			if not entry.assetId then
				table.insert(list, entry)
			end
		end

		return list
	end
	images.waitingEntries = waitingEntries

	local function selectRange(id: string)
		local from, to: number? = nil, nil
		local start = images.anchor or images.selected or id

		for index, entry in images.entries do
			if entry.id == start then
				from = index
			end

			if entry.id == id then
				to = index
			end
		end

		if not to then
			return
		end

		local first = from or to
		images.anchor = images.entries[first].id
		images.selection = {}

		for index = math.min(first, to), math.max(first, to) do
			images.selection[images.entries[index].id] = true
		end

		images.selected = id
	end

	local function toggle(id: string)
		local others = selectedEntries()
		local index = table.find(others, images.findEntry(id) :: Context.Entry)
		images.anchor = id

		if not index then
			if not images.selected then
				images.selection = {}
			end

			images.selection[id] = true
			images.selected = id
			return
		end

		images.selection[id] = nil
		table.remove(others, index)

		if images.selected == id then
			local nearest = others[math.min(index, #others)]
			images.selected = if nearest then nearest.id else nil
		end
	end

	local function selectEntry(id: string, mode: Context.SelectMode?): boolean
		if not images.findEntry(id) then
			return false
		end

		selectedEntries()
		local before = images.selected

		if mode == "Range" then
			selectRange(id)
		elseif mode == "Toggle" then
			toggle(id)
		else
			images.selected, images.anchor, images.selection = id, id, { [id] = true }
		end

		if images.selected ~= before then
			images.invalidate()
		end

		-- An upload keeps showing its own progress.
		if not images.busy then
			local list, entry = selectedEntries(), images.current()
			images.status = if #list > 1
				then string.format("%d images selected.", #list)
				elseif entry then entry.name
				else ""
		end

		notify()
		return true
	end
	images.selectEntry = selectEntry

	local function canReplayFlipbook(entry: Context.Entry, expected: Flipbook.Patch?): boolean
		return not images.closed
			and not entry.missing
			and entry.flipbook == expected
			and images.findEntry(entry.id) == entry
	end
	images.canReplayFlipbook = canReplayFlipbook

	local function replaceFlipbook(
		entry: Context.Entry,
		expected: Flipbook.Patch?,
		patch: Flipbook.Patch?
	): boolean
		if not canReplayFlipbook(entry, expected) then
			return false
		end

		local saved, issue = images.updateRecord(entry, entry.createdAssetId, entry.assetId, patch)
		if not saved then
			images.status = issue or "Could not save this image's flipbook."
			notify()
			return false
		end

		entry.flipbook = patch
		preview.setFlipbook(Helpers.texture(entry), patch)
		notify()

		return true
	end
	images.replaceFlipbook = replaceFlipbook

	local function editFlipbook(change: Flipbook.Patch): (boolean, string?)
		local entry = images.current()
		if not entry or not images.active or images.closed or images.busy or images.restoring then
			return false, "Select a From Disk image first."
		end

		local patch = table.clone(entry.flipbook or {} :: Flipbook.Patch)

		for key, value in change :: any do
			(patch :: any)[key] = value
		end

		local state, issue = Flipbook.read(
			if images.target and images.target:IsA("ParticleEmitter") then images.target else nil,
			patch
		)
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
		return saved, if saved then nil else images.status
	end
	images.editFlipbook = editFlipbook
end

return Selecting
