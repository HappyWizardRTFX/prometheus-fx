--!strict
-- The Curves page: accuracy, limits, new keys and the life strip.
local Gui = require(script.Parent.Parent.Gui)
local FieldOutline = require(script.Parent.Parent.FieldOutline)
local Icons = require(script.Parent.Parent.Icons)
local Cards = require(script.Parent.Parent.SettingsCards)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Context = require(script.Parent.Context)

local CurvePage = {}

-- The card that sets how closely the game copies a curve.
function CurvePage.createAccuracy(window: Context.Context)
	local scope = window.scope
	local defaultValue = window.defaultValue

	local fit = window.card("Editor", "FitAccuracy", 84)
	window.fit = fit
	local toleranceLabel = Cards.label(fit, "Fit accuracy", 6)
	window.toleranceLabel = toleranceLabel
	local fitHint = Cards.label(fit, "Fewer points: lighter. More points: closer to your curve.", 42, 14)
	window.fitHint = fitHint
	Cards.masterTextSize(fitHint, 11)

	fitHint.TextColor3 = Gui.colors.dim
	Gui.textMinimum(fitHint, 3)

	local modes = Cards.choices(
		fit,
		scope,
		"Accuracy",
		{
			{ "Loose", "Loose" },
			{ "Normal", "Normal" },
			{ "Precise", "Precise" },
			{ "Custom", "Custom" },
		},
		8,
		function(value)
			window.chooseAccuracy(value)
		end
	)
	window.modes = modes

	for i, name in { "Loose", "Normal", "Precise", "Custom" } do
		local button = modes.buttons[name]
		button.Position = UDim2.new(0.36 + (i - 1) * 0.15, 0, 0, 8)
		button.Size = UDim2.new(0.15, -4, 0, button.Size.Y.Offset)
	end

	toleranceLabel.Size = UDim2.new(0.35, -10, 0, 30)
	fit:SetAttribute("PFXSettingLayout", "compact")

	local tolerance = Gui.textbox(fit, {
		Name = "Tolerance",
		Position = UDim2.fromOffset(10, 46),
		Size = UDim2.new(1, -90, 0, 26),
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		Font = Enum.Font.RobotoMono,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		ZIndex = 93,
	})
	window.tolerance = tolerance
	FieldOutline.attach(tolerance, window.input, scope, Gui.tint("chipStroke", Tokens.colors.chipStroke))

	local padding = Instance.new("UIPadding")
	padding.PaddingLeft, padding.PaddingRight = UDim.new(0, 8), UDim.new(0, 24)
	padding.Parent = tolerance

	local fieldIcon = Icons.mount(window.tabButtons.Editor, "ScrubArrows", Gui.colors.dim, 14)
	fieldIcon.Parent = tolerance
	fieldIcon.Position = UDim2.new(1, -14, 0.5, 0)

	window.reset = Gui.button(fit, "Default", {
		Name = "ResetTolerance",
		Position = UDim2.new(1, -74, 0, 46),
		Size = UDim2.fromOffset(64, 26),
		TextSize = 10,
		ZIndex = 93,
	})

	local numericHelp = Cards.label(fit, "", 76, 20)
	window.numericHelp = numericHelp
	numericHelp.TextSize = 10
	numericHelp.Visible = false

	local function dragHelp(): string
		return "Drag left/right or type a number. "
			.. Gui.number(defaultValue() / 10)
			.. " - "
			.. Gui.number(defaultValue() * 10)
	end
	window.dragHelp = dragHelp
end

