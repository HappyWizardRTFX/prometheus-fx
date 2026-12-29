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

	local function selectEntry(id: string): boolean
		for _, entry in images.entries do
			if entry.id == id then
				if images.selected ~= id then
					images.invalidate()
				end

				images.selected = id
				images.status = entry.name
				notify()

				return true
			end
		end

		return false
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
