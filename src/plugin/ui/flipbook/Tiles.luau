--!strict
-- The tiles that choose a grid.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Theme = require(script.Parent.Parent.ThemeRegistry)
local Tooltip = require(script.Parent.Parent.Tooltip)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Tiles = {}

local options = {
	{ layout = Helpers.layouts.None, caption = "1×1", icon = "Grid1x1" },
	{ layout = Helpers.layouts.Grid2x2, caption = "2×2", icon = "Grid2x2" },
	{ layout = Helpers.layouts.Grid4x4, caption = "4×4", icon = "Grid4x4" },
	{ layout = Helpers.layouts.Grid8x8, caption = "8×8", icon = "Grid8x8" },
}

-- Creates one tile for every grid.
function Tiles.create(flip: Context.Context)
	local scope = flip.scope
	local menu = flip.menu

	local function label(
		parent: GuiObject,
		name: string,
		value: string,
		x: number,
		y: number,
		width: number,
		height: number,
		textSize: number?
	)
		return Gui.label(parent, {
			Name = name,
			Text = value,
			Position = UDim2.fromOffset(x, y),
			Size = UDim2.fromOffset(width, height),
			TextSize = textSize or 10,
			TextColor3 = Gui.colors.muted,
			TextTruncate = Enum.TextTruncate.None,
			Interactable = false,
			ZIndex = 62,
		})
	end
	flip.label = label

	flip.normalFill = Gui.tint("buttonFill", Gui.colors.button)
	flip.fieldOutline = Gui.tint("border", Gui.colors.border)
	local tiles: { { button: TextButton, stroke: UIStroke, caption: TextLabel, icon: Frame } } = {}
	flip.tiles = tiles
	local optionButtons: { [string]: TextButton } = {}
	flip.optionButtons = optionButtons
	local layoutsByName: { [string]: Enum.ParticleFlipbookLayout } = { Custom = Helpers.layouts.Custom }
	flip.layoutsByName = layoutsByName
	local gridChoices: { Registry.Option } = {}
	flip.gridChoices = gridChoices

	label(menu, "LayoutLabel", "Layout", 9, 5, 0, 12).AutomaticSize = Enum.AutomaticSize.X

	for index, option in options do
		local tile = Gui.button(menu, "", {
			Name = option.layout.Name,
			Position = UDim2.fromOffset(5 + (index - 1) * 38, 20),
			Size = UDim2.fromOffset(35, 36),
			ZIndex = 61,
		})
		local tileCorner = tile:FindFirstChildOfClass("UICorner") :: UICorner
		tileCorner.CornerRadius = UDim.new(0, 4)

		local glyph = Icons.mount(tile, option.icon, Gui.colors.muted, 15, 1)
		glyph.Name, glyph.AnchorPoint, glyph.Position = "GridGlyph", Vector2.zero, UDim2.fromOffset(10, 5)
		local tileLabel = label(tile, "Caption", option.caption, 0, 22, 35, 12)
		tileLabel.TextXAlignment = Enum.TextXAlignment.Center
		table.insert(
			tiles,
			{ button = tile, stroke = Gui.stroke(tile, Gui.colors.accent), caption = tileLabel, icon = glyph }
		)

		optionButtons[option.layout.Name], layoutsByName[option.layout.Name] = tile, option.layout
		Tooltip.attach(
			tile,
			option.caption .. " grid — Split the texture into a " .. option.caption .. " flipbook sheet.",
			scope
		)

		table.insert(
			gridChoices,
			{ value = option.layout.Name, title = option.caption, icon = "LayoutCards" }
		)

		scope:track(tile.Activated:Connect(function()
			flip.choose(option.layout)
		end))
	end

	local custom = Gui.button(menu, "", {
		Name = "Custom",
		Position = UDim2.fromOffset(5, 60),
		Size = UDim2.fromOffset(149, 24),
		ZIndex = 61,
	})
	flip.custom = custom
	local customCorner = custom:FindFirstChildOfClass("UICorner") :: UICorner
	customCorner.CornerRadius = UDim.new(0, 4)

	flip.customLabel = label(custom, "Caption", "Custom", 8, 0, 49, 24, 11)
	local multiply = Gui.button(custom, "×", {
		Name = "Multiply",
		Position = UDim2.fromOffset(89, 0),
		Size = UDim2.fromOffset(14, 24),
		BackgroundTransparency = 1,
		TextColor3 = Gui.colors.muted,
		TextSize = 11,
		ZIndex = 64,
	})
	flip.multiply = multiply
	multiply:SetAttribute("PFXCompactHint", true)

	Tooltip.attach(multiply, "Square grid — Set columns and rows to the same number.", scope)
	Tooltip.attach(custom, "Custom grid — Type your own columns and rows for this flipbook.", scope)
	optionButtons.Custom = custom
	table.insert(gridChoices, { value = "Custom", title = "Custom", icon = "LayoutCards" })
end

-- Marks the chosen grid.
function Tiles.createSelection(flip: Context.Context)
	local scope = flip.scope
	local menu = flip.menu
	local custom = flip.custom

	local customStroke = Gui.stroke(custom, Gui.colors.accent)
	local axisSelection: { (boolean) -> () } = {}
	flip.axisSelection = axisSelection

	scope:track(custom.Activated:Connect(function()
		flip.choose(Helpers.layouts.Custom)
	end))

	local function paintSelection()
		local selected = if flip.pendingCustom then Helpers.layouts.Custom else flip.state.FlipbookLayout
		local highlight = Theme.highlight(menu)
		local function paintTile(button: TextButton, stroke: UIStroke, labelView: TextLabel, active: boolean)
			button.BackgroundTransparency = if active then 0.8 else 0
			Gui.paint(button, "BackgroundColor3", if active then highlight else flip.normalFill)
			stroke.Color, stroke.Enabled = highlight, active
			labelView.TextColor3 = if active then Gui.colors.text else Gui.colors.muted
		end

		for index, tile in flip.tiles do
			local active = selected == options[index].layout
			paintTile(tile.button, tile.stroke, tile.caption, active)
			tile.icon:SetAttribute("PFXFixedPalette", active)
			Icons.color(tile.icon, if active then highlight else Gui.colors.muted)
		end

		local active = selected == Helpers.layouts.Custom
		paintTile(custom, customStroke, flip.customLabel, active)

		for _, setSelected in axisSelection do
			setSelected(active)
		end
	end
	flip.paintSelection = paintSelection

	local themeConnection = Theme.observe(menu, paintSelection)
	if themeConnection then
		scope:track(themeConnection)
	end
end

return Tiles
