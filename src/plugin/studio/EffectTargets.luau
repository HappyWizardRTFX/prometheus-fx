--!strict
-- Shared scope definition for Solo and Explorer selection. No selection writes.
local Temporary = require(script.Parent.TemporaryPreview)
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Targets = {}

export type Snapshot = {
	roots: { Instance },
	members: { ParticleEmitter },
	membership: { [ParticleEmitter]: boolean },
}

local function inside(object: Instance, boundary: Instance): boolean
	return object == boundary or object:IsDescendantOf(boundary)
end

function Targets.effectRoot(object: Instance, boundary: Instance): Instance?
	if not inside(object, boundary) or Temporary.is(object) then
		return nil
	end

	local editedRoot = boundary

	if boundary == game then
		-- All-place collection includes templates. Each effect still stops below
		-- its own edited service; Workspace itself also inherits Model.
		editedRoot = object
		while editedRoot.Parent and editedRoot.Parent ~= game do
			editedRoot = editedRoot.Parent
		end
	end

	local found: Instance? = nil
	local cursor: Instance? = object
	while cursor and cursor ~= editedRoot do
		if Schema.isPartContainer(cursor) or cursor:IsA("Model") or cursor:IsA("Folder") then
			found = cursor
		end

		cursor = cursor.Parent
	end

	local parent = object.Parent

	return found
		or (
			if object:IsA("ParticleEmitter")
					and parent
					and not parent:IsA("Terrain")
					and inside(parent, boundary)
				then parent
				else nil
		)
end

function Targets.roots(mode: string, selected: { Instance }, boundary: Instance): { Instance }
	if mode == "All" then
		return { boundary }
	end

	local candidates: { [Instance]: boolean } = {}

	for _, object in selected do
		if not inside(object, boundary) or Temporary.is(object) then
			continue
		end

		local root: Instance? = object

		if mode == "Effect" then
			root = Targets.effectRoot(object, boundary)
		elseif mode == "Parent" then
			root = object.Parent
		end

		if root and inside(root, boundary) then
			candidates[root] = true
		end
	end

	local roots = {}

	for object in candidates do
		local cursor, covered = object.Parent, false
		while cursor and inside(cursor, boundary) do
			if candidates[cursor] then
				covered = true
				break
			end

			cursor = cursor.Parent
		end

		if not covered then
			table.insert(roots, object)
		end
	end

	return roots
end

function Targets.sameAll(snapshot: Snapshot, boundary: Instance): boolean
	if #snapshot.roots ~= 1 or snapshot.roots[1] ~= boundary then
		return false
	end

	local descendants = boundary:QueryDescendants("ParticleEmitter")
	local temporary = Temporary.readScope(if #descendants > 2000 then boundary else nil)
	local count = 0

	if boundary:IsA("ParticleEmitter") and not temporary(boundary) then
		if not snapshot.membership[boundary] then
			return false
		end

		count = 1
	end

	for _, object in descendants do
		if not temporary(object) then
			if not snapshot.membership[object :: ParticleEmitter] then
				return false
			end

			count += 1
		end
	end

	return count == #snapshot.members
end

function Targets.collect(mode: string, selected: { Instance }, boundary: Instance): Snapshot
	local origins = selected

	if mode == "Effect" or mode == "Parent" then
		-- A selected model/part denotes its emitters. "Next to" is relative
		-- to those emitter parents, never the selected container's parent.
		origins = {}

		for _, emitter in Targets.collect("Selection", selected, boundary).members do
			table.insert(origins, emitter)
		end
	end

	local roots = Targets.roots(mode, origins, boundary)
	local members: { ParticleEmitter } = {}
	local membership: { [ParticleEmitter]: boolean } = {}
	local temporary = Temporary.readScope()
	local function add(object: ParticleEmitter)
		if not membership[object] and not temporary(object) then
			membership[object] = true
			table.insert(members, object)
		end
	end

	for _, root in roots do
		local descendants = root:QueryDescendants("ParticleEmitter")
		if root == boundary and #descendants > 2000 then
			temporary = Temporary.readScope(boundary)
		end

		if root:IsA("ParticleEmitter") then
			add(root)
		end

		for _, object in descendants do
			add(object :: ParticleEmitter)
		end
	end

	return { roots = roots, members = members, membership = membership }
end

return Targets
