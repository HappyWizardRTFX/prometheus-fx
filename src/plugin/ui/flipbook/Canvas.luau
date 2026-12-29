--!strict
-- The sheet, the frame number and the corner buttons.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Context = require(script.Parent.Context)

local Canvas = {}

-- Creates the sheet and the corner buttons.
function Canvas.create(flip: Context.Context)
	local canvas = flip.canvas

	local window = Gui.frame(canvas, {
		Name = "FlipbookWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		ClipsDescendants = true,
		BackgroundTransparency = 1,
		Interactable = false,
		Visible = false,
		ZIndex = 2,
	})
	flip.window = window

	local sheet = Instance.new("ImageLabel")
	flip.sheet = sheet
	sheet.Name, sheet.ZIndex, sheet.ScaleType = "Sheet", 2, Enum.ScaleType.Stretch
	sheet.BackgroundTransparency, sheet.Interactable, sheet.Parent = 1, false, window

	local function corner(name: string, x: number): TextButton
		local button = flip.ports.ghost(name, "", Vector2.new(26, 26))
		button.AnchorPoint, button.Position = Vector2.new(1, 0), UDim2.new(1, x, 0, 36)
		button.Visible = false

		return button
	end

	local layout = corner("PreviewFlipbook", -6)
	flip.layout = layout
	flip.layoutIcon = Icons.mount(layout, "LayoutCards", Gui.colors.muted, 16)
	local play = corner("PreviewFlipbookPlay", -36)
	flip.play = play
	flip.playIcon = Icons.mount(play, "Play", Gui.colors.muted, 16)
	local stopIcon = Icons.mount(play, "Stop", Gui.colors.accent, 16)
	flip.stopIcon = stopIcon
	stopIcon.Visible = false

	local caption = Gui.label(canvas, {
		Name = "PreviewFlipbookCaption",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 66),
		Size = UDim2.fromOffset(56, 16),
		BackgroundColor3 = Gui.tint("textureWell", Gui.colors.textureWell),
		BackgroundTransparency = 0.25,
		Font = Enum.Font.GothamMedium,
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 4,
	})
	flip.caption = caption

	Gui.corner(caption, 4)
end

return Canvas
