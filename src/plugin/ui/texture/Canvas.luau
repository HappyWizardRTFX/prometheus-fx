--!strict
-- The picture of the texture, with a checkerboard behind it.
local EmptyField = require(script.Parent.Parent.EmptyField)
local Gui = require(script.Parent.Parent.Gui)
local Bounds = require(script.Parent.Parent.TextureBounds)
local Context = require(script.Parent.Context)

local Canvas = {}

-- Creates the picture and the text below it.
function Canvas.create(editor: Context.Context)
	local scope = editor.scope
	local page = editor.page
	local root = editor.root

	local canvas = Gui.frame(root, {
		Name = "ImageCanvas",
		Position = UDim2.fromOffset(12, 148),
		Size = UDim2.new(1, -24, 1, -320),
		BackgroundColor3 = Gui.colors.black,
		BackgroundTransparency = 0,
		ClipsDescendants = true,
		Active = true,
	})
	editor.canvas = canvas

	-- Keep native texture zoom exclusive; the page scrolls over its other
	-- controls/blank space and via its scrollbar, not over the zoom canvas.
	scope:track(canvas.MouseEnter:Connect(function()
		page.ScrollingEnabled = false
	end))

	scope:track(canvas.MouseLeave:Connect(function()
		page.ScrollingEnabled = true
	end))

	local checker =
		Gui.frame(canvas, { Name = "Checkerboard", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	editor.checker = checker

	for y = 0, 11 do
		for x = 0, 11 do
			Gui.frame(checker, {
				Size = UDim2.fromScale(1 / 12, 1 / 12),
				Position = UDim2.fromScale(x / 12, y / 12),
				BackgroundColor3 = if (x + y) % 2 == 0
					then Gui.tint("checkerLight", Gui.colors.checkerLight)
					else Gui.tint("checkerDark", Gui.colors.checkerDark),
			})
		end
	end

	local image = Instance.new("ImageLabel")
	editor.image = image
	image.Name = "Texture"
	image:SetAttribute("PFXUserColor", true)
	image.BackgroundTransparency = 1
	image.ImageColor3 = Gui.colors.white
	image.ScaleType = Enum.ScaleType.Fit
	image.Size = UDim2.fromScale(1, 1)
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.ZIndex = 2
	image.Parent = canvas
	editor.bounds = Bounds.new(canvas, image, scope)

	editor.empty = EmptyField.new(canvas, { variant = "Texture" })
	editor.preferBlack = false

	editor.status = Gui.label(root, {
		Text = "",
		Position = UDim2.new(0, 12, 1, -78),
		Size = UDim2.new(1, -24, 0, 40),
		TextSize = 10,
		TextWrapped = true,
	})
end

return Canvas
