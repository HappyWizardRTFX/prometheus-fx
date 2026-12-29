--!strict
-- One stroke handles the idle, selected, focused and hovered states of a text field.
-- Wheel and tooltip registration must see the owner before they attach.
local Gui = require(script.Parent.Gui)
local Input = require(script.Parent.InputAdapter)
local Scope = require(script.Parent.Scope)
local Theme = require(script.Parent.ThemeRegistry)

local Outline = {}

function Outline.attach(box: TextBox, input: Input.Input?, scope: Scope.Scope, idle: Theme.ColorRef?)
	box:SetAttribute("PFXOwnHoverStroke", true)
	local active = Gui.tint("selectedStroke", Gui.colors.accent)
	local stroke = Gui.stroke(box, idle or active)
	local inside, selected = false, false

	local function refresh()
		if scope.destroyed then
			return
		end

		local blocked = not box.Visible
			or not box.Interactable
			or box:GetAttribute("PFXDisabledInk") == true
			or (not box.TextEditable and box:GetAttribute("NumericCapture") ~= true)
			or (input and input:modalBlocked(box))
		if blocked then
			inside = false
		end

		local lit = selected or (not blocked and (inside or box:IsFocused()))
		stroke.Enabled = lit or idle ~= nil
		Gui.paint(stroke, "Color", if lit or not idle then active else idle)
	end

	local function hover(value: boolean)
		inside = value
		refresh()
	end

	scope:track(box.MouseEnter:Connect(function()
		hover(true)
	end))

	scope:track(box.MouseLeave:Connect(function()
		hover(false)
	end))

	scope:track(box.Focused:Connect(refresh))
	scope:track(box.FocusLost:Connect(refresh))

	for _, property in { "Visible", "Interactable", "TextEditable" } do
		scope:track(box:GetPropertyChangedSignal(property):Connect(refresh))
	end

	scope:track(box:GetAttributeChangedSignal("PFXDisabledInk"):Connect(refresh))

	if input then
		scope:track(input.modalChanged.Event:Connect(refresh))
	end

	refresh()

	return function(value: boolean)
		selected = value
		refresh()
	end
end

return Outline
