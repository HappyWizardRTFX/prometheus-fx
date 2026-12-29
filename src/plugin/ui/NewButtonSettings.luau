--!strict
-- L17 body: both choices share one row, divided at its centre.
local Gui = require(script.Parent.Gui)
local Cards = require(script.Parent.SettingsCards)
local Scope = require(script.Parent.Scope)
local Tooltip = require(script.Parent.Tooltip)

local Settings = {}
local menuOptionHints: { [string]: string } = {
	List = "List — Open a vertical menu of presets and emitter types.",
	Ring = "Ring — Open a fast radial pie menu around your cursor.",
	Off = "Off — Do not open a menu on right-click.",
}

function Settings.new(parent: GuiObject, scope: Scope.Scope, choose: (string, string) -> boolean)
	local root = Cards.new(parent, "NewButton", 72)
	local title = Cards.label(root, "New button", 0, 16)
	title.TextSize, title.Font = 11, Enum.Font.GothamMedium

	local body = Cards.new(root, "Choices", 48)
	body.Position, body.Size = UDim2.fromOffset(0, 20), UDim2.new(1, -6, 0, 48)
	Gui.stroke(body, Gui.tint("border", Gui.colors.border)).BorderStrokePosition =
		Enum.BorderStrokePosition.Inner

	Gui.frame(body, {
		Name = "Divider",
		Position = UDim2.new(0.5, 0, 0, 4),
		Size = UDim2.new(0, 1, 1, -8),
		BackgroundColor3 = Gui.tint("border", Gui.colors.border),
		ZIndex = 93,
	})

	local groups: { [string]: any } = {}
	local labels: { [string]: TextLabel } = {}

	local specs: { { id: string, title: string, choices: { { string } } } } = {
		{
			id = "NewLeftMenu",
			title = "Left button on New",
			choices = { { "List", "List" }, { "Ring", "Ring" } },
		},
		{
			id = "NewRightMenu",
			title = "Right button on New",
			choices = { { "List", "List" }, { "Ring", "Ring" }, { "Off", "Off" } },
		},
	}

	for i, spec in specs do
		local name = spec.id
		local half = Gui.frame(body, {
			Name = name,
			Position = UDim2.fromScale((i - 1) / 2, 0),
			Size = UDim2.fromScale(0.5, 1),
			BackgroundTransparency = 1,
			ZIndex = 93,
		})
		local label = Cards.label(half, spec.title, 2, 18)
		labels[name] = label

		Cards.masterTextSize(label, 7.6, 11)
		label.Font = Enum.Font.GothamMedium

		local choices = Cards.choices(half, scope, name, spec.choices, 22, function(value)
			choose(name, value)
		end)
		for value, button in choices.buttons do
			button.Size = UDim2.new(button.Size.X.Scale, -10, 0, 18)
			Cards.masterTextSize(button, 7.5)
			Tooltip.attach(button, menuOptionHints[value] or value, scope)
		end

		groups[name] = choices
	end

	return {
		root = root,
		groups = groups,

		render = function(left: string, right: string)
			local height = 48

			for id, label in labels do
				local titleHeight = Cards.fitText(label, 0)
				local y = math.max(22, label.Position.Y.Offset + titleHeight + 4)

				for _, button in groups[id].buttons do
					button.Position = UDim2.new(button.Position.X.Scale, button.Position.X.Offset, 0, y)
				end

				height = math.max(height, y + 18 + 8)
			end

			body.Size = UDim2.new(body.Size.X.Scale, body.Size.X.Offset, 0, height)
			root.Size = UDim2.new(root.Size.X.Scale, root.Size.X.Offset, 0, height + 24)
			groups.NewLeftMenu.render(left)
			groups.NewRightMenu.render(right)
		end,
	}
end

return Settings
