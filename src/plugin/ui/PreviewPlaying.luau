--!strict
local Gui = require(script.Parent.Gui)

local Badge = {}
Badge.width = 72

function Badge.new(parent: Instance): Frame
	local root = Gui.frame(parent, {
		Name = "PreviewPlaying",
		Size = UDim2.fromOffset(Badge.width, 28),
		BackgroundTransparency = 1,
		Visible = false,
		Interactable = false,
	})

	local dot = Gui.frame(root, {
		Name = "Dot",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.fromOffset(8, 8),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent, nil, true),
		Interactable = false,
	})
	Gui.corner(dot, 4)

	Gui.label(root, {
		Name = "Caption",
		Text = "Playing",
		Position = UDim2.fromOffset(14, 0),
		Size = UDim2.new(1, -14, 1, 0),
		TextSize = 12.5,
		Font = Enum.Font.Gotham,
		TextColor3 = Gui.colors.accent,
		Interactable = false,
	})

	return root
end

return Badge