-- Switches for the rules of the graph, and the copy for the game.
function CurvePage.createRules(window: Context.Context)
	local scope = window.scope
	local pages = window.pages
	local buttons = window.buttons
	local add = window.add
	local invoke = window.invoke
	local toggle = window.toggle

	local curveRules = Gui.frame(
		pages.Editor,
		{ Name = "CurveRules", Size = UDim2.new(1, -6, 0, 40), BackgroundTransparency = 1, ZIndex = 92 }
	)

	local ruleRows = Instance.new("UIListLayout")
	window.ruleRows = ruleRows
	ruleRows.SortOrder, ruleRows.Padding = Enum.SortOrder.LayoutOrder, UDim.new(0, 6)
	ruleRows.Parent = curveRules
	add("Editor", curveRules, 40)

	toggle(
		"Editor",
		"Crossing",
		"Keys can pass",
		"Drag past neighbours",
		"SettingKeysPass",
		false,
		curveRules
	)

	toggle(
		"Editor",
		"KeepRange",
		"Keep in range",
		"Transparency 0–1, Size and Brightness ≥ 0",
		"SettingKeepRange",
		false,
		curveRules
	)

	buttons.Crossing:SetAttribute("Hint", "Keys can pass each other")
	buttons.KeepRange:SetAttribute(
		"Hint",
		"Stop curves at limits that make sense. Off: no limits, like Roblox's own editor."
	)

	toggle(
		"Editor",
		"DragValues",
		"Show numbers while dragging",
		"A small value tag follows the key",
		"SettingDragValues",
		true
	)

	toggle(
		"Editor",
		"ShapeBar",
		"Key shape bar",
		"Smooth, Broken, Linear, Step and Tangents",
		"SettingShapeBar",
		true
	)

	toggle(
		"Editor",
		"SnapGlow",
		"Light up Snap while held",
		"Turn it off if the flicker bothers you.",
		"SettingSnapGlow",
		true
	)

	local gameCopy = window.card("Panel", "GameCopy", 54)
	local copyTitle = Cards.label(gameCopy, "Copy for the game", 2)
	copyTitle.TextSize = 11

	local copyHint = Cards.label(
		gameCopy,
		"Makes a clean copy of the selected effect without editor-only data. Ship the copy, keep the original to edit later.",
		20,
		30
	)
	window.copyHint = copyHint
	copyHint.TextWrapped, copyHint.TextSize, copyHint.Size = true, 10, UDim2.new(1, -120, 0, 30)

	Cards.masterTextSize(copyHint, 11)

	local copyButton = Gui.button(gameCopy, "Make copy", {
		Name = "Export",
		Position = UDim2.new(1, -110, 0, 18),
		Size = UDim2.fromOffset(100, 22),
		TextSize = 10,
		ZIndex = 93,
	})
	window.copyButton = copyButton
	buttons.Export = copyButton

	scope:track(copyButton.Activated:Connect(function()
		invoke("Export")
	end))

	local reload = Gui.button(
		pages.Diagnostics,
		"Re-read the selected emitter",
		{ Name = "Refresh", Size = UDim2.new(1, -6, 0, 32), TextSize = 11, ZIndex = 92 }
	)
	window.reload = reload
	buttons.Refresh = reload

	add("Diagnostics", reload, 32)
	scope:track(reload.Activated:Connect(function()
		invoke("Refresh")
	end))

	toggle(
		"Diagnostics",
		"LogWheelEvents",
		"Log wheel events",
		"Prints each wheel event to Output for a bug report",
		"Example"
	)
end

-- What happens when a key goes past the edge.
function CurvePage.createEdge(window: Context.Context)
	-- Picking an emitter always fits its curve now; this toggle (same icon)
	-- refits after a gesture in Off-screen / Stop. Grow does it by itself.
	window.toggle("Editor", "RefitOnRelease", "Refit after I let go", "Show the curve again", "SettingRefit")
	local edgeHeight = 58
	window.edgeHeight = edgeHeight
	local edge = window.card("Editor", "EdgeBehavior", edgeHeight)
	window.edge = edge
	Cards.label(edge, "When a key goes past the edge", 0)

	local edgeChoices = Cards.choices(
		edge,
		window.scope,
		"Edge",
		{
			{ "Grow", "Grow the graph" },
			{ "Free", "Let it go off-screen" },
			{ "Stop", "Stop at the edge" },
		},
		22,
		function(value)
			window.invoke("EdgeBehavior", value)
		end
	)
	window.edgeChoices = edgeChoices

	for _, button in edgeChoices.buttons do
		button.TextWrapped = true
	end
end

