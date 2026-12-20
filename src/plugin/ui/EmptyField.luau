--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Empty = {}
function Empty.new(parent: GuiObject)
	local root = Gui.frame(parent, {
		Name = "EmptyState",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.tint("canvas", Gui.colors.canvas),
		ZIndex = 12,
		Visible = false,
	})
	for i = 1, 9 do
		for _, vertical in { true, false } do
			Gui.frame(root, {
				Name = "GridLine",
				Position = if vertical then UDim2.fromScale(i / 10, 0) else UDim2.fromScale(0, i / 10),
				Size = if vertical then UDim2.new(0, 1, 1, 0) else UDim2.new(1, 0, 0, 1),
				BackgroundColor3 = Gui.tint("grid", Gui.colors.grid),
				BackgroundTransparency = 0.55,
				ZIndex = 12,
			})
		end
	end
	local group = Gui.frame(root, {
		Name = "Message",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.47),
		Size = UDim2.fromOffset(136, 72),
		BackgroundTransparency = 1,
		ZIndex = 13,
	})
	local tile = Gui.frame(group, {
		Name = "Tile",
		Position = UDim2.new(0.5, -20, 0, 0),
		Size = UDim2.fromOffset(40, 40),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 14,
	})
	Gui.corner(tile, 8)
	Icons.mount(tile, "Curves", Gui.colors.muted, 24)
	local label = Gui.label(group, {
		Name = "Caption",
		Text = "Select an emitter",
		TextSize = 13,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.fromOffset(0, 46),
		Size = UDim2.new(1, 0, 0, 26),
		BackgroundTransparency = 0,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 14,
	})
	Gui.corner(label, 13)
	return root, label
end
return Empty
