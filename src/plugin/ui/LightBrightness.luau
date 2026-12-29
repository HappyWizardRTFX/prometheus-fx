--!strict
local Gui = require(script.Parent.Gui)
local Cards = require(script.Parent.SettingsCards)
local Scope = require(script.Parent.Scope)
local Accent = require(script.Parent.AccentPalette)
local Palette = require(script.Parent.LightPalette)
local Defaults = require(script.Parent.Parent.editor.NewEffectDefaults)

local Brightness = {}
local steps = Palette.steps
function Brightness.new(
	parent: Frame,
	scope: Scope.Scope,
	read: () -> Palette.Step,
	change: (Palette.Step, boolean) -> boolean,
	accentChoice: () -> (Accent.Id, Defaults.Tint)
)
	local row = Gui.frame(parent, {
		Name = "LightBrightness",
		Position = UDim2.fromOffset(0, 98),
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 93,
	})
	local label = Cards.label(row, "Brightness", 0, 40)
	label.Size, label.TextSize = UDim2.fromOffset(70, 40), 12
	label.TextColor3, label.TextYAlignment = Gui.colors.muted, Enum.TextYAlignment.Center

	local buttons: { [string]: TextButton } = {}
	local paints: { (Palette.Step, Accent.Id, Defaults.Tint) -> () } = {}

	for index, step in steps do
		local i = index - 1
		local button = Gui.button(row, "", {
			Name = "Brightness" .. step,
			Position = UDim2.new(i / 3, 86 - 30 * i, 0, 0),
			Size = UDim2.new(1 / 3, -36, 0, 40),
			ZIndex = 93,
		})
		Gui.corner(button, 6)

		local stroke = Gui.stroke(button, Gui.tint("accent", Gui.colors.accent, nil, true), 2)
		local colors = Palette.roles(step)
		local paper = Gui.frame(button, {
			Name = "Paper",
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.new(1, -8, 0, 16),
			BackgroundColor3 = colors.MainBackground,
			Interactable = false,
			ZIndex = 94,
		})
		paper:SetAttribute("PFXFixedPalette", true)

		Gui.corner(paper, 3)

		local card = Gui.frame(paper, {
			Name = "Card",
			Position = UDim2.fromOffset(4, 3),
			Size = UDim2.new(1, -8, 0, 10),
			BackgroundColor3 = colors.PFXCard,
			Interactable = false,
			ZIndex = 95,
		})
		Gui.corner(card, 2)

		Gui.frame(card, {
			Name = "Line",
			Position = UDim2.fromOffset(4, 2),
			Size = UDim2.new(0.5, 0, 0, 2),
			BackgroundColor3 = colors.MainText,
			Interactable = false,
			ZIndex = 96,
		})

		local accent = Gui.frame(card, {
			Name = "Accent",
			Position = UDim2.fromOffset(4, 6),
			Size = UDim2.new(0.25, 0, 0, 2),
			BackgroundColor3 = colors.accent,
			Interactable = false,
			ZIndex = 96,
		})

		local name = Gui.label(button, {
			Name = "Name",
			Text = step,
			Position = UDim2.fromOffset(0, 22),
			Size = UDim2.new(1, 0, 0, 14),
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 94,
		})

		table.insert(paints, function(active, id, custom)
			local selected = active == step
			stroke.Enabled = selected
			button:SetAttribute("Selected", selected)
			name.Font = if selected then Enum.Font.GothamMedium else Enum.Font.Gotham
			Gui.paint(name, "TextColor3", if selected then Gui.colors.accent else Gui.colors.text)
			accent.BackgroundColor3 = Accent.rehue(colors.accent, id, custom)
		end)

		buttons[step] = button
		scope:track(button.Activated:Connect(function()
			change(step :: Palette.Step, true)
		end))
	end

	return {
		row = row,
		buttons = buttons,

		render = function(active: boolean)
			row.Visible = active

			if not active then
				return
			end

			local id, custom = accentChoice()
			local step = read()

			for _, paint in paints do
				paint(step :: Palette.Step, id :: Accent.Id, custom)
			end
		end,
	}
end

return Brightness
