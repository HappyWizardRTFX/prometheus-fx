--!strict
-- Finds two controls that use the same gesture.
local Contract = require(script.Parent.Contract)
local Reading = require(script.Parent.Reading)
local Catalogue = require(script.Parent.Catalogue)
local Overlap = require(script.Parent.Overlap)

local Conflicts = {}

local function replacement(spec: Contract.Spec, prior: { Contract.Gesture }): string?
	if #prior == 0 then
		return if spec.allowOff then "Off" else nil
	end

	local g = prior[1]

	if spec.kind == "gesture" then
		local value = Reading.format(g)
		return if table.find(Reading.options(spec), value) then value else nil
	end

	if spec.kind == "modifier" and g.button == spec.button:sub(6) and g.action == spec.action then
		local count = (if g.ctrl then 1 else 0) + (if g.shift then 1 else 0) + (if g.alt then 1 else 0)
		if count == 1 then
			return if g.ctrl then "Ctrl" elseif g.shift then "Shift" else "Alt"
		end
	end

	return nil
end

function Conflicts.conflict(settings: { [string]: string }, id: string, value: string): Contract.Conflict?
	local spec = Catalogue.byId[id]
	if not spec then
		return nil
	end

	local other = Overlap.collision(settings, spec, value)
	if not other then
		return nil
	end

	local changed = table.clone(settings)
	local reciprocal = if other.kind == "builtin"
		then nil
		else replacement(other, Overlap.patterns(spec, Reading.value(id, settings)))

	local swap = false

	if reciprocal then
		changed[id], changed[other.id] = value, reciprocal
		swap = Overlap.collision(changed, spec, value) == nil
			and Overlap.collision(changed, other, reciprocal) == nil
	end

	local message = if other.kind == "builtin"
		then "Used by built-in “" .. other.title .. "”."
		else Reading.label(value) .. " is already used by “" .. other.title .. "” in the same place."

	local off = table.clone(settings)
	off[id], off[other.id] = value, "Off"

	return {
		id = other.id,
		title = other.title,
		builtin = other.kind == "builtin",
		swappable = swap,
		message = message,
		replacement = reciprocal,
		canTurnOff = other.kind ~= "builtin"
			and other.allowOff
			and Overlap.collision(off, spec, value) == nil,
	}
end

function Conflicts.change(
	settings: { [string]: string },
	id: string,
	value: string
): (boolean, string?, Contract.Conflict?)
	local spec = Catalogue.byId[id]
	if not spec or not table.find(Reading.options(spec), value) then
		return false, "Pick another gesture.", nil
	end

	local conflict = Conflicts.conflict(settings, id, value)
	if conflict then
		return false, conflict.message, conflict
	end

	settings[id] = value
	return true, nil, nil
end

function Conflicts.swap(settings: { [string]: string }, id: string, value: string): (boolean, string?)
	local spec = Catalogue.byId[id]
	if not spec or not table.find(Reading.options(spec), value) then
		return false, "Pick another gesture."
	end

	local found = Conflicts.conflict(settings, id, value)
	if not found or not found.swappable or not found.replacement then
		return false, if found then found.message else "Choose another gesture."
	end

	settings[id], settings[found.id] = value, found.replacement
	return true, nil
end

function Conflicts.turnOtherOff(settings: { [string]: string }, id: string, value: string): (boolean, string?)
	local spec = Catalogue.byId[id]
	if not spec or not table.find(Reading.options(spec), value) then
		return false, "Pick another gesture."
	end

	local found = Conflicts.conflict(settings, id, value)
	if not found or not found.canTurnOff then
		return false, if found then found.message else "Choose another gesture."
	end

	settings[id], settings[found.id] = value, "Off"
	return true, nil
end

function Conflicts.validate(settings: { [string]: string }): (boolean, string?)
	for _, spec in Catalogue.rows do
		if spec.kind == "builtin" then
			continue
		end

		local value = Reading.value(spec.id, settings)
		if not table.find(Reading.options(spec), value) then
			return false, "Unsupported gesture for “" .. spec.title .. "”."
		end

		local conflict = Conflicts.conflict(settings, spec.id, value)
		if conflict then
			return false, conflict.message
		end
	end

	return true, nil
end

function Conflicts.conflictCount(settings: { [string]: string }): number
	local count = 0

	for _, spec in Catalogue.rows do
		if
			spec.kind ~= "builtin"
			and Conflicts.conflict(settings, spec.id, Reading.value(spec.id, settings))
		then
			count += 1
		end
	end

	return count
end

return Conflicts
