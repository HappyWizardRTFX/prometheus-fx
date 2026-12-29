--!strict
-- The small buttons over the picture.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Context = require(script.Parent.Context)

local PreviewButtons = {}

-- Creates the background and edges buttons.
function PreviewButtons.create(editor: Context.Context)
	local scope = editor.scope
	local hint = editor.hint

	-- Calm canvas overlays. Background is an icon toggle, not a label.
	local function ghost(name: string, text: string, size: Vector2): TextButton
		local button = Gui.button(editor.canvas, text, {
			Name = name,
			Size = UDim2.fromOffset(size.X, size.Y),
			TextSize = 11,
			BackgroundColor3 = Gui.tint("textureWell", Gui.colors.textureWell),
			BackgroundTransparency = 0.25,
			TextColor3 = Gui.colors.muted,
			ZIndex = 4,
		})
		Gui.corner(button, 5)

		return button
	end
	editor.ghost = ghost

	local background = ghost("PreviewBackground", "", Vector2.new(26, 26))
	editor.background = background
	background.AnchorPoint, background.Position = Vector2.new(1, 0), UDim2.new(1, -6, 0, 6)
	editor.checkerOn = Icons.mount(background, "CheckerOn", Gui.colors.muted, 16)
	local checkerOff = Icons.mount(background, "CheckerOff", Gui.colors.muted, 16)
	editor.checkerOff = checkerOff
	checkerOff.Visible = false

	local edges = ghost("PreviewEdges", "", Vector2.new(26, 26))
	editor.edges = edges
	edges.AnchorPoint, edges.Position = Vector2.new(1, 0), UDim2.new(1, -36, 0, 6)
	local edgesIcon = Icons.mount(edges, "TextureEdges", Gui.colors.muted, 16)
	local noEdgesIcon = Icons.mount(edges, "TextureEdgesOff", Gui.colors.muted, 16)
	noEdgesIcon.Visible = false
	edges:SetAttribute("Hint", "Texture edges: on")

	if hint then
		hint(edges, "Texture edges: on")
	end

	local function toggleEdges()
		editor.edgesOn = not editor.edgesOn
		edgesIcon.Visible, noEdgesIcon.Visible = editor.edgesOn, not editor.edgesOn
		edges:SetAttribute("Hint", if editor.edgesOn then "Texture edges: on" else "Texture edges: off")
		editor.place()
	end
	editor.toggleEdges = toggleEdges

	Registry.control(edges, scope, "Texture.Edges", "Texture edges", "Texture", "TextureEdges", toggleEdges)
	scope:track(edges.Activated:Connect(toggleEdges))
end

-- Creates the Settings button and connects the background button.
function PreviewButtons.createSettings(editor: Context.Context)
	local scope = editor.scope
	local hint = editor.hint
	local openSettings = editor.openSettings
	local diskCaption = editor.diskCaption
	local background = editor.background

	local settings = Gui.button(
		editor.root,
		"",
		{ Name = "Settings", Position = UDim2.new(1, -38, 0, 8), Size = UDim2.fromOffset(26, 26) }
	)
	Icons.mount(settings, "Settings", Gui.colors.muted)

	settings:SetAttribute("PFXLongHintDelay", true)

	if hint then
		hint(settings, "Settings — Change how the editor looks and works.")
	end

	settings.Visible = openSettings ~= nil
	scope:track(settings.Activated:Connect(function()
		if openSettings then
			openSettings()
		end
	end))

	Registry.tag(settings, "OpenSettings")

	local function syncBackground()
		editor.checker.Visible = editor.empty.Visible or not editor.preferBlack
		editor.checkerOn.Visible, editor.checkerOff.Visible = not editor.preferBlack, editor.preferBlack

		background:SetAttribute(
			"Hint",
			if editor.preferBlack
				then "Background: dark — Switch back to the checkerboard behind the texture."
				else "Background: checker — Switch to a dark background behind the texture."
		)
	end
	editor.syncBackground = syncBackground

	local function setBlack(black: boolean)
		editor.preferBlack = black
		syncBackground()
		editor.place()
	end
	editor.setBlack = setBlack

	if hint then
		hint(background, "Background: checker — Switch to a dark background behind the texture.")
	end

	Registry.control(
		background,
		scope,
		"Texture.Background",
		"Preview background",
		"Texture",
		"CheckerOn",
		function()
			setBlack(not editor.preferBlack)
		end
	)

	local registry = Registry.of(diskCaption)
	if registry then
		registry:exclude(diskCaption, "FROM DISK", "Label")
	end

	scope:track(background.Activated:Connect(function()
		setBlack(not editor.preferBlack)
	end))
end

return PreviewButtons
