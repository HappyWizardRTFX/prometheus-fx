--!strict
local Gui = require(script.Parent.Gui)
local Theme = require(script.Parent.ThemeRegistry)

local Marker = {}

function Marker.new(box: GuiObject, color: Theme.ColorRef, paddingLeft: number?): Frame
	local edge = Gui.frame(box, {
		Name = "EdgeMarker",
		Position = UDim2.fromOffset(-(paddingLeft or 0), 0),
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Interactable = false,
		ZIndex = box.ZIndex + 2,
	})

	local shape = Gui.frame(edge, {
		Name = "Shape",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.new(0, 12, 1, 0),
		BackgroundColor3 = color,
		Interactable = false,
		ZIndex = edge.ZIndex,
	})

	local fieldCorner = box:FindFirstChildOfClass("UICorner")
	local corner = Instance.new("UICorner")
	corner.CornerRadius = if fieldCorner then fieldCorner.CornerRadius else UDim.new(0, 5)
	corner.Parent = shape

	return edge
end

return Marker
