--!strict
-- The frames, buttons and labels of the shelf.
local Confirm = require(script.Parent.Parent.ConfirmDialog)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Read = require(script.Parent.Parent.Parent.studio.SettingsRead)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Context = require(script.Parent.Context)

local Parts = {}

-- Creates the title, the tabs, the list and the footer.
function Parts.create(shelf: Context.Context)
	local scope = shelf.scope
	local hint = shelf.hint

	local root = Gui.frame(shelf.parent, {
		Name = "ColorPresets",
		Position = UDim2.fromOffset(0, 240),
		Size = UDim2.new(1, 0, 1, -240),
		BackgroundTransparency = 1,
	})
	shelf.root = root
	root:SetAttribute("PFXWheelOwner", "ColorPalette")

	local known, savedExpanded = Read.get(shelf.pluginInstance, Context.EXPANDED_KEY, true)
	shelf.expanded = savedExpanded ~= false
	shelf.unsureExpanded = not known
	local toggleButton = Instance.new("TextButton")
	shelf.toggleButton = toggleButton
	toggleButton.Name, toggleButton.Text = "PresetsToggle", "Presets"
	toggleButton.Position, toggleButton.Size = UDim2.fromOffset(12, 0), UDim2.fromOffset(60, 20)
	toggleButton.Font, toggleButton.TextSize = Enum.Font.Gotham, 12
	toggleButton.TextColor3, toggleButton.TextXAlignment = Gui.colors.muted, Enum.TextXAlignment.Left
	toggleButton.BackgroundTransparency, toggleButton.BorderSizePixel = 1, 0
	toggleButton.AutoButtonColor, toggleButton.Selectable = false, false
	toggleButton.Parent = root
	local toggleCaption = Gui.label(toggleButton, {
		Name = "Caption",
		Text = toggleButton.Text,
		TextSize = 12,
		Font = toggleButton.Font,
		TextColor3 = toggleButton.TextColor3,
		TextXAlignment = toggleButton.TextXAlignment,
		Size = UDim2.fromOffset(60, 16),
	})

	toggleButton.Text = ""
	require(script.Parent.Parent.ButtonFeedback).captionHover(toggleButton, toggleCaption, scope)

	shelf.tabs = Gui.frame(root, {
		Name = "Categories",
		Position = UDim2.fromOffset(8, 20),
		Size = UDim2.new(1, -16, 0, 26),
		BackgroundTransparency = 1,
	})

	shelf.list = Gui.scroller(root, {
		Name = "Variants",
		Position = UDim2.fromOffset(12, 50),
		Size = UDim2.new(1, -24, 1, -88),
		CanvasSize = UDim2.new(),
	})

	local footer = Gui.frame(root, {
		Name = "ShelfFooter",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -4),
		Size = UDim2.new(1, -24, 0, 28),
	})
	shelf.footer = footer

	local trashButton = Gui.button(footer, "", {
		Name = "TrashGradient",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -32, 0, 0),
		Size = UDim2.fromOffset(28, 28),
	})
	shelf.trashButton = trashButton

	local restoreButton = Gui.button(footer, "", {
		Name = "RestoreGradients",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(28, 28),
	})
	shelf.restoreButton = restoreButton

	Icons.mount(trashButton, "TrashSoft", Gui.colors.text, 16)
	restoreButton:SetAttribute("PFXCenterHint", true)
	shelf.restoreIcon = Icons.mount(restoreButton, "ShelfReset", Gui.colors.muted, 16)
	local dialog = Confirm.get(shelf.input)
	shelf.dialog = dialog
	shelf.resetState = nil
	local function closeReset()
		shelf.resetState = nil
		dialog.dismiss(root)
	end
	shelf.closeReset = closeReset

	scope:addCleanup(closeReset)
	local trashStroke = Gui.stroke(trashButton, Tokens.presets.dangerText)
	trashStroke.Name, trashStroke.Enabled = "DropTarget", false

	if hint then
		hint(trashButton, "Drag a gradient here to delete it", scope)
		hint(restoreButton, "Reset Shelf", scope)
	end
end

return Parts
