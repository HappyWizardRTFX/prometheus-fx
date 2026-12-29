--!strict
-- The fields of the selected stop: time, color and Remove.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Context = require(script.Parent.Context)

local Fields = {}

-- Creates the fields.
function Fields.create(editor: Context.Context)
	local scope = editor.scope
	local hint = editor.hint
	local root = editor.root

	local time = Gui.textbox(
		root,
		{ Name = "ColorTime", Position = UDim2.fromOffset(18, 206), Size = UDim2.fromOffset(100, 30) }
	)
	editor.time = time

	local hex = Gui.textbox(
		root,
		{ Name = "ColorHex", Position = UDim2.fromOffset(130, 206), Size = UDim2.fromOffset(104, 30) }
	)
	editor.hex = hex

	editor.timeLabel = Gui.label(root, {
		Text = "Time",
		Position = UDim2.fromOffset(12, 184),
		Size = UDim2.fromOffset(26, 26),
		TextSize = 10,
	})

	editor.colorLabel = Gui.label(root, {
		Text = "Color",
		Position = UDim2.fromOffset(12, 212),
		Size = UDim2.fromOffset(28, 26),
		TextSize = 10,
	})

	local swatch = Gui.button(
		root,
		"",
		{ Name = "SelectedColor", Position = UDim2.fromOffset(50, 212), Size = UDim2.fromOffset(146, 26) }
	)
	editor.swatch = swatch

	if hint then
		hint(swatch, "Point color — Click to pick a new color for the selected point.", scope)
	end

	local chip = Gui.frame(swatch, {
		Name = "ColorChip",
		Position = UDim2.fromOffset(4, 3),
		Size = UDim2.fromOffset(60, 20),
		Interactable = false,
	})
	editor.chip = chip
	chip:SetAttribute("PFXUserColor", true)

	Gui.corner(chip, 3)
	hex.Parent, hex.Position, hex.Size, hex.TextSize =
		swatch, UDim2.fromOffset(70, 0), UDim2.fromOffset(72, 26), 10
	hex.BackgroundTransparency = 1
	time.Position, time.Size = UDim2.fromOffset(50, 184), UDim2.fromOffset(116, 26)

	editor.stopTitle = Gui.label(root, {
		Name = "StopTitle",
		Text = "P1",
		Position = UDim2.fromOffset(174, 184),
		Size = UDim2.fromOffset(64, 26),
		TextSize = 10,
	})

	editor.selectedHint = Gui.label(root, {
		Name = "StopHint",
		Text = "Click a point to edit it. Ctrl + click or double-click adds one.",
		Position = UDim2.fromOffset(12, editor.inspectorTop + 8),
		Size = UDim2.new(1, -24, 0, 40),
		TextSize = 10,
		TextWrapped = true,
		TextXAlignment = Enum.TextXAlignment.Center,
	})

	local remove = Gui.button(root, "", {
		Name = "DeleteStop",
		Position = UDim2.new(1, -38, 0, 184),
		Size = UDim2.fromOffset(26, 26),
	})
	editor.remove = remove
	editor.removeOutline = Icons.mount(remove, "RemovePoint", Gui.colors.text, 16)
	local removeMinus = Icons.mount(remove, "RemovePointMinus", Gui.colors.text, 16)
	editor.removeMinus = removeMinus
	removeMinus:SetAttribute("PFXUserColor", true)

	remove:SetAttribute("PFXCompactHint", true)

	if hint then
		hint(remove, "Delete point — Remove the selected color point from the gradient.", scope)
	end
end

return Fields
