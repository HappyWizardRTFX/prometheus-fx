--!strict
-- The fields for the name of a new preset.
local Gui = require(script.Parent.Parent.Gui)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local NameEditor = {}

-- Creates the fields.
function NameEditor.create(menu: Context.Context)
	local editor = Gui.frame(
		menu.body,
		{ Name = "PresetNameEditor", BackgroundTransparency = 1, Visible = false, ZIndex = 76 }
	)
	menu.editor = editor

	local editorMissing = Gui.frame(editor, {
		Name = "PresetPicture",
		Position = UDim2.fromOffset(0, 3),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = Gui.tint("presetMissingPicture", Tokens.presets.missingPicture),
		ZIndex = 76,
		Visible = false,
	})
	menu.editorMissing = editorMissing
	Gui.corner(editorMissing, 3)

	local editorPicture = Instance.new("ImageLabel")
	menu.editorPicture = editorPicture
	editorPicture.Name, editorPicture.BackgroundTransparency, editorPicture.ZIndex = "SnapshotPicture", 1, 76
	editorPicture.Size, editorPicture.Position, editorPicture.ScaleType =
		UDim2.fromOffset(16, 16), UDim2.fromOffset(1, 1), Enum.ScaleType.Fit
	editorPicture.Active, editorPicture.Selectable, editorPicture.Visible = false, false, false
	editorPicture.Parent = editorMissing

	local name = Gui.textbox(editor, {
		Name = "PresetName",
		Text = "",
		Font = Enum.Font.Gotham,
		TextSize = 11,
		ClearTextOnFocus = false,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		RichText = false,
		ZIndex = 77,
	})
	menu.name = name
	Helpers.corner(name, 4)

	Gui.stroke(name, Gui.tint("selStroke", Tokens.colors.selStroke, nil, true))
	local namePad = Instance.new("UIPadding")
	namePad.PaddingLeft, namePad.PaddingRight, namePad.Parent = UDim.new(0, 6), UDim.new(0, 6), name

	menu.editHint = Gui.label(editor, {
		Name = "PresetNameHint",
		Text = "",
		Font = Enum.Font.Gotham,
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		RichText = false,
		ZIndex = 76,
	})

	local save = Gui.button(editor, "Save", {
		Name = "SavePresetName",
		TextSize = 10,
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		TextColor3 = Tokens.colors.primaryText,
		ZIndex = 77,
	})
	menu.save = save

	local cancel = Gui.button(editor, "Cancel", {
		Name = "CancelPresetName",
		TextSize = 10,
		BackgroundColor3 = Gui.tint("segFill", Tokens.colors.segFill),
		TextColor3 = Tokens.colors.segText,
		ZIndex = 77,
	})
	menu.cancel = cancel

	Helpers.corner(save, 4)
	Helpers.corner(cancel, 4)
	save.BackgroundTransparency, cancel.BackgroundTransparency = 1, 1

	local saveVisual = Gui.frame(editor, {
		Name = "SaveVisual",
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		ZIndex = 76,
		Visible = false,
	})
	menu.saveVisual = saveVisual

	local cancelVisual = Gui.frame(editor, {
		Name = "CancelVisual",
		BackgroundColor3 = Gui.tint("segFill", Tokens.colors.segFill),
		ZIndex = 76,
		Visible = false,
	})
	menu.cancelVisual = cancelVisual

	Gui.corner(saveVisual, 4)
	Gui.corner(cancelVisual, 4)
end

return NameEditor
