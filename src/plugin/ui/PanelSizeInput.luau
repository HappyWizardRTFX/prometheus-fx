--!strict
local Input = require(script.Parent.InputAdapter)
local Scope = require(script.Parent.Scope)
local Scale = require(script.Parent.PanelScale)
local Sizes = require(script.Parent.Parent.editor.PanelSizes)
local Gestures = require(script.Parent.Parent.editor.MouseGestures)

local Control = {}
function Control.new(
	root: GuiObject,
	input: Input.Input,
	scope: Scope.Scope,
	read: () -> number,
	change: (number, boolean?) -> boolean,
	available: () -> boolean
)
	local seen: { [InputObject]: boolean } = setmetatable({}, { __mode = "k" }) :: any

	local function reserved(surface: GuiObject, reset: boolean): boolean
		local cursor: Instance? = surface
		while cursor and cursor ~= root do
			if not reset and (cursor:GetAttribute("PFXWheelOwner") ~= nil or cursor:IsA("TextBox")) then
				return true
			end

			cursor = cursor.Parent
		end

		return cursor ~= root
	end

	local function route(event: InputObject, surface: GuiObject): boolean
		if seen[event] then
			return true
		end

		local reset = Input.isButton(event, "Middle")
		if
			scope.destroyed
			or not input.widget.Enabled
			or input.active
			or (not reset and not available())
			or input:modalBlocked(surface)
		then
			return false
		end

		if not reset and event.UserInputType ~= Enum.UserInputType.MouseWheel then
			return false
		end

		if reserved(surface, reset) then
			return false
		end

		input:captureModifiers(event)

		if
			reset
			and (
				input.modifiers.LeftShift
				or input.modifiers.RightShift
				or input.modifiers.LeftAlt
				or input.modifiers.RightAlt
			)
		then
			return false
		end

		if
			not Gestures.held(
				if reset then "panelScaleReset" else "panelScale",
				input.mouseSettings,
				input.modifiers
			)
		then
			return false
		end

		if reset and (input.blockedButton == event.UserInputType or not input:claimPress(event)) then
			return false
		end

		local direction = if reset then 0 else math.sign(Input.wheelDelta(event))
		if not reset and direction == 0 then
			return false
		end

		seen[event] = true
		task.defer(function()
			seen[event] = nil
		end)

		if reset then
			input:blockPress(event)
		end

		return change(if reset then Sizes.default else Sizes.next(read(), direction), reset)
	end

	local function press(event: InputObject): boolean
		if not Input.isButton(event, "Middle") or not input:inside(root) then
			return false
		end

		local collector = root:FindFirstAncestorWhichIsA("LayerCollector")
		if not collector then
			return route(event, root)
		end

		local point = Scale.mousePosition(input.widget)
		local ok, hits = pcall(function()
			return (collector :: any):GetGuiObjectsAtPosition(math.round(point.X), math.round(point.Y))
		end)
		if ok then
			for _, hit in hits do
				if hit == root or hit:IsDescendantOf(root) then
					return route(event, hit)
				end
			end
		end

		return route(event, root)
	end

	return { route = route, reserved = reserved, press = press }
end

return Control
