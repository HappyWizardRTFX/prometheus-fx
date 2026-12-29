--!strict
local Temporary = {}

local Identity = require(script.Parent.Parent.Shared.ProductIdentity)

-- Every owned preview emitter is marked before it enters Workspace. The Solo
-- hot path can check that direct ownership without walking every parent.
function Temporary.marked(object: Instance): boolean
	return object:GetAttribute(Identity.temporary.attribute) == true
		or object:GetAttribute(Identity.temporary.legacy) == true
end

function Temporary.is(object: Instance?): boolean
	local cursor = object
	while cursor and cursor ~= game do
		if Temporary.marked(cursor) then
			return true
		end

		cursor = cursor.Parent
	end

	return false
end

-- Only for one synchronous, read-only traversal. Discard before yielding or
-- writing scene state: a later operation must observe new ownership markers.
function Temporary.readScope(scanRoot: Instance?): (Instance?) -> boolean
	local seen: { [Instance]: boolean } = {}

	-- A bulk scan is only used with roots already known to be in its subtree.
	-- Ancestors of the scan root are inspected separately below.
	local markers: { [Instance]: boolean }? = nil
	local ancestors: { [Instance]: boolean } = {}

	if scanRoot then
		local found: { [Instance]: boolean } = {}

		for _, object in
			scanRoot:QueryDescendants(
				"[$"
					.. Identity.temporary.attribute
					.. " = true], [$"
					.. Identity.temporary.legacy
					.. " = true]"
			)
		do
			found[object] = true
		end

		if not next(found) then
			local rootMarked = Temporary.is(scanRoot)
			return function(object)
				return object ~= nil and rootMarked
			end
		end

		markers = found
		local cursor: Instance? = scanRoot
		while cursor and cursor ~= game do
			ancestors[cursor] = true
			cursor = cursor.Parent
		end
	end

	local function check(object: Instance?): boolean
		if not object or object == game then
			return false
		end

		local cached = seen[object]
		if cached ~= nil then
			return cached
		end

		local direct = if markers and not ancestors[object]
			then markers[object] == true
			else Temporary.marked(object)
		local marked = direct or check(object.Parent)
		seen[object] = marked

		return marked
	end

	return check
end

export type Owned = { [Instance]: boolean }
type PreferredParent = (Instance) -> Instance?

local retirementPasses = 8
-- A temporary marker can be inherited by an unrelated subtree.
-- The map contains only objects made by the specific preview session.
function Temporary.retire(owned: Owned, object: Instance, preferredParent: PreferredParent?): boolean
	if not owned[object] then
		return false
	end

	local destination = object.Parent
	while destination and (owned[destination] or Temporary.is(destination)) do
		destination = destination.Parent
	end

	destination = destination or workspace

	for _ = 1, retirementPasses do
		local children = object:GetChildren()
		if #children == 0 then
			break
		end

		local safe = true

		for _, child in children do
			if child.Parent ~= object then
				continue
			end

			if owned[child] then
				safe = Temporary.retire(owned, child, preferredParent) and safe
			else
				local target = (if preferredParent then preferredParent(child) else nil) or destination
				local moved = pcall(function()
					child.Parent = target
				end)
				safe = moved and child.Parent == target and safe
			end
		end

		if not safe then
			return false
		end
	end

	-- Immediate callbacks can add descendants faster than we move them.
	-- Leave the owner alive when the bounded drain cannot reach empty.
	if #object:GetChildren() ~= 0 then
		return false
	end

	local removed = pcall(function()
		object:Destroy()
	end)
	if removed then
		owned[object] = nil
	end

	return removed
end

function Temporary.retireAll(owned: Owned, root: Instance?, preferredParent: PreferredParent?): boolean
	if root and owned[root] then
		Temporary.retire(owned, root, preferredParent)
	end

	-- A session-owned node may have been moved outside its original tree.
	local remaining = {}

	for object in owned do
		table.insert(remaining, object)
	end

	for _, object in remaining do
		if owned[object] then
			Temporary.retire(owned, object, preferredParent)
		end
	end

	return next(owned) == nil
end

return Temporary
