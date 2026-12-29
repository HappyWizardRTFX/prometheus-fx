--!strict
local Shortcuts = {}

local Names = require(script.Parent.ShortcutNames)

Shortcuts.__index = Shortcuts

export type Controller = typeof(setmetatable(
	{} :: {
		hovered: boolean,
		owned: boolean,
		focused: boolean,
		typing: boolean,
		leftShift: boolean,
		rightShift: boolean,
		pressed: { [string]: boolean },
		bindings: { [string]: string },
	},
	Shortcuts
))

function Shortcuts.new(bindings: { [string]: string }): Controller
	return setmetatable({
		hovered = false,
		owned = false,
		focused = false,
		typing = false,
		leftShift = false,
		rightShift = false,
		pressed = {},
		bindings = bindings,
	}, Shortcuts)
end

function Shortcuts.release(self: Controller)
	self.owned = false
	self.focused = false
	self.leftShift = false
	self.rightShift = false
	table.clear(self.pressed)
end

function Shortcuts.chord(key: string, leftShift: boolean, control: boolean?, alt: boolean?): string
	return (if control then "Control+" else "")
		.. (if alt then "Alt+" else "")
		.. (if leftShift then "LeftShift+" else "")
		.. key
end

function Shortcuts.rearm(self: Controller)
	table.clear(self.pressed)
end

function Shortcuts.key(
	self: Controller,
	key: string,
	down: boolean,
	control: boolean?,
	alt: boolean?
): string?
	if key == "LeftShift" then
		self.leftShift = down
		return nil
	elseif key == "RightShift" then
		self.rightShift = down
		return nil
	end

	if not down then
		self.pressed[key] = nil
		return nil
	end

	if self.pressed[key] then
		return nil
	end

	self.pressed[key] = true

	if not self.focused or self.typing or not (self.hovered or self.owned) then
		return nil
	end

	local chord = Shortcuts.chord(key, self.leftShift or self.rightShift, control, alt)

	for action, value in self.bindings do
		if value == chord and (table.find(Names.actions, action) or Names.commandParts(action)) then
			return action
		end
	end

	return nil
end

return Shortcuts