-- The shape of new keys, and the life strip.
function CurvePage.createNewKeys(window: Context.Context)
	local scope = window.scope
	local card = window.card
	local invoke = window.invoke
	local toggles = window.toggles
	local toggle = window.toggle

	local keyCard = card("Editor", "NewKeyShape", 56)
	window.keyCard = keyCard
	Cards.label(keyCard, "New keys start as", 0)

	local keyShapes = Cards.choices(
		keyCard,
		scope,
		"NewKeyShape",
		{
			{ "Smooth", "Smooth" },
			{ "Broken", "Broken" },
		},
		20,
		function(value)
			return invoke("NewKeyShape", value)
		end
	)
	window.keyShapes = keyShapes

	local keyTangents = Cards.choices(
		keyCard,
		scope,
		"NewKeyTangents",
		{
			{ "Tangents", "Tangents" },
		},
		20,
		function()
			return invoke("NewKeyTangents", not window.prefs.newKeyTangents)
		end,
		"New key tangents"
	)
	window.keyTangents = keyTangents

	local keyChoices = { keyShapes.buttons.Smooth, keyShapes.buttons.Broken, keyTangents.buttons.Tangents }
	window.keyChoices = keyChoices
	local keyGlyphs, keyCaptions = {}, {}
	window.keyGlyphs, window.keyCaptions = keyGlyphs, keyCaptions

	for i, kind in { "Auto", "Break", "Weighted" } do
		local button = keyChoices[i]
		button.Size = UDim2.fromOffset(1, 20)
		local icon = Icons.mount(button, kind, Gui.colors.muted, 14)
		icon.Position, icon.Name = UDim2.new(0, 13, 0.5, 0), "ShapeIcon"
		keyGlyphs[i] = icon

		local caption = Gui.label(button, {
			Name = "Caption",
			Position = UDim2.fromOffset(23, 0),
			Size = UDim2.new(1, -27, 1, 0),
			Text = button.Text,
			Font = button.Font,
			TextSize = 12,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = 94,
		})
		Cards.masterTextSize(caption, 12.5, 9)

		button.Text = ""
		keyCaptions[i] = caption
	end

	local keyCheck = Icons.mount(keyChoices[3], "Check", Gui.colors.accent, 14)
	window.keyCheck = keyCheck
	Icons.scale(keyCheck, 12 / 14)
	keyCheck.Name, keyCheck.Position = "TangentsCheck", UDim2.new(1, -12, 0.5, 0)

	Gui.frame(keyChoices[2], {
		Name = "Divider",
		Position = UDim2.new(1, 6, 0.5, 0),
		Size = UDim2.fromOffset(1, 14),
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Gui.colors.border,
		Interactable = false,
		ZIndex = 94,
	})

	local bottom = card("Editor", "BottomNumbers", 56)
	window.bottom = bottom
	Cards.label(bottom, "Number size in the bottom panel", 0)

	window.heights = Cards.choices(
		bottom,
		scope,
		"Bottom",
		{
			{ "72", "Small" },
			{ "108", "Medium" },
			{ "144", "Large" },
		},
		20,
		function(value)
			invoke("InspectorHeight", tonumber(value))
		end
	)

	-- The life strip belongs to the curve editor (moved from Panel).
	toggle(
		"Editor",
		"LifeStrip",
		"Particle life strip",
		"One particle from birth to death",
		"SettingLifeStrip"
	)

	toggle("Editor", "LifeStripTexture", "Show the emitter's texture", "Use the emitter's image", "LifeStrip")
	local textureToggle = toggles.LifeStripTexture.button
	local stripTextureHeight = 30

	-- The entire texture row stands 22 px inside its parent row.
	local indent = Gui.frame(window.pages.Editor, {
		Name = "LifeStripTexture",
		Size = UDim2.new(1, -6, 0, stripTextureHeight),
		BackgroundTransparency = 1,
	})

	for _, item in window.content.Editor do
		if item.object == textureToggle then
			item.object = indent
			break
		end
	end

	textureToggle.Parent = indent
	textureToggle.Position = UDim2.fromOffset(22, 0)
	textureToggle.Size = UDim2.new(1, -22, 0, stripTextureHeight)

	for _, label in { toggles.LifeStripTexture.title, toggles.LifeStripTexture.hint } do
		label.Position = UDim2.fromOffset(12, label.Position.Y.Offset)
		label.Size = UDim2.new(1, -84, 0, label.Size.Y.Offset)
	end
end

return CurvePage
