--!strict
-- L06: one conflict decision, shared by Mouse and Keys; labels wrap at narrow widths.
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local PanelScale = require(script.Parent.PanelScale)
local Cards = require(script.Parent.SettingsCards)
local Tooltip = require(script.Parent.Tooltip)
local Text = game:GetService("TextService")
local danger = require(script.Parent.DesignTokens).presets.dangerText

local View = {}
function View.new(row: GuiObject, scope: Scope.Scope, baseHeight: number, choose: (string) -> boolean)
	local warning = Gui.label(row, {
		Name = "Conflict",
		Text = "",
		Visible = false,
		TextWrapped = true,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextColor3 = danger,
		ZIndex = 94,
	})
	warning.TextSize = 10

	local stroke = Gui.stroke(row, danger)
	stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner
	stroke.Enabled = false

	local buttons: { [string]: TextButton } = {}

	for _, item in { { "Swap", "Swap" }, { "TurnOff", "Turn the other off" }, { "Cancel", "Cancel" } } do
		local id = item[1]
		local button = Gui.button(row, item[2], {
			Name = if id == "Cancel" then "CancelConflict" else id,
			Visible = false,
			TextWrapped = true,
			Size = UDim2.fromOffset(100, 22),
			ZIndex = 95,
		})
		Cards.masterTextSize(button, 6.8)

		button.Font = Enum.Font.GothamMedium

		if id == "Swap" then
			Gui.paint(button, "BackgroundColor3", Gui.tint("accent", Gui.colors.accent))
			button.TextColor3 = Gui.colors.onAccent
		end

		Gui.corner(button, 4)
		Gui.stroke(button, Gui.tint("border", Gui.colors.border))
		buttons[id] = button

		Tooltip.attach(
			button,
			if id == "Swap"
				then "Swap — Give each action the other one's shortcut."
				elseif
					id == "TurnOff"
				then "Turn the other off — Use this shortcut here and unbind the other action."
				else "Cancel — Keep both shortcuts as they were.",
			scope
		)

		scope:track(button.Activated:Connect(function()
			choose(id)
		end))
	end

	local function clear()
		warning.Visible, stroke.Enabled = false, false

		for _, button in buttons do
			button.Visible = false
		end

		row:SetAttribute("MouseExtraHeight", 0)
	end

	local function layout(nextBase: number?)
		if nextBase then
			baseHeight = nextBase
		end

		if not warning.Visible then
			return
		end

		local width = math.max(1, PanelScale.logicalSize(row).X - 20)
		local height = math.max(
			18,
			math.ceil(
				Text:GetTextSize(warning.Text, warning.TextSize, warning.Font, Vector2.new(width, 4096)).Y
			)
		)
		warning.Position, warning.Size = UDim2.fromOffset(10, baseHeight + 3), UDim2.new(1, -20, 0, height)

		local x, y = 10, baseHeight + height + 8

		for _, id in { "Swap", "TurnOff", "Cancel" } do
			local button = buttons[id]
			if not button.Visible then
				continue
			end

			local w = math.min(
				width,
				math.max(
					if id == "Swap" then 130 else 100,
					math.ceil(
						Text:GetTextSize(button.Text, button.TextSize, button.Font, Vector2.new(4096, 22)).X
					) + 20
				)
			)

			if x > 10 and x + w > width + 10 then
				x, y = 10, y + 28
			end

			button.Position, button.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(w, 22)
			x += w + 6
		end

		row:SetAttribute("MouseExtraHeight", y + 28 - baseHeight)
	end

	return {
		warning = warning,
		swap = buttons.Swap,
		turnOff = buttons.TurnOff,
		cancel = buttons.Cancel,
		clear = clear,
		layout = layout,

		show = function(
			message: string,
			title: string?,
			replacement: string?,
			swappable: boolean,
			off: boolean
		)
			warning.Text = message .. (if title then "\nOne click can't do two things, so pick one:" else "")
			warning.Visible, stroke.Enabled = true, true
			buttons.Swap.Text = "Swap (" .. (title or "") .. " → " .. (replacement or "") .. ")"
			buttons.Swap.Visible, buttons.TurnOff.Visible, buttons.Cancel.Visible = swappable, off, true
			layout()
		end,
	}
end

return View
