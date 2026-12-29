--!strict
-- Reads a mouse control.
local Contract = require(script.Parent.Contract)
local Catalogue = require(script.Parent.Catalogue)

local Reading = {}

local modifiers = { "Shift", "Alt", "Ctrl", "Off" }

local requiredModifiers = { "Shift", "Alt", "Ctrl" }

local labels: { [string]: string } =
	{ ["Ctrl+Left click"] = "Ctrl + click", ["Left click"] = "Click", ["Left double-click"] = "Double-click" }

function Reading.label(value: string): string
	return labels[value] or value
end

function Reading.format(g: Contract.Gesture): string
	return (if g.ctrl then "Ctrl+" else "")
		.. (if g.shift then "Shift+" else "")
		.. (if g.alt then "Alt+" else "")
		.. g.button
		.. " "
		.. g.action
end

function Reading.parse(value: string): Contract.Gesture?
	local rest = value
	local function take(prefix: string): boolean
		if rest:sub(1, #prefix) ~= prefix then
			return false
		end

		rest = rest:sub(#prefix + 1)
		return true
	end

	local ctrl, shift, alt = take("Ctrl+"), take("Shift+"), take("Alt+")
	local button, action = rest:match("^(%a+) ([%a%-]+)$")
	if
		(button ~= "Left" and button ~= "Middle" and button ~= "Right")
		or (action ~= "click" and action ~= "double-click" and action ~= "drag")
	then
		return nil
	end

	return { ctrl = ctrl, shift = shift, alt = alt, button = button :: string, action = action :: string }
end

function Reading.options(spec: Contract.Spec): { string }
	if spec.kind == "modifier" then
		return if spec.allowOff then modifiers else requiredModifiers
	end

	if spec.kind ~= "gesture" then
		return {}
	end

	local values = {}

	if spec.allowOff then
		table.insert(values, "Off")
	end

	local actions: { string } = if spec.action == "drag" then { "drag" } else { "click", "double-click" }

	for mask = 0, 7 do
		for _, button in { "Left", "Right", "Middle" } do
			for _, action in actions do
				table.insert(
					values,
					Reading.format({
						ctrl = bit32.band(mask, 1) ~= 0,
						shift = bit32.band(mask, 2) ~= 0,
						alt = bit32.band(mask, 4) ~= 0,
						button = button,
						action = action,
					})
				)
			end
		end
	end

	return values
end

function Reading.value(id: string, settings: { [string]: string }?): string
	local spec = Catalogue.byId[id]
	return if settings and spec.choice ~= "" and settings[id] then settings[id] else spec.factory
end

return Reading
