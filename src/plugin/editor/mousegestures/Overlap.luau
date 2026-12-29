--!strict
-- Finds a second control that uses the same gesture.
local Contract = require(script.Parent.Contract)
local Reading = require(script.Parent.Reading)
local Catalogue = require(script.Parent.Catalogue)

local Overlap = {}

function Overlap.zonesOverlap(a: string, b: string): boolean
	for _, zone in a:split(",") do
		if zone == "AllControls" then
			if b ~= "Panel" then
				return true
			end
		elseif b == "AllControls" and zone ~= "Panel" then
			return true
		end

		if table.find(b:split(","), zone) then
			return true
		end
	end

	return false
end

function Overlap.patterns(spec: Contract.Spec, value: string): { Contract.Gesture }
	if value == "Off" then
		return {}
	end

	local parsed = Reading.parse(value)
	if parsed then
		return { parsed }
	end

	local actions: { string } = if value == "Click or drag" or spec.id == "panelScaleReset"
		then { "click", "drag" }
		else { spec.action }

	local out: { Contract.Gesture } = {}

	for _, action in actions do
		table.insert(out, {
			button = spec.button:sub(6),
			action = action,
			ctrl = value == "Ctrl",
			shift = value == "Shift",
			alt = value == "Alt",
		})
	end

	return out
end

function Overlap.sameGesture(a: Contract.Gesture, b: Contract.Gesture, sharedPress: boolean?): boolean
	return a.button == b.button
		and (sharedPress == true or a.action == b.action)
		and a.ctrl == b.ctrl
		and a.shift == b.shift
		and a.alt == b.alt
end

local reserved: { Contract.Spec } = {}

for _, id in { "add", "addStop" } do
	local fallback = table.clone(Catalogue.byId[id])
	fallback.id = "fallback_" .. id
	fallback.kind = "builtin"
	fallback.choice = ""
	fallback.factory = "Left double-click"
	fallback.action = "double-click"

	table.insert(reserved, fallback)
end

do
	local useRecent = table.clone(Catalogue.byId.previewRecent)
	useRecent.id = "builtin_useRecent"
	useRecent.title = "Use a Recent texture"
	useRecent.kind = "builtin"
	useRecent.choice = ""
	useRecent.factory = "Left click"
	useRecent.action = "click"
	useRecent.allowOff = false

	table.insert(reserved, useRecent)
end

function Overlap.collision(
	settings: { [string]: string },
	spec: Contract.Spec,
	value: string,
	sharedPress: boolean?
): Contract.Spec?
	local candidate = Overlap.patterns(spec, value)
	local function check(other: Contract.Spec): boolean
		if
			other.id == spec.id
			or (
				other.id ~= "panelScaleReset"
				and spec.id ~= "panelScaleReset"
				and not Overlap.zonesOverlap(spec.zoneId, other.zoneId)
			)
		then
			return false
		end

		for _, a in candidate do
			for _, b in
				Overlap.patterns(
					other,
					if other.kind == "builtin" then other.factory else Reading.value(other.id, settings)
				)
			do
				if Overlap.sameGesture(a, b, sharedPress) then
					return true
				end
			end
		end

		return false
	end

	for _, other in Catalogue.rows do
		if check(other) then
			return other
		end
	end

	for _, other in reserved do
		if check(other) then
			return other
		end
	end

	return nil
end

return Overlap
