--!strict
-- Compares a press with the chosen controls.
local Contract = require(script.Parent.Contract)
local Reading = require(script.Parent.Reading)
local Catalogue = require(script.Parent.Catalogue)
local Overlap = require(script.Parent.Overlap)

local Matching = {}

function Matching.lineClick(
	id: string,
	settings: { [string]: string }?,
	mods: { [string]: boolean },
	double: boolean
): boolean
	local ctrl = mods.LeftControl == true or mods.RightControl == true
	local shift = mods.LeftShift == true or mods.RightShift == true
	local alt = mods.LeftAlt == true or mods.RightAlt == true
	if double and not ctrl and not shift and not alt then
		return true
	end

	local g = Reading.parse(Reading.value(id, settings)) or Reading.parse(Catalogue.byId[id].factory)

	return g ~= nil
		and g.button == "Left"
		and g.ctrl == ctrl
		and g.shift == shift
		and g.alt == alt
		and g.action == "click"
end

function Matching.held(id: string, settings: { [string]: string }?, mods: { [string]: boolean }): boolean
	local key = Reading.value(id, settings)
	local name = if key == "Ctrl" then "Control" else key
	return key ~= "Off" and (mods["Left" .. name] == true or mods["Right" .. name] == true)
end

function Matching.matches(id: string, event: Contract.Gesture, settings: { [string]: string }?): boolean
	local spec = Catalogue.byId[id]
	local value = Reading.value(id, settings)
	if value == "Off" then
		return false
	end

	local expected = Reading.parse(value)
	local sameAction = expected ~= nil and expected.action == event.action

	if expected and expected.action == "click" and event.action == "double-click" then
		sameAction = true

		for _, other in Catalogue.rows do
			if
				other.id == id
				or other.kind ~= "gesture"
				or not Overlap.zonesOverlap(spec.zoneId, other.zoneId)
			then
				continue
			end

			local alternate = Reading.parse(Reading.value(other.id, settings))
			if
				alternate
				and alternate.action == "double-click"
				and alternate.button == event.button
				and alternate.ctrl == event.ctrl
				and alternate.shift == event.shift
				and alternate.alt == event.alt
			then
				sameAction = false
				break
			end
		end
	end

	if expected and sameAction and Overlap.sameGesture(expected, event, true) then
		return true
	end

	if
		id ~= "mirrorPreset"
		or value ~= spec.factory
		or event.button ~= "Right"
		or event.action ~= "click"
		or not (event.ctrl or event.shift or event.alt)
	then
		return false
	end

	local keep = Reading.value("preserve", settings)

	-- A drag or double-click starts with the same press. Let the configured
	-- action claim it before using the factory mirror's modifier shortcut.
	return event.ctrl == (keep == "Ctrl")
		and event.shift == (keep == "Shift")
		and event.alt == (keep == "Alt")
		and Overlap.collision(settings or Catalogue.defaults, spec, Reading.format(event), true) == nil
end

function Matching.changed(settings: { [string]: string }): boolean
	for id, factory in Catalogue.defaults do
		if Reading.value(id, settings) ~= factory then
			return true
		end
	end

	return false
end

return Matching
