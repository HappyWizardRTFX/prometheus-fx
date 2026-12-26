--!strict
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local PanelScale = require(script.Parent.PanelScale)
local DesignColors = require(script.Parent.DesignTokens).colors
local Gui = require(script.Parent.Gui)
local FieldOutline = require(script.Parent.FieldOutline)
local Icons = require(script.Parent.Icons)
local Cards = require(script.Parent.SettingsCards)
local Action = require(script.Parent.ActionLease)
local Tooltip = require(script.Parent.Tooltip)
local Scope = require(script.Parent.Scope)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Shortcuts = require(script.Parent.Parent.editor.ShortcutController)
local Input = require(script.Parent.InputAdapter)
local Numeric = require(script.Parent.NumericControl)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)
local Draft = require(script.Parent.TextDraft)
local Names = require(script.Parent.Parent.editor.ShortcutNames)
local Accuracy = require(script.Parent.Parent.editor.FitAccuracy)
local Types = require(script.Parent.Parent.Shared.Types)
local PopupResize = require(script.Parent.PopupResize)
local Tokens = require(script.Parent.DesignTokens)
local Catalog = require(script.Parent.SettingsCatalog)
local RailLayout = require(script.Parent.Parent.editor.RailLayout)
local Layout = require(script.Parent.PanelLayout)
local ChoiceRowLayout = require(script.Parent.ChoiceRowLayout)
local NumberFormat = require(script.Parent.Parent.editor.NumberFormat)
local NewButtonSettings = require(script.Parent.NewButtonSettings)
local NewEffects = require(script.Parent.Parent.editor.NewEffectDefaults)
local TintCard = require(script.Parent.TintCard)
local AccentCard = require(script.Parent.AccentCard)
local AccentPalette = require(script.Parent.AccentPalette)
local PopupScale = require(script.Parent.PopupScale)
local SettingsScaleControls = require(script.Parent.SettingsScaleControls)
local SettingsExamples = require(script.Parent.SettingsExamples)
local SettingsSearch = require(script.Parent.SettingsSearch)
local ThemeChoices = require(script.Parent.ThemeChoices)
local MouseSettings = require(script.Parent.MouseSettings)
local LightBrightness = require(script.Parent.LightBrightness)
local PanelSizeCard = require(script.Parent.PanelSizeCard)
local ShortcutRow = require(script.Parent.ShortcutRow)
local ConflictView = require(script.Parent.BindingConflictView)
local Help = require(script.Parent.HelpContent)
local HelpData = require(script.Parent.Parent.editor.UIHelpData)
local Settings = {}
Settings.display = Names.display
export type AccuracyPort = {
	mode: () -> string,
	choose: (string) -> boolean,
	artifact: () -> Types.CompiledArtifact?,
	definition: (() -> Types.PropertyDefinition)?,
	counts: (() -> { [string]: number }?)?,
}
export type ShortcutPort = {
	read: () -> (boolean, string?),
	write: (string, string, string, () -> boolean) -> (boolean, string?),
	transaction: (({ [string]: string }, { [string]: string }, () -> boolean) -> (boolean, string?))?,
}
function Settings.new(
	root: Frame,
	scope: Scope.Scope,
	prefs: Preferences.Settings,
	action: (string, any?) -> boolean?,
	toleranceChanged: (number, boolean?) -> boolean?,
	save: () -> (),
	input: Input.Input?,
	defaultTolerance: (number | (() -> number))?,
	_hasToleranceOverride: (() -> boolean)?,
	_automaticTolerance: (() -> boolean)?,
	numericContext: (() -> Draft.Context?)?,
	accuracy: AccuracyPort?,
	_inspectorOwner: Frame?,
	shortcutPort: ShortcutPort?,
	runtimePort: {
		read: () -> (string, string, string, boolean, boolean?, any?),
		activate: () -> (),
		remove: (() -> boolean)?,
		auto: (() -> (boolean, string))?,
		toggleAuto: (() -> ())?,
	}?,
	exampleHistory: SettingsExamples.History?
)
	local function defaultValue(): number
		return if type(defaultTolerance) == "function" then defaultTolerance() else defaultTolerance or 0.01
	end
	local settle: () -> boolean
	local scaleOwner = if input then input.root else root
	local frame = Gui.frame(root, {
		Name = "Settings",
		Active = true,
		Visible = false,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Position = UDim2.fromOffset(12, 12),
		Size = UDim2.new(1, -24, 1, -24),
		ZIndex = 90,
		ClipsDescendants = true,
	})
	local examples = SettingsExamples.new(frame, scaleOwner, scope, input, prefs, function(size)
		action("ExampleSize", size)
	end, exampleHistory)
	Gui.corner(frame, 7)
	Gui.stroke(frame, Gui.tint("border", Gui.colors.border))
	local shield = Gui.button(root, "", {
		Name = "SettingsShield",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.colors.black,
		BackgroundTransparency = 0.7,
		Visible = false,
		Active = true,
		InputSink = Enum.InputSink.All,
		AutoButtonColor = false,
		ZIndex = 89,
	})
	shield:SetAttribute("PFXControlKind", "Backdrop")
	if input then
		input:addModal(shield, frame)
	end
	local sizing = PopupResize.new(root, frame, scope, input, function()
		return Vector2.new(prefs.settingsWidth, prefs.settingsHeight)
	end, function(size, position)
		prefs.settingsWidth, prefs.settingsHeight = size.X, size.Y
		prefs.settingsX, prefs.settingsY = position.X, position.Y
		save()
	end, function()
		return Vector2.new(prefs.settingsX, prefs.settingsY)
	end, function()
		return settle()
	end, Vector2.new(344, 260))
	frame:SetAttribute(PopupScale.attribute, prefs.settingsScale)
	PopupScale.attach(frame, frame, scope, sizing.reconcile, Vector2.new(344, 260), true)
	sizing.handles.Move.Position = UDim2.fromOffset(3, 7)
	sizing.handles.Move.Size = UDim2.new(1, -158, 0, 30)
	local grip = Icons.mount(sizing.handles.Move, "Grip", Tokens.colors.grip, 16)
	grip.AnchorPoint = Vector2.zero
	grip.Position = UDim2.fromOffset(0, 5)
	local windowTitle = Cards.label(sizing.handles.Move, "Settings", 0, 26)
	-- Grip[16] body ends at column10; its one-alpha AA fringe ends at11.
	local titleLeft = (10 + 1) + 6
	windowTitle.Position = UDim2.fromOffset(titleLeft, 0)
	windowTitle.Size, windowTitle.TextSize = UDim2.new(1, -(titleLeft + 2), 0, 26), 13
	windowTitle.TextTruncate = Enum.TextTruncate.AtEnd
	local tabs = Gui.frame(frame, {
		Name = "Tabs",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 38),
		Size = UDim2.new(1, -16, 0, 40),
		ZIndex = 91,
	})
	local pages: { [string]: ScrollingFrame } = {}
	local tabButtons: { [string]: TextButton } = {}
	local page = "Editor"
	local diagnosticsReturn = "Editor"
	local function context()
		return Catalog.context(
			(frame:GetAttribute("Module") :: string?) or "Curves",
			(frame:GetAttribute("EditorKind") :: string?) or "ScalarEnvelope"
		)
	end
	local editAction: string? = nil
	local searchView: any = nil
	local function searching(): boolean
		return searchView ~= nil and searchView.active()
	end
	local keyEpoch = 0
	local toleranceDraft: any = nil
	local render: () -> ()
	local layoutPending: RBXScriptConnection? = nil
	local layoutRevision = 0
	local layoutRequested: (() -> ())? = nil
	local bindingReveal: RBXScriptConnection? = nil
	local function cancelLayout()
		layoutRevision += 1
		if layoutPending then
			layoutPending:Disconnect()
			layoutPending = nil
		end
	end
	local setPage: (string) -> boolean
	local chooseAccuracy: (string) -> boolean
	-- Every content card participates in the same layout; hidden graph-only
	-- cards are removed from Color's content, not placed behind disabled rows.
	local content: { [string]: { { object: GuiObject, height: number, graphOnly: boolean } } } = {}
	for _, name in { "Editor", "Theme", "Panel", "Keys", "Mouse", "Emitter", "Texture", "Diagnostics" } do
		pages[name] = Gui.scroller(frame, {
			Name = name,
			Position = UDim2.fromOffset(8, 96),
			Size = UDim2.new(1, -16, 1, -126),
			CanvasSize = UDim2.new(),
			Visible = name == page,
			ZIndex = 91,
		})
		local inset = Instance.new("UIPadding")
		inset.PaddingTop, inset.PaddingBottom = UDim.new(0, 2), UDim.new(0, 2)
		inset.PaddingLeft, inset.PaddingRight = UDim.new(0, 2), UDim.new(0, 2)
		inset.Parent = pages[name]
		pages[name].AutomaticCanvasSize = Enum.AutomaticSize.Y
		local flow = Instance.new("UIListLayout")
		flow.Name, flow.SortOrder = "Rows", Enum.SortOrder.LayoutOrder
		flow.Padding = UDim.new(0, if name == "Editor" or name == "Panel" or name == "Theme" then 6 else 8)
		flow.Parent = pages[name]
		content[name] = {}
	end
	local buttons: { [string]: TextButton } = {}
	local function add(name: string, object: GuiObject, height: number, graphOnly: boolean?)
		table.insert(content[name], { object = object, height = height, graphOnly = graphOnly == true })
	end
	local function card(name: string, id: string, height: number, graphOnly: boolean?): Frame
		local object = Cards.new(pages[name], id, height)
		add(name, object, height, graphOnly)
		return object
	end
	local function section(pageName: string, id: string, text: string, spacious: boolean?)
		local height = if spacious then 31 else 24
		local row = Gui.frame(
			pages[pageName],
			{ Name = id, Size = UDim2.new(1, -6, 0, height), BackgroundTransparency = 1, ZIndex = 92 }
		)
		local label = Cards.label(row, text, 0, 18)
		label.Position, label.Size, label.TextSize, label.Font =
			UDim2.fromOffset(0, 0),
			UDim2.new(1, 0, 0, height - (if spacious then 12 else 6)),
			if spacious then 14 else 13,
			Enum.Font.GothamMedium
		label.FontFace = Font.new(label.FontFace.Family, Enum.FontWeight.SemiBold)
		Gui.paint(label, "TextColor3", Gui.colors.muted)
		label.AutomaticSize, row.AutomaticSize = Enum.AutomaticSize.Y, Enum.AutomaticSize.Y
		local padding = Instance.new("UIPadding")
		padding.PaddingTop = UDim.new(0, if spacious then 6 else 0)
		padding.PaddingBottom, padding.Parent = UDim.new(0, 6), row
		add(pageName, row, height)
	end
	section("Editor", "CurveBehavior", "Behavior — how the curve moves")
	section("Editor", "CurveRecommended", "Recommended - keep these on", true)
	section("Editor", "CurveLook", "Look — what you see on the graph", true)
	section("Editor", "CurveGame", "In the game — how exactly the game copies your curve")
	section("Panel", "PanelHeading", "Panel — the editor itself")
	section("Panel", "PanelGame", "For the game")
	local panelSize = PanelSizeCard.new(pages.Panel, scope, input, function()
		return prefs.panelScale
	end, function()
		local owner = PanelScale.panelRoot(scaleOwner)
		return if owner then (owner:GetAttribute("PFXPanelScaleMaximum") :: number?) or 200 else 200
	end, function(value)
		return action("PanelSize", value) ~= false
	end, function(value)
		action("PreviewPanelSize", value)
	end)
	add("Panel", panelSize.root, 98)
	local function invoke(name: string, value: any?): boolean
		if not settle() then
			return false
		end
		local accepted = action(name, value) ~= false
		render()
		return accepted
	end
	for _, name in { "Editor", "Theme", "Panel", "Keys", "Mouse" } do
		local button = Gui.button(tabs, "", {
			Name = name,
			Size = UDim2.fromOffset(1, 40),
			ZIndex = 92,
		})
		local kind = if name == "Editor" then "CurveTab" else if name == "Theme" then "ThemeTab" else name
		local icon = Icons.mount(button, kind, Gui.colors.muted, 16)
		icon.Name = "TabIcon"
		icon.Position = UDim2.new(0.5, 0, 0, 13)
		local caption = Cards.label(button, name, 24)
		caption.Name = "Caption"
		caption.Position, caption.Size = UDim2.fromOffset(0, 24), UDim2.new(1, 0, 0, 14)
		caption.TextSize, caption.TextXAlignment = 10, Enum.TextXAlignment.Center
		tabButtons[name] = button
		scope:track(button.Activated:Connect(function()
			setPage(if name == "Editor" then context().page else name)
		end))
	end
	local railCard = card("Panel", "RailColumn", 258)
	Cards.label(railCard, "Left column", 0, 24)
	local columnRows: { [string]: TextButton } = {}
	local columnLabels: { [string]: TextLabel } = {}
	local columnPress: { [string]: (InputObject) -> boolean } = {}
	do
		local symbols = {
			Curves = "CurveTab",
			Emitter = "EmitterTab",
			Texture = "Texture",
			Solo = "Solo",
			Select = "SelectEmitters",
			Paths = "Paths",
			New = "New",
		}
		local indicator = Gui.frame(railCard, {
			Name = "ColumnDrop",
			Size = UDim2.new(1, -16, 0, 2),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			Interactable = false,
			Visible = false,
			ZIndex = 96,
		})
		for index, id in RailLayout.defaultOrder do
			local row = Gui.button(railCard, "", {
				Name = "Rail" .. id,
				Position = UDim2.fromOffset(8, 24 + (index - 1) * 28),
				Size = UDim2.new(1, -16, 0, 25),
				TextXAlignment = Enum.TextXAlignment.Left,
				ZIndex = 93,
			})
			local label = Gui.label(row, {
				Text = id,
				Font = row.Font,
				TextSize = row.TextSize,
				Position = UDim2.fromOffset(29, 0),
				Size = UDim2.new(1, -57, 1, 0),
				ZIndex = row.ZIndex + 1,
				Interactable = false,
			})
			label:SetAttribute("PFXPressPassThrough", true)
			columnLabels[id] = label
			local icon = Icons.mount(row, symbols[id], Gui.colors.muted, 16)
			icon.Name, icon.Position = "ColumnIcon", UDim2.new(0, 14, 0.5, 0)
			local mark = Icons.mount(row, "Check", Gui.colors.accent, 16)
			mark.Name, mark.AnchorPoint, mark.Position =
				"ColumnVisible", Vector2.new(1, 0.5), UDim2.new(1, -8, 0.5, 0)
			columnRows[id] = row
			scope:track(row.Activated:Connect(function(event)
				if not input or (not Input.isButton(event, "Left") and not input:modalBlocked(row)) then
					invoke("RailVisibility", id)
				end
			end))
			local function press(event: InputObject): boolean
				if
					not input
					or not Input.isButton(event, "Left")
					or input.active
					or input:modified(event)
					or input:isBlocked(event, row)
					or not input:claimPress(event)
				then
					return false
				end
				local before = RailLayout.project(prefs.railOrder, prefs.railHidden)
				local from = assert(table.find(before.order, id), "Unknown left-column action")
				local start = input:position(railCard)
				local dragging = false
				local function destination(p: Vector2): number
					return math.clamp(from + math.round((p.Y - start.Y) / 28), 1, #before.order)
				end
				input:begin(event, row, function()
					dragging = true
					local target = destination(input:position(railCard))
					indicator.Position =
						UDim2.fromOffset(8, 23 + (target - 1) * 28 + (if target > from then 27 else 0))
					indicator.Visible = target ~= from
				end, function(cancel)
					indicator.Visible = false
					if cancel or not frame.Visible or page ~= "Panel" then
						return
					end
					local finish = input:position(railCard)
					if dragging or (finish - start).Magnitude >= 4 then
						if input:inside(railCard) then
							invoke(
								"RailReorder",
								{ from = from, target = destination(finish), before = before }
							)
						end
					elseif input:inside(row) then
						invoke("RailVisibility", id)
					end
				end, true)
				return true
			end
			columnPress[id] = press
			scope:track(row.InputBegan:Connect(press))
		end
	end
	local columnReset = Gui.button(railCard, "Restore default column", {
		Name = "RestoreColumn",
		Position = UDim2.fromOffset(8, 224),
		Size = UDim2.new(1, -16, 0, 26),
		ZIndex = 93,
	})
	scope:track(columnReset.Activated:Connect(function()
		invoke("RailRestore")
	end))
	do
		local registry = Registry.of(railCard)
		if registry then
			for _, row in columnRows do
				registry:exclude(row, row.Text, "Helper")
			end
			registry:exclude(columnReset, columnReset.Text, "Helper")
		end
	end
	local toggles: { [string]: any } = {}
	local curveRowIcons = {
		Crossing = true,
		KeepRange = true,
		RefitOnRelease = true,
		ShapeBar = true,
		LifeStrip = true,
		DragValues = true,
		SnapGlow = true,
		Bump = true,
		ModeFeedback = true,
	}
	local function toggle(
		pageName: string,
		name: string,
		titleText: string,
		help: string,
		icon: string,
		graphOnly: boolean?,
		parent: Instance?
	)
		local control = Cards.toggle(
			parent or pages[pageName],
			scope,
			name,
			titleText,
			help,
			icon,
			function()
				return invoke(name)
			end,
			function(event)
				return examples.hit(name, event)
			end,
			if pageName == "Editor" and curveRowIcons[name]
				then "compactIcon"
				elseif
					pageName == "Editor"
					or pageName == "Diagnostics"
					or name == "ShowTooltips"
					or name == "MutedInExplorer"
				then "compact"
				else nil
		)
		buttons[name], toggles[name] = control.button, control
		if not parent then
			add(pageName, control.button, control.button.Size.Y.Offset, graphOnly)
		end
	end
	toggle(
		"Panel",
		"ShowTooltips",
		"Show tooltips",
		"Hover hints in the editor. Settings hints always stay.",
		"Example"
	)
	local newButton = NewButtonSettings.new(pages.Panel, scope, invoke)
	add("Panel", newButton.root, 72)
	local fit = card("Editor", "FitAccuracy", 84)
	local toleranceLabel = Cards.label(fit, "Fit accuracy", 6)
	local fitHint = Cards.label(fit, "Fewer points: lighter. More points: closer to your curve.", 42, 14)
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
			chooseAccuracy(value)
		end
	)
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
	FieldOutline.attach(tolerance, input, scope, Gui.tint("chipStroke", Tokens.colors.chipStroke))
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft, padding.PaddingRight = UDim.new(0, 8), UDim.new(0, 24)
	padding.Parent = tolerance
	local fieldIcon = Icons.mount(tabButtons.Editor, "ScrubArrows", Gui.colors.dim, 14)
	fieldIcon.Parent = tolerance
	fieldIcon.Position = UDim2.new(1, -14, 0.5, 0)
	local reset = Gui.button(fit, "Default", {
		Name = "ResetTolerance",
		Position = UDim2.new(1, -74, 0, 46),
		Size = UDim2.fromOffset(64, 26),
		TextSize = 10,
		ZIndex = 93,
	})
	local numericHelp = Cards.label(fit, "", 76, 20)
	numericHelp.TextSize = 10
	numericHelp.Visible = false
	local function dragHelp(): string
		return "Drag left/right or type a number. "
			.. Gui.number(defaultValue() / 10)
			.. " - "
			.. Gui.number(defaultValue() * 10)
	end
	local curveRules = Gui.frame(
		pages.Editor,
		{ Name = "CurveRules", Size = UDim2.new(1, -6, 0, 40), BackgroundTransparency = 1, ZIndex = 92 }
	)
	local ruleRows = Instance.new("UIListLayout")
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
	local gameCopy = card("Panel", "GameCopy", 54)
	local copyTitle = Cards.label(gameCopy, "Copy for the game", 2)
	copyTitle.TextSize = 11
	local copyHint = Cards.label(
		gameCopy,
		"Makes a clean copy of the selected effect without editor-only data. Ship the copy, keep the original to edit later.",
		20,
		30
	)
	copyHint.TextWrapped, copyHint.TextSize, copyHint.Size = true, 10, UDim2.new(1, -120, 0, 30)
	Cards.masterTextSize(copyHint, 11)
	local copyButton = Gui.button(gameCopy, "Make copy", {
		Name = "Export",
		Position = UDim2.new(1, -110, 0, 18),
		Size = UDim2.fromOffset(100, 22),
		TextSize = 10,
		ZIndex = 93,
	})
	buttons.Export = copyButton
	scope:track(copyButton.Activated:Connect(function()
		invoke("Export")
	end))
	local reload = Gui.button(
		pages.Diagnostics,
		"Re-read the selected emitter",
		{ Name = "Refresh", Size = UDim2.new(1, -6, 0, 32), TextSize = 11, ZIndex = 92 }
	)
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
	local modeCard = card("Theme", "ThemeMode", 96)
	Cards.label(modeCard, "Theme", 5)
	local appearance = ThemeChoices.modes(modeCard, scope, function(value)
		invoke("ThemeMode", value)
	end, function()
		return prefs.lightBrightness
	end, function()
		return prefs.accent
	end, function()
		return prefs.accentCustom
	end)
	local brightness = LightBrightness.new(modeCard, scope, function()
		return prefs.lightBrightness
	end, function(value, commit)
		return invoke("LightBrightness", { value = value, commit = commit })
	end, function()
		return AccentPalette.normalize(prefs.accent), prefs.accentCustom
	end)
	local envelopeCard = card("Theme", "EnvelopeFill", 66)
	Cards.label(envelopeCard, "Envelope fill", 4)
	examples.register("EnvelopeFill", envelopeCard, false)
	local envelopeChoices = Cards.choices(
		envelopeCard,
		scope,
		"EnvelopeFill",
		{
			{ "Default", "Theme default" },
			{ "Filled", "Filled" },
			{ "Outline", "Outline" },
		},
		30,
		function(value)
			return invoke("EnvelopeFill", value)
		end
	)
	local gridCard = card("Theme", "GridStyle", 66)
	Cards.label(gridCard, "Curve grid", 4)
	local gridChoices = Cards.choices(
		gridCard,
		scope,
		"GridStyle",
		{
			{ "Open", "Open" },
			{ "Rulers", "Rulers" },
			{ "Original", "Original" },
		},
		30,
		function(value)
			return invoke("GridStyle", value)
		end
	)
	local tintRoot = card("Theme", "PanelColor", 94)
	local tint = TintCard.new(tintRoot, scope, function()
		return prefs.themeTint
	end, function(value)
		return invoke("ThemeTint", value)
	end, function(value)
		return action("ThemeTint", value) ~= false
	end, input)
	local accentRoot = card("Theme", "AccentColor", 94)
	local accent = AccentCard.new(accentRoot, scope, function()
		return prefs.accent
	end, function(value)
		return invoke("Accent", value)
	end, function()
		return prefs.accentCustom
	end, function(value)
		return invoke("AccentCustom", value)
	end, function(value)
		return action("AccentCustom", value) ~= false
	end, input)
	-- Picking an emitter always fits its curve now; this toggle (same icon)
	-- refits after a gesture in Off-screen / Stop. Grow does it by itself.
	toggle("Editor", "RefitOnRelease", "Refit after I let go", "Show the curve again", "SettingRefit")
	local edgeHeight = 58
	local edge = card("Editor", "EdgeBehavior", edgeHeight)
	Cards.label(edge, "When a key goes past the edge", 0)
	local edgeChoices = Cards.choices(
		edge,
		scope,
		"Edge",
		{
			{ "Grow", "Grow the graph" },
			{ "Free", "Let it go off-screen" },
			{ "Stop", "Stop at the edge" },
		},
		22,
		function(value)
			invoke("EdgeBehavior", value)
		end
	)
	for _, button in edgeChoices.buttons do
		button.TextWrapped = true
	end
	local growCard = card("Editor", "GrowSpeed", 34)
	local growTitle = Cards.label(growCard, "How fast the graph grows", 2, 28)
	growTitle.TextSize, growTitle.Size = 13, UDim2.new(0.45, -10, 0, 16)
	local growValue = Gui.textbox(
		growCard,
		{ Text = "0.1×", ClearTextOnFocus = false, BackgroundTransparency = 1, ZIndex = 97 }
	)
	growValue.Name = "GrowValue"
	growValue.AnchorPoint = Vector2.new(1, 0)
	growValue.Position, growValue.Size, growValue.TextSize =
		UDim2.new(1, -10, 0, 6), UDim2.fromOffset(38, 20), 10
	growValue.TextXAlignment, growValue.Font = Enum.TextXAlignment.Right, Enum.Font.RobotoMono
	local slowIcon = Icons.mount(growCard, "GrowSlow", Gui.colors.muted, 16)
	slowIcon.Visible = false
	slowIcon.Position = UDim2.fromOffset(20, 40)
	local fastIcon = Icons.mount(growCard, "GrowFast", Gui.colors.muted, 16)
	fastIcon.Visible = false
	fastIcon.Position = UDim2.new(1, -20, 0, 40)
	local growTrack = Gui.frame(growCard, {
		Name = "GrowTrack",
		Position = UDim2.new(0.45, 0, 0, 16),
		Size = UDim2.new(0.55, -62, 0, 3),
		BackgroundColor3 = Gui.tint("border", Gui.colors.border),
		Interactable = false,
		ZIndex = 93,
	})
	Gui.corner(growTrack, 2)
	local growFill = Gui.frame(growTrack, {
		Name = "GrowFill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		Interactable = false,
		ZIndex = 94,
	})
	Gui.corner(growFill, 2)
	Gui.frame(growCard, {
		Name = "GrowDefaultTick",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.725, -31, 0, 18),
		Size = UDim2.fromOffset(2, 10),
		BackgroundColor3 = Gui.tint("secondaryInk", Gui.colors.dim),
		Interactable = false,
		ZIndex = 94,
	})
	local growKnob = Gui.frame(growCard, {
		Name = "GrowKnob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(10, 10),
		BackgroundColor3 = Gui.tint("knobSurface", Gui.colors.text),
		Interactable = false,
		ZIndex = 95,
	})
	Gui.corner(growKnob, 8)
	local growHit = Gui.button(growCard, "", {
		Name = "GrowHit",
		Position = UDim2.new(0.45, 0, 0, 6),
		Size = UDim2.new(0.55, -56, 0, 24),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		ZIndex = 96,
	})
	Tooltip.attach(growHit, "Grow speed — Click or drag to change how fast the graph expands.", scope)
	local growHelp = Cards.label(growCard, "only for Grow the graph", 18, 12)
	growHelp.Size, growHelp.TextColor3 = UDim2.new(0.45, -10, 0, 12), Gui.colors.dim
	Cards.masterTextSize(growHelp, 11)
	Gui.textMinimum(growHelp, 3)
	local function growText(value: number): string
		return string.format("%.2g×", value)
	end
	Cards.favoriteNumber({ growCard, growHit, growValue }, "GrowSpeed", "Grow speed", function()
		return prefs.growSpeed
	end, function(value)
		return invoke("GrowSpeed", value)
	end, growText)
	-- Drag updates the local preview. Releasing the pointer writes once.
	local growBefore: number? = nil
	local growShown: number? = nil
	local growDraftEditing = function(): boolean
		return false
	end
	local function renderGrow()
		local speed = growShown or prefs.growSpeed
		local fraction = math.log10(speed * 100) / 2
		growFill.Size = UDim2.fromScale(fraction, 1)
		growKnob.Position = UDim2.new(0.45 + 0.55 * fraction, -62 * fraction, 0, 18)
		if not growValue:IsFocused() and not growDraftEditing() then
			growValue.Text = growText(speed)
		end
	end
	local growOwner = { closed = false, message = "", emit = renderGrow }
	local function growContext(): Draft.Context?
		return if frame.Visible and not scope.destroyed
			then { owner = growOwner, epoch = 0, revision = prefs.growSpeed, keyId = "GrowSpeed" }
			else nil
	end
	local growDraft = Draft.bind(growValue, scope, growContext, function(text)
		local n = Arithmetic.evaluate(text, prefs.growSpeed)
		return n ~= nil and n >= 0.01 and n <= 1 and action("GrowSpeed", n) ~= false
	end, function()
		return prefs.growSpeed
	end)
	-- Native focus can clear before the draft handler consumes FocusLost.
	growDraftEditing = growDraft.editing
	growDraft.enableLive({
		read = function()
			return prefs.growSpeed
		end,
		clamp = function(n)
			return n
		end,
		begin = function()
			growBefore, growShown = prefs.growSpeed, prefs.growSpeed
			return true
		end,
		change = function(n)
			if n < 0.01 or n > 1 then
				return false
			end
			growShown = n
			action("PreviewGrowSpeed", n)
			renderGrow()
			return true
		end,
		finish = function(cancel)
			local before, shown = growBefore, growShown
			growBefore, growShown = nil, nil
			if not cancel and before == prefs.growSpeed and shown and shown ~= before then
				action("GrowSpeed", shown)
			end
			action("PreviewGrowSpeed", prefs.growSpeed)
			renderGrow()
		end,
	})
	local function growValuePress(event: InputObject)
		if not input then
			return
		end
		local resetPressed = Input.isButton(event, "Right")
		local selectText = not resetPressed
			and (
				input:matches("allText", event, nil, growValue)
				or (
					Input.isButton(event, "Left")
					and input:snapshot(event, nil, growValue).action == "double-click"
				)
			)
		if (not resetPressed and not selectText) or input:isBlocked(event, growValue) then
			return
		end
		input:blockPress(event)
		if resetPressed then
			growDraft.cancel()
			growValue:ReleaseFocus(false)
			invoke("ResetGrowSpeed", 0.1)
			-- A deferred FocusLost must keep the freshly rendered reset value.
			growDraft.capture()
		else
			Numeric.selectAll(growValue)
		end
	end
	scope:track(growValue.InputBegan:Connect(growValuePress))
	local function growBegin(): boolean
		if scope.destroyed or growBefore ~= nil then
			return false
		end
		growBefore, growShown = prefs.growSpeed, prefs.growSpeed
		return true
	end
	local function growPreview(value: number): boolean
		if growBefore == nil then
			return false
		end
		growShown = value
		renderGrow()
		return true
	end
	local function growFinish(cancel: boolean)
		local before, value = growBefore, growShown
		growBefore, growShown = nil, nil
		if before == nil or scope.destroyed then
			return
		end
		if not cancel and value ~= nil and value ~= before then
			invoke("GrowSpeed", value)
		else
			renderGrow()
		end
	end
	local function growValueAt(x: number): number
		local width = math.max(1, PanelScale.logicalSize(growTrack, growHit).X)
		return 0.01 * 100 ^ math.clamp(x / width, 0, 1)
	end
	local function growPress(event: InputObject)
		if
			not input
			or event.UserInputType ~= Enum.UserInputType.MouseButton1
			or input:isBlocked(event, growHit)
		then
			return
		end
		if input.wheel then
			input.wheel.finish(false)
		end
		input:finish(false)
		if not growBegin() then
			return
		end
		local function move(position: Vector2)
			if not growPreview(growValueAt(position.X)) then
				input:finish(true)
			end
		end
		input:begin(event, growHit, move, growFinish)
		move(input:position(growHit))
	end
	scope:track(growHit.InputBegan:Connect(growPress))
	toggle("Editor", "ModeFeedback", "Ripple keys", "One soft ring, barely there", "SettingRipple")
	toggle("Editor", "Bump", "Bump at limits", "A short line flashes at the limit", "SettingBump")
	local keyCard = card("Editor", "NewKeyShape", 56)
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
	local keyTangents = Cards.choices(
		keyCard,
		scope,
		"NewKeyTangents",
		{
			{ "Tangents", "Tangents" },
		},
		20,
		function()
			return invoke("NewKeyTangents", not prefs.newKeyTangents)
		end,
		"New key tangents"
	)
	local keyChoices = { keyShapes.buttons.Smooth, keyShapes.buttons.Broken, keyTangents.buttons.Tangents }
	local keyGlyphs, keyCaptions = {}, {}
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
	Cards.label(bottom, "Number size in the bottom panel", 0)
	local heights = Cards.choices(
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
	-- S1 puts the entire texture row 22 px inside its parent row.
	local indent = Gui.frame(pages.Editor, {
		Name = "LifeStripTexture",
		Size = UDim2.new(1, -6, 0, stripTextureHeight),
		BackgroundTransparency = 1,
	})
	for _, item in content.Editor do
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
	local newEffects = card("Theme", "NewEffects", 116)
	Cards.label(newEffects, "Texture for new effects", 6)
	local textureButtons: { [string]: TextButton } = {}
	local textureStrokes: { [string]: UIStroke } = {}
	local textureLabels: { TextLabel } = {}
	for i, option in NewEffects.options do
		local button = Gui.button(newEffects, "", {
			Name = "TextureChoice" .. i,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new((i - 0.5) / #NewEffects.options, 0, 0, 34),
			Size = UDim2.fromOffset(40, 40),
			BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
			ZIndex = 93,
		})
		Tooltip.attach(
			button,
			"Default texture: " .. option.label .. " — Use this picture when creating new effects.",
			scope
		)
		local image = Instance.new("ImageLabel")
		image.Name, image.BackgroundTransparency, image.BorderSizePixel = "Thumbnail", 1, 0
		image.Position, image.Size = UDim2.fromOffset(2, 2), UDim2.new(1, -4, 1, -4)
		image.Image, image.ScaleType, image.ZIndex, image.Interactable =
			option.texture, Enum.ScaleType.Fit, 94, false
		image.Parent = button
		Gui.corner(image, 4)
		local stroke = Gui.stroke(button, Gui.tint("selStroke", Tokens.colors.selStroke, nil, true))
		stroke.Enabled = false
		local caption = Gui.label(newEffects, {
			Text = option.label,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new((i - 0.5) / #NewEffects.options, 0, 0, 78),
			Size = UDim2.fromOffset(44, 12),
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Gui.colors.muted,
			TextMinimum = 3,
			ZIndex = 93,
		})
		caption.Name = "TextureLabel" .. i
		caption.TextTruncate = Enum.TextTruncate.AtEnd
		textureLabels[i] = caption
		textureButtons[option.texture], textureStrokes[option.texture] = button, stroke
		scope:track(button.Activated:Connect(function()
			invoke("NewEffectTexture", option.texture)
		end))
	end
	local newHelp = Cards.label(newEffects, "New effects start with Rate 10 and this texture.", 94, 16)
	newHelp.TextSize, newHelp.TextColor3 = 10, Gui.colors.dim
	Gui.textMinimum(newHelp, 3)
	local pathsCard = card("Theme", "PathSettings", 324)
	local selectionCard = card("Panel", "SelectionPolicy", 158)
	Cards.label(selectionCard, "When the selection isn't an emitter", 5)
	local selectionHint = Cards.label(selectionCard, "Nothing selected, or a Part, Model or other object", 24)
	selectionHint.TextColor3 = Gui.colors.muted
	local policyChoices = Cards.choices(
		selectionCard,
		scope,
		"SelectionPolicy",
		{
			{ "Keep", "Keep the editor" },
			{ "HideEmpty", "Hide when nothing is selected" },
			{ "Hide", "Hide" },
		},
		47,
		function(value)
			return invoke("SelectionPolicy", value)
		end
	)
	require(script.Parent.PanelPolicyPictures).mount(policyChoices.buttons, scope, prefs)
	local shortcutIntro = card("Keys", "ShortcutHelp", 60)
	local help = Cards.label(shortcutIntro, "Click a shortcut to change it. Esc cancels.", 6, 48)
	help.TextWrapped, help.TextSize = true, 10
	help.Size = UDim2.new(1, -100, 0, 48)
	local keyConflictCounter = Gui.label(shortcutIntro, {
		Name = "ConflictCounter",
		Text = "0 conflicts",
		Position = UDim2.new(1, -88, 0, 2),
		Size = UDim2.fromOffset(78, 14),
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Gui.colors.muted,
		ZIndex = 94,
	})
	local bindings: { [string]: TextButton } = {}
	local resetKeys: { [string]: TextButton } = {}
	local removeKeys: { [string]: TextButton } = {}
	local removeIcons: { [string]: Frame } = {}
	local removeActions: { [string]: any } = {}
	local bindingValues: { [string]: TextLabel } = {}
	local bindingActions: { [string]: any } = {}
	local resetActions: { [string]: any } = {}
	local keySaving = false
	local keyRows: { [string]: Frame } = {}
	local keyConflicts: { [string]: any } = {}
	local pendingKey: any = nil
	local resolveKeyConflict: (string) -> boolean
	local function clearKeyConflicts()
		for _, view in keyConflicts do
			view.clear()
		end
		pendingKey = nil
	end
	local function presentKeyConflict(name: string, chord: string, message: string)
		clearKeyConflicts()
		local other = Names.conflict(prefs.shortcuts, name, chord)
		if not other then
			help.Text = message
			return
		end
		pendingKey = {
			name = name,
			chord = chord,
			other = other,
			before = prefs.shortcuts[name],
			otherBefore = prefs.shortcuts[other],
			epoch = keyEpoch,
		}
		local view = keyConflicts[name]
		if not view then
			view = ConflictView.new(keyRows[name], scope, 34, function(mode)
				return resolveKeyConflict(mode)
			end)
			keyConflicts[name] = view
		end
		view.show(
			message,
			Names.labels[other]
				or (keyRows[other] and (keyRows[other]:FindFirstChild("Command") :: TextLabel).Text)
				or other,
			Names.display(prefs.shortcuts[name] or ""),
			Names.plan(prefs.shortcuts, name, chord, "Swap") ~= nil,
			true
		)
	end
	local hints = if input
		then Tooltip.get(
			PanelScale.panelRoot(input.root)
				or (if type(input.widget) == "table" then (input.widget :: any).container else input.widget)
		)
		else nil
	local function keyHint(button: GuiObject, text: string)
		button:SetAttribute("HintDelay", 1)
		if hints then
			hints.register(button, text, scope)
		else
			button:SetAttribute("Hint", text)
		end
	end
	local tabHints: { [string]: string } = {
		Curve = "Curve — Change how the curve graph moves and looks.",
		Color = "Color — Change how the color gradient editor works.",
		Emitter = "Emitter — Choose how Emitter tracks are arranged and shown.",
		Texture = "Texture — Control flipbook sync and try-on labels.",
		Theme = "Theme — Pick Dark, Studio or Light mode and your highlight color.",
		Panel = "Panel — Adjust panel size, left bar buttons and game script.",
		Keys = "Keys — View or change keyboard shortcuts.",
		Mouse = "Mouse — View or change mouse clicks, drags and wheel actions.",
	}
	for name, button in tabButtons do
		keyHint(button, tabHints[name] or name)
	end
	for id in HelpData.Curve do
		local row = buttons[id] or pages.Editor:FindFirstChild(id, true)
		if row and row:IsA("GuiObject") then
			local model = Help.card("Curve", id, prefs.mouse, prefs.shortcuts)
			if model then
				keyHint(row, Help.plain(model))
				Help.apply(row, model)
			end
		end
	end
	keyHint(gridChoices.buttons.Open, "Show only the main time and value lines.")
	keyHint(gridChoices.buttons.Rulers, "Keep ticks along the edges and a line at zero.")
	keyHint(gridChoices.buttons.Original, "Use the original grid for the current theme and highlight.")
	keyHint(brightness.buttons.Grey, "Grey: calmer, less light")
	keyHint(brightness.buttons.Soft, "Soft: default")
	keyHint(brightness.buttons.White, "White: crisp, brightest")
	keyHint(panelSize.smaller, "Decrease panel size by 5%")
	keyHint(panelSize.bigger, "Increase panel size by 5%")
	local footer = Gui.button(frame, "Diagnostics", {
		Name = "Diagnostics",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -12, 1, -8),
		Size = UDim2.fromOffset(98, 22),
		BackgroundTransparency = 1,
		TextSize = 10,
		ZIndex = 92,
	})
	local mouseView = MouseSettings.new(
		pages.Mouse,
		scope,
		prefs,
		function(row, h)
			add("Mouse", row, h)
		end,
		invoke,
		examples,
		keyHint,
		function()
			render()
		end,
		input,
		footer
	)
	local actionLabels: { [string]: string } = Names.labels
	local keyOwner = { closed = false, message = "", emit = function() end }
	scope:addCleanup(function()
		keyOwner.closed = true
	end)
	local reveal: (string, string?, (() -> ())?) -> boolean
	local function beginBinding(name: string): boolean
		if not bindings[name] or not frame.Visible or (page ~= "Keys" and not searching()) then
			return false
		end
		if searching() and searchView and searchView.box:IsFocused() then
			searchView.box:ReleaseFocus(false)
		end
		clearKeyConflicts()
		keyEpoch += 1
		editAction = name
		help.Text = "Press a key · Esc cancels"
		render()
		if searching() then
			return true
		end
		local row = keyRows[name]
		local scroller = pages.Keys
		if bindingReveal then
			bindingReveal:Disconnect()
		end
		local epoch = keyEpoch
		bindingReveal = game:GetService("RunService").Heartbeat:Once(function()
			if epoch ~= keyEpoch or scope.destroyed or not frame.Visible or page ~= "Keys" then
				return
			end
			bindingReveal = nil
			local relativeY = PanelScale.logicalPosition(row, scroller).Y
			local viewport = PanelScale.logicalSize(scroller).Y
			if relativeY < 0 or relativeY + PanelScale.logicalSize(row).Y > viewport then
				local scroll = PanelScale.canvasPosition(scroller)
				PanelScale.setCanvasPosition(
					scroller,
					Vector2.new(scroll.X, math.max(0, scroll.Y + relativeY - 4))
				)
			end
		end)
		return true
	end
	local function writeBinding(name: string, chord: string, resolution: string?): boolean
		if keySaving then
			help.Text = "Shortcuts are saving; try again."
			return false
		end
		local epoch = keyEpoch
		local function current(): boolean
			return not scope.destroyed
				and frame.Parent ~= nil
				and frame.Visible
				and (page == "Keys" or searching())
				and keyEpoch == epoch
		end
		if not current() then
			return false
		end
		local plan, conflictMessage = Names.plan(prefs.shortcuts, name, chord, resolution)
		if not plan then
			if searching() then
				reveal("Keys", "KeyRow" .. name)
			end
			presentKeyConflict(name, chord, conflictMessage or "Choose another shortcut.")
			render()
			return false
		end
		local expected, desired = {}, {}
		local changes = 0
		for _, id in Names.list(plan) do
			if plan[id] ~= (prefs.shortcuts[id] or "") then
				expected[id], desired[id] = prefs.shortcuts[id] or "", plan[id]
				changes += 1
			end
		end
		local saved, problem = true, nil
		keySaving = true
		help.Text = "Saving local shortcut..."
		render()
		if shortcutPort then
			local ok, value, reason
			if shortcutPort.transaction then
				ok, value, reason = pcall(shortcutPort.transaction, expected, desired, current)
			elseif changes <= 1 then
				ok, value, reason = pcall(shortcutPort.write, name, prefs.shortcuts[name], chord, current)
			else
				ok, value, reason = true, false, "Atomic shortcut changes are unavailable."
			end
			saved, problem = ok and value == true, if ok then reason else "Shortcut save failed; try again."
		else
			for _, id in Names.list(plan) do
				prefs.shortcuts[id] = plan[id]
			end
			save()
		end
		keySaving = false
		if not current() then
			if not scope.destroyed and frame.Parent and frame.Visible then
				render()
			end
			return saved
		end
		if saved then
			clearKeyConflicts()
			editAction = nil
			keyEpoch += 1
			help.Text = "Local shortcut saved."
		else
			help.Text = problem or "Shortcut save is unconfirmed; try again."
		end
		render()
		return saved
	end
	resolveKeyConflict = function(mode: string): boolean
		if mode == "Cancel" then
			clearKeyConflicts()
			editAction = nil
			keyEpoch += 1
			help.Text = "Shortcut change cancelled."
			render()
			return true
		end
		local pending = pendingKey
		if not pending or keyEpoch ~= pending.epoch or (mode ~= "Swap" and mode ~= "TurnOff") then
			return false
		end
		if
			prefs.shortcuts[pending.name] ~= pending.before
			or prefs.shortcuts[pending.other] ~= pending.otherBefore
			or Names.conflict(prefs.shortcuts, pending.name, pending.chord) ~= pending.other
		then
			presentKeyConflict(pending.name, pending.chord, "Bindings changed. Review this choice again.")
			render()
			return false
		end
		return writeBinding(pending.name, pending.chord, mode)
	end
	local function resetBinding(name: string): boolean
		if
			not resetKeys[name]
			or not frame.Visible
			or (page ~= "Keys" and not searching())
			or keySaving
			or (prefs.shortcuts[name] or "") == (Preferences.defaults[name] or "")
		then
			return false
		end
		editAction = nil
		keyEpoch += 1
		return writeBinding(name, Preferences.defaults[name] or "")
	end
	local function removeBinding(name: string): boolean
		if not removeKeys[name] or (prefs.shortcuts[name] or "") == "" then
			return false
		end
		return writeBinding(name, "")
	end
	local function ensureKeyRow(name: string)
		local entry = ShortcutRow.new(pages.Keys, name, actionLabels[name])
		examples.register("Keys_" .. name, entry.row, false)
		local command = entry.row:FindFirstChild("Command") :: TextLabel
		local example = entry.row:FindFirstChild("Example")
		if example and example:IsA("GuiButton") then
			local right = example.Position.X.Offset - example.Size.X.Offset - 4
			command.Size = UDim2.new(1, right - command.Position.X.Offset, 0, 34)
		end
		keyRows[name] = entry.row
		local button, resetKey, remove = entry.bind, entry.reset, entry.remove
		bindings[name], bindingValues[name], resetKeys[name], removeKeys[name], removeIcons[name] =
			button, entry.value, resetKey, remove, entry.closeIcon
		add("Keys", entry.row, 34)
		local registry = Registry.of(entry.row)
		if registry then
			for _, control in { button, resetKey, remove } do
				registry:exclude(control, actionLabels[name], "Helper")
			end
		end
		keyHint(entry.row, "")
		keyHint(button, "")
		resetKey:SetAttribute("PFXCenterHint", true)
		keyHint(
			resetKey,
			"Back to "
				.. (
					if (Preferences.defaults[name] or "") == ""
						then "unbound"
						else Names.display(Preferences.defaults[name])
				)
		)
		keyHint(remove, "Remove shortcut")
		if input then
			local function keyContext(): Draft.Context?
				if not frame.Visible or page ~= "Keys" then
					return nil
				end
				return { owner = keyOwner, epoch = keyEpoch, revision = 0, keyId = name }
			end
			bindingActions[name] = Action.bind(button, scope, input, keyContext, function()
				return keyEpoch
			end, function()
				return not keySaving
			end, function()
				return beginBinding(name)
			end)
			removeActions[name] = Action.bind(remove, scope, input, keyContext, function()
				return keyEpoch
			end, function()
				return not keySaving and (prefs.shortcuts[name] or "") ~= ""
			end, function()
				return removeBinding(name)
			end)
			resetActions[name] = Action.bind(resetKey, scope, input, keyContext, function()
				return keyEpoch
			end, function()
				return not keySaving
			end, function()
				return resetBinding(name)
			end)
		else
			scope:track(button.Activated:Connect(function()
				beginBinding(name)
			end))
			scope:track(remove.Activated:Connect(function()
				removeBinding(name)
			end))
			scope:track(resetKey.Activated:Connect(function()
				resetBinding(name)
			end))
		end
	end
	for _, name in Names.actions do
		ensureKeyRow(name)
	end
	local resetAll = Gui.button(
		pages.Keys,
		"Reset all shortcuts",
		{ Name = "ResetAllShortcuts", Size = UDim2.new(1, -6, 0, 30), ZIndex = 93 }
	)
	add("Keys", resetAll, 30)
	local function resetShortcuts(anchor: TextButton?)
		if not input or not resetAll.Active then
			return false
		end
		local target = anchor or resetAll
		return require(script.Parent.ConfirmDialog).get(input).show(
			target,
			"Reset all shortcuts?",
			"Restore the original local shortcuts.",
			"Reset",
			function(yes)
				if not yes then
					return true
				end
				if keySaving or scope.destroyed then
					return false
				end
				keyEpoch += 1
				editAction = nil
				clearKeyConflicts()
				if shortcutPort and shortcutPort.transaction then
					local before, after = {}, {}
					for _, id in Names.list(prefs.shortcuts) do
						local old, default = prefs.shortcuts[id] or "", Preferences.defaults[id] or ""
						if old ~= default then
							before[id], after[id] = old, default
						end
					end
					if not next(after) then
						render()
						return true
					end
					local epoch = keyEpoch
					keySaving = true
					render()
					local ok, result, _reason = pcall(shortcutPort.transaction, before, after, function()
						return not scope.destroyed
							and keyEpoch == epoch
							and frame.Visible
							and (page == "Keys" or searching())
					end)
					keySaving = false
					if not scope.destroyed then
						render()
					end
					return ok and result == true
				end
				for _, id in Names.list(prefs.shortcuts) do
					if
						(prefs.shortcuts[id] or "") ~= (Preferences.defaults[id] or "")
						and not writeBinding(id, Preferences.defaults[id] or "")
					then
						return false
					end
				end
				return true
			end,
			target
		)
	end
	Registry.control(resetAll, scope, "Keys.ResetAll", resetAll.Text, "Keys", "ResetBinding", function()
		return resetShortcuts()
	end)
	scope:track(resetAll.Activated:Connect(function()
		resetShortcuts()
	end))
	local tricks = card("Keys", "TypingTricks", 154)
	Cards.label(tricks, "Typing tricks", 5)
	local trickPictures: { Frame } = {}
	local function showTricks(on: boolean)
		if not on then
			for _, item in trickPictures do
				item:Destroy()
			end
			table.clear(trickPictures)
			return
		end
		if #trickPictures > 0 then
			return
		end
		for i, expr in { "+2", "--2", "*2", "/2", "-x", "15" } do
			local value = require(script.Parent.Parent.editor.Arithmetic).evaluate(expr, 10)
			local row = Gui.frame(tricks, {
				Name = "Example" .. i,
				Position = UDim2.new((i - 1) % 2 * 0.5, 6, 0, 29 + math.floor((i - 1) / 2) * 29),
				Size = UDim2.new(0.5, -12, 0, 25),
				BackgroundColor3 = Gui.tint("insetField", Gui.colors.canvas),
				ZIndex = 93,
			})
			table.insert(trickPictures, row)
			Gui.corner(row, 4)
			Gui.label(row, {
				Text = "10 · type " .. expr,
				TextSize = 10,
				Position = UDim2.fromOffset(3, 0),
				Size = UDim2.new(1, -46, 1, 0),
				ZIndex = 94,
			})
			local equals = Icons.mount(row, "EqualsSign", Gui.colors.muted, 14)
			equals.Position = UDim2.new(1, -32, 0.5, 0)
			Gui.label(row, {
				Name = "Result",
				Text = tostring(value),
				TextSize = 10,
				Position = UDim2.new(1, -22, 0, 0),
				Size = UDim2.fromOffset(22, 25),
				ZIndex = 94,
			})
		end
	end
	Cards.label(tricks, "Live input · Esc cancels", 121)
	local opens = card("Emitter", "EmitterLayout", 119)
	Cards.label(opens, "Layout", 6)
	local opensHelp = Cards.label(opens, "Same settings, different look", 22)
	opensHelp.TextColor3, opensHelp.TextSize = Gui.colors.dim, 10
	Gui.textMinimum(opensHelp, 3)
	local layouts = Cards.choices(
		opens,
		scope,
		"EmitterLayout",
		{
			{ "Cards", "Cards" },
			{ "Stack", "Stack" },
		},
		46,
		function(value)
			invoke("EmitterLayout", value)
		end
	)
	for _, button in layouts.buttons do
		button.Text = ""
		button.Size = UDim2.new(0.5, -12, 0, 63)
	end
	local layoutPictures = require(script.Parent.SettingsLayoutPictures).new(layouts.buttons)
	toggle(
		"Texture",
		"TextureCopyLabel",
		"Label the temporary copy in the scene",
		"Show a label while trying on a texture",
		"Texture"
	)
	toggle(
		"Texture",
		"FlipbookSync",
		"Apply grid to the emitter",
		"Grid and speed in the Texture tab also change the emitter",
		"LayoutCards"
	)
	toggle("Emitter", "ShowTimeline", "Show timeline", "A picture of when particles appear", "TimelineView")
	toggle(
		"Emitter",
		"EffectTimer",
		"Show effect timer",
		"Seconds since Emit, while the preview plays",
		"Timer"
	)
	toggle(
		"Panel",
		"MutedInExplorer",
		"Show Solo in Explorer",
		"Renames muted emitters while Solo is on, so you can see them in Explorer. Off by default.",
		"EyeOff"
	)
	keyHint(buttons.MutedInExplorer, toggles.MutedInExplorer.hint.Text)
	local support = card("Panel", "CommunityHelp", 214)
	Cards.label(support, "Community & help", 4)
	local directions =
		Cards.label(support, "Discord, docs and updates are linked on our Roblox profile.", 25, 30)
	directions.TextWrapped = true
	local function addressField(name: string, caption: string, url: string, top: number)
		Cards.label(support, caption, top, 15)
		local field = Gui.textbox(support, {
			Name = name,
			Text = url,
			TextEditable = false,
			TextWrapped = true,
			TextSize = 11,
			Position = UDim2.fromOffset(10, top + 16),
			Size = UDim2.new(1, -20, 0, 34),
			ZIndex = 93,
		})
		field.TextColor3 = Gui.colors.accent
		local notice = Gui.frame(support, {
			Name = name .. "Notice",
			Position = UDim2.fromOffset(10, top + 51),
			Size = UDim2.new(1, -20, 0, 22),
			BackgroundTransparency = 1,
			Visible = false,
			ZIndex = 94,
		})
		local icon = Icons.mount(notice, "Check", Gui.colors.accent, 14)
		icon.Position = UDim2.new(0, 7, 0.5, 0)
		Gui.label(notice, {
			Text = "Selected — press Ctrl+C, then paste it in your browser.",
			TextSize = 10,
			TextWrapped = true,
			Position = UDim2.fromOffset(18, 0),
			Size = UDim2.new(1, -18, 1, 0),
			ZIndex = 95,
		})
		local timer: thread? = nil
		scope:addCleanup(function()
			if timer then
				task.cancel(timer)
			end
		end)
		scope:track(field.Focused:Connect(function()
			if timer then
				task.cancel(timer)
			end
			notice.Visible = true
			timer = task.delay(4, function()
				timer = nil
				notice.Visible = false
			end)
			task.defer(function()
				if not scope.destroyed and field:IsFocused() then
					field.CursorPosition = #field.Text + 1
					field.SelectionStart = 1
				end
			end)
		end))
	end
	addressField("ProfileAddress", "Roblox profile", "https://www.roblox.com/users/10672143927/profile", 55)
	addressField(
		"CreatorStoreAddress",
		"Creator Store",
		"https://create.roblox.com/store/asset/104544525345678",
		134
	)
	local resetPreferences = Gui.button(
		pages.Panel,
		"Reset all settings",
		{ Name = "ResetAllSettings", Size = UDim2.new(1, -6, 0, 30), ZIndex = 93 }
	)
	add("Panel", resetPreferences, 30)
	local function requestReset(anchor: TextButton?)
		if not input then
			return false
		end
		local target = anchor or resetPreferences
		return require(script.Parent.ConfirmDialog)
			.get(input)
			.show(target, "Reset all settings?", "Reset all settings", "Reset", function(yes)
				return not yes or invoke("ResetAllSettings")
			end, target)
	end
	Registry.control(
		resetPreferences,
		scope,
		"Settings.ResetAll",
		resetPreferences.Text,
		"Panel",
		"ResetBinding",
		function()
			return requestReset()
		end
	)
	scope:track(resetPreferences.Activated:Connect(function()
		requestReset()
	end))
	local runtimeCard = card("Panel", "GameScript", 98)
	runtimeCard.BackgroundTransparency = 1
	local scriptSummary = Cards.new(runtimeCard, "Summary", 64)
	scriptSummary.Size = UDim2.new(1, 0, 0, 64)
	Gui.stroke(scriptSummary, Gui.tint("border", Gui.colors.border))
	local scriptTitle = Cards.label(scriptSummary, "Game script", 2, 18)
	scriptTitle.TextSize, scriptTitle.Font = 11, Enum.Font.GothamMedium
	local runtimeLabel = Cards.label(scriptSummary, "", 18, 16)
	runtimeLabel.Name = "Status"
	Cards.masterTextSize(runtimeLabel, 6.5)
	runtimeLabel.Font = Enum.Font.GothamMedium
	runtimeLabel.TextWrapped = true
	local description = Cards.label(scriptSummary, "", 34, 24)
	description.Name = "Description"
	description.Size = UDim2.new(1, -130, 0, 24)
	Cards.masterTextSize(description, 6.5)
	description.TextColor3 = Gui.colors.dim
	description.TextWrapped = true
	keyHint(
		scriptSummary,
		"Game script\n\nA normal Roblox emitter can only do one thing: **Rate** - a stream that never stops.\n\nStart delays, **Burst**, **Once / Repeat** and **Either** are extra settings that Prometheus FX saves on the emitter. In Studio the plugin plays them for you. **In a running game the plugin is not there**, so a small script has to play them.\n\n**Without the script:** only plain Stream works. Bursts never fire, delays and repeats are ignored.\n\n**With the script:** the game looks like the Studio preview.\n\nAdd it once per place. It adds a ModuleScript to ReplicatedStorage and a LocalScript to StarterPlayerScripts."
	)
	local expanded = false
	local TextService = game:GetService("TextService")
	local function textWidth(text: string): number
		return math.ceil(TextService:GetTextSize(text, 12, Enum.Font.GothamMedium, Vector2.new(4096, 26)).X)
	end
	local function bordered(
		name: string,
		text: string,
		kind: string,
		iconSize: number,
		textX: number,
		centerX: number
	)
		local button = Gui.button(runtimeCard, "", {
			Name = name,
			Size = UDim2.fromOffset(textX + textWidth(text) + 10 + (if name == "Details" then 4 else 0), 26),
			BackgroundTransparency = 1,
			ZIndex = 93,
		})
		Gui.stroke(button, Gui.tint("border", Gui.colors.border))
		local icon = Icons.mount(button, kind, Gui.colors.muted, iconSize)
		icon.Position = UDim2.fromOffset(centerX, 13)
		local caption = Gui.label(button, {
			Name = "Caption",
			Text = text,
			TextTruncate = if name == "Details" then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
			TextXAlignment = if name == "Details"
				then Enum.TextXAlignment.Center
				else Enum.TextXAlignment.Left,
			Position = UDim2.fromOffset(textX, 0),
			Size = UDim2.new(1, -textX - 10, 1, 0),
			TextSize = 12,
			Font = Enum.Font.GothamMedium,
			ZIndex = 94,
		})
		return button, icon, caption
	end
	local detailToggle, detailRight = bordered("Details", "Details", "ChevronRight", 12, 26, 16)
	local detailDown = Icons.mount(detailToggle, "ChevronDown", Gui.colors.muted, 12)
	detailDown.Position = UDim2.fromOffset(16, 13)
	detailDown.Visible = false
	local function toggleDetails()
		expanded = not expanded
		render()
	end
	Registry.control(
		detailToggle,
		scope,
		"Settings.Runtime.Details",
		"Game script · Details",
		"Panel",
		nil,
		toggleDetails
	)
	scope:track(detailToggle.Activated:Connect(toggleDetails))
	local runtimeAction = Gui.button(scriptSummary, "Add script", {
		Name = "RuntimeAction",
		Position = UDim2.new(1, -110, 0, 34),
		Size = UDim2.fromOffset(100, 22),
		TextSize = 10,
		Font = Enum.Font.GothamMedium,
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		TextColor3 = Gui.colors.onAccent,
		ZIndex = 93,
	})
	runtimeAction.TextSize = 10
	local removeScript = bordered("RemoveScript", "Remove script", "Trash", 14, 28, 17)
	removeScript.AnchorPoint = Vector2.new(1, 0)
	removeScript.Visible = false
	local function removeRuntime(): boolean
		if not runtimePort or not runtimePort.remove or not removeScript.Active or not settle() then
			return false
		end
		runtimePort.remove()
		render()
		return true
	end
	Registry.control(
		removeScript,
		scope,
		"Settings.Runtime.Remove",
		"Remove script",
		"Panel",
		"Trash",
		removeRuntime
	)
	scope:track(removeScript.Activated:Connect(removeRuntime))
	local runtimeDetails = Gui.textbox(runtimeCard, {
		Name = "RuntimeDetails",
		Visible = false,
		Position = UDim2.fromOffset(10, 126),
		Size = UDim2.new(1, -20, 0, 64),
		TextEditable = false,
		MultiLine = true,
		TextWrapped = true,
		TextSize = 11,
		ZIndex = 93,
	})
	local function activateRuntime(): boolean
		if not runtimePort or not runtimeAction.Active or not settle() then
			return false
		end
		runtimePort.activate()
		render()
		return true
	end
	Registry.control(
		runtimeAction,
		scope,
		"Settings.Runtime.Activate",
		"Game script",
		"Panel",
		nil,
		activateRuntime
	)
	scope:track(runtimeAction.Activated:Connect(activateRuntime))
	local autoDivider = Gui.frame(runtimeCard, {
		Name = "AutoDivider",
		Position = UDim2.fromOffset(10, 110),
		Size = UDim2.new(1, -20, 0, 1),
		BackgroundColor3 = Gui.tint("divider", Gui.colors.border),
		ZIndex = 93,
	})
	local autoSwitch = Gui.button(runtimeCard, "", {
		Name = "AutoGameScript",
		Position = UDim2.fromOffset(10, 120),
		Size = UDim2.new(1, -20, 0, 24),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		ZIndex = 93,
	})
	local autoIcon = Icons.mount(autoSwitch, "GameScriptAuto", Gui.colors.muted, 16)
	autoIcon.Position = UDim2.fromOffset(10, 12)
	Gui.label(autoSwitch, {
		Name = "Caption",
		Text = "Add and remove automatically",
		Position = UDim2.fromOffset(26, 0),
		Size = UDim2.new(1, -70, 1, 0),
		TextSize = 12,
		ZIndex = 94,
	})
	local autoControl = Cards.switch(autoSwitch)
	autoControl.frame.Position = UDim2.fromScale(1, 0.5)
	local autoHint = Cards.label(
		runtimeCard,
		"Adds the script when an effect needs it. Removes it when nothing uses it.",
		146
	)
	autoHint.Name = "AutoHint"
	autoHint.TextSize = 10
	autoHint.TextColor3 = Gui.colors.dim
	autoHint.TextWrapped = true
	local autoReason = Cards.label(runtimeCard, "", 176)
	autoReason.Name = "AutoReason"
	autoReason.TextSize = 10
	autoReason.TextColor3 = Tokens.colors.statusText
	autoReason.TextWrapped = true
	scope:track(autoSwitch.Activated:Connect(function()
		if runtimePort and runtimePort.toggleAuto then
			runtimePort.toggleAuto()
			render()
		end
	end))
	local function runtimeCardLayout()
		if not (frame.Visible and page == "Panel" and runtimePort) then
			return
		end
		local label, button, detailsText, enabled, removable, presentation = runtimePort.read()
		local state = if presentation then presentation.state else "Missing"
		runtimeLabel.Text = if state == "Missing"
			then "Not in this place - bursts, delays, repeats and Either won't play in the game."
			elseif presentation then presentation.text
			else label
		description.Text = if state == "Missing"
			then "Hover for the full explanation."
			elseif presentation then presentation.hint
			else ""
		Gui.paint(
			runtimeLabel,
			"TextColor3",
			if state == "Current" then Gui.colors.text else Tokens.colors.statusText
		)
		runtimeAction.Active = enabled
		runtimeAction.Visible = state ~= "Current"
			and (not presentation or presentation.action ~= "")
			and enabled
		runtimeAction.Text = if button == "Confirm Replace" or button == "Replace"
			then button
			elseif presentation then presentation.action
			else button
		removeScript.Visible = removable == true
			and (state == "Current" or state == "Outdated" or state == "Modified" or state == "Incomplete")
		removeScript.Active = removeScript.Visible
		local width = math.max(1, PanelScale.logicalSize(frame).X - 22)
		local function sizeText(object: TextLabel, y: number, minimum: number)
			local h = math.max(
				minimum,
				math.ceil(
					TextService:GetTextSize(
						object.Text,
						object.TextSize,
						object.Font,
						Vector2.new(math.max(1, width - 46), 4096)
					).Y
				)
			)
			object.Position, object.Size = UDim2.fromOffset(36, y), UDim2.new(1, -46, 0, h)
			return y + h
		end
		local statusHeight = Cards.fitText(runtimeLabel, 0)
		local actionY = math.max(34, runtimeLabel.Position.Y.Offset + statusHeight + 4)
		local actionHeight = Cards.fitText(runtimeAction, 22)
		description.Position =
			UDim2.new(description.Position.X.Scale, description.Position.X.Offset, 0, actionY)
		runtimeAction.Position =
			UDim2.new(runtimeAction.Position.X.Scale, runtimeAction.Position.X.Offset, 0, actionY)
		local descriptionHeight = Cards.fitText(description, 24)
		local summaryHeight = math.max(64, actionY + math.max(actionHeight, descriptionHeight) + 8)
		scriptSummary.Size = UDim2.new(1, 0, 0, summaryHeight)
		local rowY = summaryHeight + 8
		detailToggle.Position = UDim2.fromOffset(10, rowY)
		removeScript.Position = UDim2.new(1, -10, 0, rowY)
		detailRight.Visible, detailDown.Visible = not expanded, expanded
		runtimeDetails.Visible = expanded
		runtimeDetails.Text = if detailsText ~= ""
			then detailsText
			else "Installs once in this place for AutoPlay and scheduled effects."
		local cardBottom = rowY + 26
		if expanded then
			runtimeDetails.Position = UDim2.fromOffset(10, cardBottom + 8)
			cardBottom += 72
		end
		autoDivider.Position = UDim2.fromOffset(10, cardBottom + 10)
		autoDivider.Visible, autoSwitch.Visible, autoHint.Visible = expanded, expanded, expanded
		local autoY = cardBottom + 20
		autoSwitch.Position = UDim2.fromOffset(10, autoY)
		local on, why = false, ""
		if runtimePort.auto then
			on, why = runtimePort.auto()
		end
		autoSwitch:SetAttribute("Selected", on)
		autoControl.render(on)
		if expanded then
			cardBottom = sizeText(autoHint, autoY + 26, 14)
		end
		autoReason.Text, autoReason.Visible = why, expanded and why ~= ""
		if autoReason.Visible then
			cardBottom = sizeText(autoReason, cardBottom + 4, 14)
		end
		runtimeCard.Size = UDim2.new(1, -6, 0, cardBottom + (if expanded then 10 else 0))
	end
	local diagnostics = card("Diagnostics", "BuildDiagnostics", 450)
	local fitDiagnostics = card("Diagnostics", "FitDiagnostics", 64)
	local accuracyStats = Cards.label(fitDiagnostics, "", 6, 52)
	accuracyStats.TextSize, accuracyStats.TextColor3, accuracyStats.TextWrapped = 10, Gui.colors.muted, true
	Gui.textMinimum(accuracyStats, 3)
	local details = Cards.label(diagnostics, "", 8, 430)
	details.TextWrapped, details.TextYAlignment, details.TextSize = true, Enum.TextYAlignment.Top, 10
	details.AutomaticSize, diagnostics.AutomaticSize = Enum.AutomaticSize.None, Enum.AutomaticSize.None
	details.Size, diagnostics.Size = UDim2.new(1, -20, 0, 0), UDim2.new(1, -6, 0, 0)
	pages.Diagnostics.AutomaticCanvasSize = Enum.AutomaticSize.Y
	buttons.Details = footer
	local function toggleDiagnostics(): boolean
		return setPage(if page == "Diagnostics" then diagnosticsReturn else "Diagnostics")
	end
	scope:track(footer.Activated:Connect(toggleDiagnostics))
	local back = Gui.button(frame, "Back", {
		Name = "Back",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -8),
		Size = UDim2.fromOffset(48, 22),
		TextSize = 10,
		ZIndex = 92,
		Visible = false,
	})
	Registry.control(back, scope, "Settings.Diagnostics.Back", back.Text, "Settings", nil, toggleDiagnostics)
	scope:track(back.Activated:Connect(toggleDiagnostics))
	settle = function(): boolean
		if not panelSize.settle() then
			return false
		end
		if toleranceDraft and (tolerance:IsFocused() or toleranceDraft.retain()) then
			if not toleranceDraft.commit() then
				return false
			end
			tolerance:ReleaseFocus(false)
		end
		if growValue:IsFocused() or growDraft.editing() or growDraft.retain() then
			if not growDraft.commit() then
				return false
			end
			growValue:ReleaseFocus(false)
		end
		return true
	end
	local editorIcon: string? = nil
	local function layout()
		local descriptor = context()
		local hasEditor = descriptor.label ~= nil
		if (page == "Editor" or page == "Emitter" or page == "Texture") and page ~= descriptor.page then
			page = descriptor.page
		end
		local rulesHeight = 0
		for i, id in { "Crossing", "KeepRange" } do
			local row = buttons[id]
			row.LayoutOrder = i
			row.Visible = true
			row.Size = UDim2.new(1, 0, 0, row.Size.Y.Offset)
		end
		for _, id in { "Crossing", "KeepRange" } do
			if buttons[id].Visible then
				rulesHeight += toggles[id].layout() + (if rulesHeight > 0 then ruleRows.Padding.Offset else 0)
			end
		end
		local geometry =
			Layout.settings(PanelScale.logicalSize(frame).X, PanelScale.logicalSize(frame).Y, hasEditor)
		tabs.Size = UDim2.new(1, -16, 0, geometry.tabHeight)
		local editorButton = tabButtons.Editor
		editorButton.Visible = hasEditor
		editorButton.LayoutOrder = 0
		local caption = editorButton:FindFirstChild("Caption") :: TextLabel
		local function placeTab(button: TextButton, name: string, index: number)
			-- Use the page's own row calculation. Native grid wrapping may briefly
			-- disagree with that calculation as the popup transform changes.
			button.Position = UDim2.fromOffset(
				(index % geometry.columns) * (geometry.tabWidth + 3),
				math.floor(index / geometry.columns) * 43
			)
			button.Size = UDim2.fromOffset(geometry.tabWidth, 40)
			local label = button:FindFirstChild("Caption") :: TextLabel
			local width = game:GetService("TextService")
				:GetTextSize(name, label.TextSize, label.Font, Vector2.new(4096, 40)).X
			label.Text, label.Visible = name, width <= geometry.tabWidth - 8
			button:SetAttribute("Hint", tabHints[name] or name)
			button:SetAttribute("PFXCompactHint", not label.Visible)
			local icon = button:FindFirstChild("TabIcon") :: Frame
			icon.Position = UDim2.new(0.5, 0, 0, if label.Visible then 13 else 20)
		end
		caption.Text = descriptor.label or ""
		if descriptor.icon and editorIcon ~= descriptor.icon then
			local old = editorButton:FindFirstChild("TabIcon")
			if old then
				old:Destroy()
			end
			local icon = Icons.mount(editorButton, descriptor.icon, Gui.colors.muted, 16)
			icon.Name = "TabIcon"
			icon.Position = UDim2.new(0.5, 0, 0, 13)
			editorIcon = descriptor.icon
		end
		placeTab(editorButton, descriptor.label or "", 0)
		for index, name in { "Theme", "Panel", "Keys", "Mouse" } do
			local button = tabButtons[name]
			button.Visible = true
			button.LayoutOrder = index
			placeTab(button, name, index - (if hasEditor then 0 else 1))
		end
		local accentHeight = accent.render(prefs.themeMode)
		local mode = if accuracy then accuracy.mode() else "Custom"
		local hintHeight = Cards.fitText(fitHint, 14)
		local nextFieldY = fitHint.Position.Y.Offset + hintHeight + 6
		tolerance.Position = UDim2.fromOffset(10, nextFieldY)
		reset.Position = UDim2.new(1, -74, 0, nextFieldY)
		numericHelp.Position = UDim2.fromOffset(10, nextFieldY + 30)
		local fitHeight = nextFieldY + (if mode == "Custom" then 56 else 0)
		fit.Size = UDim2.new(1, -6, 0, fitHeight)
		local tintHeight = tint.render(prefs.themeMode == "Light")
		local modeHeight = if prefs.themeMode == "Light" then 146 else 96
		modeCard.Size = UDim2.new(1, -6, 0, modeHeight)
		brightness.render(prefs.themeMode == "Light")
		for name, entries in content do
			local currentPage = pages[name]
			Gui.paint(currentPage, "BackgroundColor3", Gui.tint("background", Gui.colors.background))
			currentPage.BackgroundTransparency = if prefs.themeMode == "Light" then 0 else 1
			pages[name].Position = UDim2.fromOffset(8, geometry.pageY)
			pages[name].Size = UDim2.new(1, -16, 0, geometry.pageHeight)
			local ordered = entries
			if name == "Editor" or name == "Panel" then
				local byId = {}
				for _, item in entries do
					byId[item.object.Name] = item
				end
				ordered = {}
				local present: { [Instance]: boolean } = {}
				local order = if name == "Panel" then Catalog.panel else Catalog.curve
				for _, id in ipairs(order) do
					local item = byId[id]
					if item then
						table.insert(ordered, item)
						present[item.object] = true
					end
				end
				if name == "Panel" then
					for _, item in entries do
						if not table.find(Catalog.panel, item.object.Name) then
							table.insert(ordered, item)
							present[item.object] = true
						end
					end
				end
				for _, item in entries do
					if not present[item.object] then
						item.object.Visible = false
					end
				end
			end
			for order, item in ordered do
				item.object.LayoutOrder = order
				local id = item.object.Name
				if
					(id == "PanelColor" and prefs.themeMode == "Studio")
					or (id == "LifeStripTexture" and not prefs.lifeStrip)
					or (id == "GrowSpeed" and prefs.edgeBehavior ~= "Grow")
					or (descriptor.fitAccuracy == false and (id == "CurveGame" or id == "FitAccuracy"))
				then
					item.object.Visible = false
					continue
				end
				local textureHeight = 116
				if id == "NewEffects" then
					local width = math.max(0, PanelScale.logicalSize(newEffects).X)
					local columns = math.max(1, math.min(#NewEffects.options, math.floor(width / 64)))
					local slot = width / columns
					local rows = math.ceil(#NewEffects.options / columns)
					textureHeight = 34 + rows * 64 + 22
					for index, option in NewEffects.options do
						local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
						local button, textureLabel = textureButtons[option.texture], textureLabels[index]
						button.Visible, textureLabel.Visible = width >= 40, width >= 40
						button.Position = UDim2.fromOffset((column + 0.5) * slot, 34 + row * 64)
						textureLabel.Position = UDim2.fromOffset((column + 0.5) * slot, 78 + row * 64)
						textureLabel.Size = UDim2.fromOffset(math.max(0, slot - 4), 12)
					end
					newHelp.Position = UDim2.fromOffset(10, 34 + rows * 64)
					newEffects.Size = UDim2.new(1, -6, 0, textureHeight)
				end
				local height = if id == "FitAccuracy"
					then fitHeight
					else if id == "LifeStripTexture"
						then 30
						else if id == "ThemeMode"
							then modeHeight
							else if id == "AccentColor"
								then accentHeight
								else if id == "PanelColor"
									then tintHeight
									else if id == "GameScript"
										then runtimeCard.Size.Y.Offset
										else if id == "CurveRules"
											then rulesHeight
											else if id == "NewEffects"
												then textureHeight
												else item.height
				if id == "RailColumn" then
					for index, slot in prefs.railOrder do
						local row = columnRows[slot]
						local shown = not table.find(prefs.railHidden, slot)
						row.Position = UDim2.fromOffset(8, 24 + (index - 1) * 28)
						columnLabels[slot].TextTransparency = if shown then 0 else 0.5
						(row:FindFirstChild("ColumnVisible") :: GuiObject).Visible = shown
					end
				end
				if id == "PanelSize" then
					height = panelSize.render()
				elseif id == "NewButton" then
					height = newButton.root.Size.Y.Offset
				elseif id == "GameCopy" then
					height = math.max(54, copyHint.Position.Y.Offset + Cards.fitText(copyHint, 30) + 6)
				elseif id == "GrowSpeed" then
					local titleHeight = Cards.fitText(growTitle, 16)
					growHelp.Position = UDim2.fromOffset(10, growTitle.Position.Y.Offset + titleHeight + 2)
					height = math.max(34, growHelp.Position.Y.Offset + Cards.fitText(growHelp, 12) + 6)
				elseif toggles[id] then
					height = toggles[id].layout()
				end
				if id == "BuildDiagnostics" then
					local width = math.max(1, PanelScale.logicalSize(details).X)
					local measured = TextService:GetTextSize(
						details.Text,
						details.TextSize,
						details.Font,
						Vector2.new(width, 100000)
					)
					local textHeight = math.max(12, math.ceil(measured.Y) + 2)
					details.Size = UDim2.new(1, -20, 0, textHeight)
					diagnostics.Size = UDim2.new(1, -6, 0, textHeight + 8)
					height = math.max(height, textHeight + 8)
				end
				if name == "Mouse" or name == "Keys" then
					if name == "Keys" then
						local conflict = keyConflicts[id:gsub("^KeyRow", "")]
						if conflict then
							conflict.layout()
						end
					end
					height =
						math.max(height, (item.object:GetAttribute("PFXBindingHeaderHeight") :: number?) or 0)
					height += (item.object:GetAttribute("MouseExtraHeight") :: number?) or 0
					item.object.Size = UDim2.new(1, -6, 0, height)
				end
				if name == "Editor" or name == "Panel" then
					item.object.Size =
						UDim2.new(item.object.Size.X.Scale, item.object.Size.X.Offset, 0, height)
				end
				item.object.Visible = true
			end
			pages[name].Visible = page == name and not searching()
		end
		if searchView then
			searchView.place(geometry.pageY, geometry.pageHeight, prefs.themeMode == "Light")
		end
		back.Visible = page == "Diagnostics" and not searching()
		footer:SetAttribute("Selected", back.Visible)
		footer.BackgroundTransparency = if back.Visible then 0 else 1
		Gui.paint(footer, "BackgroundColor3", Gui.tint("selection", Tokens.colors.selFill))
		local label = if frame:GetAttribute("Module") == "Curves"
			then frame:GetAttribute("Property")
			else frame:GetAttribute("Module")
		windowTitle.Text = if page == "Diagnostics"
			then "Diagnostics"
			else "Settings - " .. tostring(label or "Curves")
	end
	local function toggleState(): { [string]: boolean }
		return {
			LogWheelEvents = input ~= nil
				and input.wheelDiagnostics ~= nil
				and input.wheelDiagnostics.enabled(),
			ShowTooltips = prefs.showTooltips,
			SnapGlow = prefs.snapHeldGlow,
			RefitOnRelease = prefs.refitOnRelease,
			DragValues = prefs.dragValues,
			Crossing = prefs.crossing,
			KeepRange = prefs.keepInRange,
			ModeFeedback = prefs.modeFeedback,
			Bump = prefs.bumpAtLimits,
			ShapeBar = prefs.keyShapeBar,
			LifeStrip = prefs.lifeStrip,
			LifeStripTexture = prefs.lifeStripTexture,
			TextureCopyLabel = prefs.textureCopyLabel,
			FlipbookSync = prefs.flipbookSync,
			ShowTimeline = prefs.emitterTimeline,
			EffectTimer = prefs.effectTimer,
			MutedInExplorer = prefs.showMutedInExplorer,
		}
	end
	render = function()
		frame:SetAttribute(PopupScale.attribute, prefs.settingsScale)
		sizing.check()
		runtimeCardLayout()
		newButton.render(prefs.newLeftMenu, prefs.newRightMenu)
		keyConflictCounter.Text = tostring(Names.conflictCount(prefs.shortcuts)) .. " conflicts"
		cancelLayout()
		if page == "Mouse" then
			mouseView.render()
		end
		local mode = if accuracy then accuracy.mode() else "Custom"
		local counts = if accuracy and accuracy.counts then accuracy.counts() else nil
		fitHint.Text = if counts
				and counts.Loose
				and counts.Normal
				and counts.Precise
			then string.format(
				"Loose: %d pts · Normal: %d pts · Precise: %d pts",
				counts.Loose,
				counts.Normal,
				counts.Precise
			)
			else "Fewer points: lighter. More points: closer to your curve."
		layout()
		layoutPictures.show(frame.Visible and page == "Emitter", prefs.emitterLayout)

		modes.render(mode)
		edgeChoices.render(prefs.edgeBehavior)
		renderGrow()
		heights.render(tostring(Preferences.inspectorSize(prefs.inspectorHeight)))
		keyShapes.render(prefs.newKeyShape)
		keyTangents.render(if prefs.newKeyTangents then "Tangents" else "")
		keyCheck.Visible = prefs.newKeyTangents
		Icons.color(keyCheck, Gui.colors.accent)
		keyCaptions[3].Size = UDim2.new(1, if prefs.newKeyTangents then -43 else -27, 1, 0)
		for i, button in keyChoices do
			keyCaptions[i].TextColor3 = button.TextColor3
			Icons.color(keyGlyphs[i], button.TextColor3)
		end
		for address, button in textureButtons do
			local selected = address == prefs.newEffectTexture
			Gui.paint(
				button,
				"BackgroundColor3",
				if selected
					then Gui.tint("selection", Tokens.colors.selFill)
					else Gui.tint("insetField", Tokens.colors.insetField)
			)
			textureStrokes[address].Enabled = selected
		end
		appearance.render(prefs.themeMode)
		policyChoices.render(
			if prefs.otherSelection == "Hide"
				then "Hide"
				elseif prefs.emptySelection == "Hide" then "HideEmpty"
				else "Keep"
		)

		for name, button in tabButtons do
			Gui.paint(
				button,
				"BackgroundColor3",
				if page == (if name == "Editor" then context().page else name) and not searching()
					then Gui.tint("selection", DesignColors.selFill)
					else Gui.tint("background", Gui.colors.background)
			)
		end
		envelopeChoices.render(prefs.envelopeFill)
		gridChoices.render(prefs.gridStyle)
		local toggleValues: { [string]: boolean } = toggleState()
		for name, value in toggleValues do
			toggles[name].render(value)
		end
		tolerance.Visible = mode == "Custom"
		reset.Visible = mode == "Custom"
		toleranceLabel.Text = "Fit accuracy"
		if numericHelp.Text == "" then
			numericHelp.Text = dragHelp()
		end
		numericHelp.Visible = mode == "Custom"
		if
			not tolerance:IsFocused()
			and (not toleranceDraft or (not toleranceDraft.editing() and not toleranceDraft.retain()))
		then
			tolerance.Text = Gui.number(prefs.tolerance)
		end
		local artifact = if accuracy then accuracy.artifact() else nil
		local count = if artifact and artifact.points
			then #artifact.points
			else if artifact and artifact.colorPoints then #artifact.colorPoints else 0
		accuracyStats.Text = if not artifact
			then "Waiting for a verified fit."
			else if artifact.status == "Rejected" or artifact.status == "Unsupported"
				then "No native fit: " .. (artifact.diagnostics[1] or artifact.status)
				else string.format(
					"Fit: %d of 20 points; error %s / %s",
					count,
					NumberFormat.edit(artifact.error),
					NumberFormat.edit(artifact.tolerance)
				)
		showTricks(frame.Visible and page == "Keys")
		local customShortcut = false
		for name, button in bindings do
			local changed = (prefs.shortcuts[name] or "") ~= (Preferences.defaults[name] or "")
			customShortcut = customShortcut or changed
			resetKeys[name].Visible = changed
			Gui.paint(
				button,
				"BackgroundColor3",
				if name == editAction
					then Gui.tint("selection", DesignColors.selFill)
					else Gui.tint("buttonFill", Gui.colors.button)
			)
			resetKeys[name].Active = changed and not keySaving
			resetKeys[name].Interactable = resetKeys[name].Active
			removeKeys[name].Active = not keySaving and (prefs.shortcuts[name] or "") ~= ""
			removeKeys[name].Interactable = removeKeys[name].Active
			Icons.color(
				removeIcons[name],
				if removeKeys[name].Active then Gui.colors.text else Gui.colors.dim
			)
			button.Active = not keySaving
			bindingValues[name].Text = if name == editAction
				then "Press a key · Esc cancels"
				elseif (prefs.shortcuts[name] or "") == "" then "—"
				else Names.display(prefs.shortcuts[name] or "")
			local model = Help.card("Keys", name, prefs.mouse, prefs.shortcuts)
			if model then
				Help.apply(button, model)
				Help.apply(keyRows[name], model)
			end
		end
		resetAll.Active = customShortcut and not keySaving
		resetAll.Interactable = resetAll.Active
		resetAll.TextTransparency = if resetAll.Active then 0 else 0.45
		examples.refresh()
		if searchView then
			searchView.render()
		end
	end
	setPage = function(name: string): boolean
		examples.close()
		local descriptor = context()
		if name == "Curve" or name == "Color" then
			if descriptor.label ~= name then
				return false
			end
			name = "Editor"
		elseif name == "Editor" then
			name = descriptor.page
		end
		if
			((name == "Emitter" or name == "Texture") and descriptor.page ~= name)
			or not pages[name]
			or not settle()
		then
			return false
		end
		if searchView then
			-- Choosing any tab leaves search; Esc is the path that restores the old tab.
			searchView.deactivate()
		end
		if name == "Diagnostics" and page ~= "Diagnostics" then
			diagnosticsReturn = page
		end
		if name == "Mouse" then
			mouseView.ensure()
		end
		mouseView.close()
		clearKeyConflicts()
		page, editAction = name, nil
		keyEpoch += 1
		if name == "Keys" and shortcutPort then
			local epoch = keyEpoch
			local read, problem = shortcutPort.read()
			if scope.destroyed or keyEpoch ~= epoch then
				return false
			end
			if not read then
				help.Text = problem or "Shortcut settings are unavailable."
			end
		end
		render()
		return true
	end
	chooseAccuracy = function(mode: string): boolean
		if not settle() or not accuracy or not accuracy.choose(mode) then
			return false
		end
		render()
		return true
	end
	Cards.favoriteNumber({ tolerance }, "FitTolerance", "Fit accuracy", function()
		return prefs.tolerance
	end, function(value)
		if not settle() then
			return false
		end
		local applied = Accuracy.clamp(value, defaultValue())
		if toleranceChanged(applied) == false then
			return false
		end
		render()
		return true
	end, Gui.number)
	local function resetTolerance()
		if not settle() then
			return
		end
		if toleranceChanged(defaultValue(), false) == false then
			return
		end
		numericHelp.Text = ""
		render()
	end
	scope:track(reset.Activated:Connect(resetTolerance))
	local lastClose = "No Settings close recorded."
	local function close()
		if input then
			local dialog = require(script.Parent.ConfirmDialog).get(input)
			dialog.dismiss(frame)
			dialog.dismiss(resetAll)
			dialog.dismiss(resetPreferences)
		end
		if frame.Visible then
			lastClose = debug.traceback("Settings close", 2)
			if input and input.wheelDiagnostics and input.wheelDiagnostics.enabled() then
				print("[PFX Settings] " .. lastClose)
			end
		end
		clearKeyConflicts()
		mouseView.close()
		showTricks(false)
		layoutPictures.clear()
		examples.close()
		if searchView then
			searchView.deactivate()
		end
		keyEpoch += 1
		if input and input.wheel then
			input.wheel.finish(false)
		end
		sizing.watch(false)
		if input then
			input:finish(true)
		end
		if toleranceDraft then
			toleranceDraft.cancel()
		end
		panelSize.draft.cancel()
		growDraft.cancel()
		growValue:ReleaseFocus(false)
		growBefore, growShown = nil, nil
		panelSize.percent:ReleaseFocus(false)
		tolerance:ReleaseFocus(false)
		editAction, frame.Visible, shield.Visible = nil, false, false
	end
	local function open()
		keyEpoch += 1
		if searchView then
			searchView.deactivate()
		end
		sizing.reconcile()
		page = context().page
		pages[page].CanvasPosition = Vector2.zero
		numericHelp.Text = ""
		render()
		frame.Visible, shield.Visible = true, true
		sizing.watch(true)
	end
	local function ownsCapture(): boolean
		local surface = if input then input.activeSurface else nil
		return input ~= nil
			and input.active
			and (sizing.active() or (surface ~= nil and surface:IsDescendantOf(frame)))
	end
	local function contains(): boolean
		return ownsCapture() or sizing.contains()
	end
	local function dismiss(event: InputObject)
		if examples.outside(event, shield) or mouseView.route(event) then
			return
		end
		if not frame.Visible or not Input.isPress(event.UserInputType) then
			return
		end
		if contains() then
			return
		end
		if input then
			if not input:claimPress(event) then
				return
			end
			input:blockPress(event)
		end
		if settle() then
			close()
		end
	end
	scope:track(shield.InputBegan:Connect(dismiss))
	local closeButton = Gui.button(frame, "Close", {
		Name = "CloseSettings",
		Position = UDim2.new(1, -60, 0, 7),
		Size = UDim2.fromOffset(48, 26),
		TextSize = 10,
		ZIndex = 92,
	})
	for _, id in
		{
			"EdgeBehavior",
			"ShapeBar",
			"LifeStrip",
			"LifeStripTexture",
			"DragValues",
			"Bump",
			"ModeFeedback",
			"Crossing",
			"KeepRange",
			"RefitOnRelease",
			"SnapGlow",
			"NewKeyShape",
			"BottomNumbers",
		}
	do
		local row = buttons[id] or pages.Editor:FindFirstChild(id, true)
		if row and row:IsA("GuiObject") then
			examples.register(id, row, row:IsA("TextButton"))
		end
	end
	for _, id in { "TextureCopyLabel", "FlipbookSync" } do
		examples.register(id, buttons[id], true)
	end
	ChoiceRowLayout.attach(
		edge,
		{ edgeChoices.buttons.Grow, edgeChoices.buttons.Free, edgeChoices.buttons.Stop },
		22,
		edgeHeight
	)
	ChoiceRowLayout.attach(keyCard, keyChoices, 20, 56)
	ChoiceRowLayout.attach(
		bottom,
		{ heights.buttons["72"], heights.buttons["108"], heights.buttons["144"] },
		20,
		56
	)
	local scaleControls = SettingsScaleControls.new(
		frame,
		scope,
		input,
		prefs,
		frame,
		save,
		keyHint,
		function()
			sizing.reconcile()
			render()
		end,
		sizing.handles.Move
	)
	reveal = function(name: string, target: string?, before: (() -> ())?): boolean
		if not setPage(name) then
			return false
		end
		if before then
			before()
		end
		local scroller = pages[page]
		local object = if target and scroller then scroller:FindFirstChild(target, true) else nil
		if not object or not object:IsA("GuiObject") then
			return true
		end
		local row = object :: GuiObject
		game:GetService("RunService").Heartbeat:Once(function()
			if scope.destroyed or not frame.Visible or pages[page] ~= scroller or searching() then
				return
			end
			local relativeY = PanelScale.logicalPosition(row, scroller).Y
			local scroll = PanelScale.canvasPosition(scroller)
			PanelScale.setCanvasPosition(
				scroller,
				Vector2.new(scroll.X, math.max(0, scroll.Y + relativeY - 4))
			)
		end)
		return true
	end
	searchView = SettingsSearch.new({
		frame = frame,
		tabs = tabs,
		tabButtons = tabButtons,
		windowTitle = windowTitle,
		controls = scaleControls,
		scope = scope,
		input = input,
		prefs = prefs,
		examples = examples,
		mouseView = mouseView,
		invoke = invoke,
		chooseAccuracy = function(mode: string): boolean
			return chooseAccuracy(mode)
		end,
		accuracyMode = function(): string
			return if accuracy then accuracy.mode() else "Custom"
		end,
		toggleValue = function(name: string): boolean
			return toggleState()[name] == true
		end,
		context = context,
		currentPage = function(): string
			return page
		end,
		prepare = function(): boolean
			if not settle() then
				return false
			end
			examples.close()
			mouseView.close()
			clearKeyConflicts()
			editAction = nil
			keyEpoch += 1
			return true
		end,
		busy = function(): boolean
			return editAction ~= nil
				or examples.current() ~= nil
				or ownsCapture()
				or mouseView.recording() ~= nil
		end,
		render = function()
			render()
		end,
		reveal = reveal,
		beginBinding = beginBinding,
		removeBinding = removeBinding,
		recordingAction = function(): string?
			return editAction
		end,
		keySaving = function(): boolean
			return keySaving
		end,
		resetAllSettings = requestReset,
		resetAllShortcuts = resetShortcuts,
		canResetShortcuts = function(): boolean
			return resetAll.Active
		end,
		resetMouse = function(anchor: TextButton?): boolean
			return mouseView.requestReset(anchor)
		end,
		runtimePort = runtimePort,
	})
	local function acceptClose()
		if settle() then
			close()
		end
	end
	keyHint(closeButton, "Close — Close Settings (Esc).")
	keyHint(footer, "Diagnostics — View build info and troubleshooting tools.")
	keyHint(back, "Back — Return to Settings.")
	keyHint(copyButton, "Make copy — Duplicate the selected effect without editor-only data.")
	keyHint(reload, "Re-read emitter — Reload curve and track data from the selected emitter.")
	keyHint(reset, "Default — Reset fit accuracy back to its default value.")
	keyHint(resetPreferences, "Reset all settings — Put every PFX setting back to factory defaults.")
	keyHint(resetAll, "Reset all shortcuts — Put every keyboard shortcut back to factory defaults.")
	Registry.control(closeButton, scope, "Settings.Close", "Close Settings", "Settings", "Close", acceptClose)
	Registry.tag(shield, "Settings.Close")
	Registry.control(footer, scope, "Settings.Diagnostics", "Diagnostics", "Settings", nil, toggleDiagnostics)
	Registry.control(copyButton, scope, "Settings.Export", copyButton.Text, "Panel", nil, function()
		return invoke("Export")
	end)
	Registry.control(reload, scope, "Settings.Refresh", reload.Text, "Settings", nil, function()
		return invoke("Refresh")
	end)
	for name, tab in tabButtons do
		Registry.control(tab, scope, "Settings.Page." .. name, name, "Settings", nil, function()
			if not frame.Visible then
				open()
			end
			return setPage(if name == "Editor" then context().page else name)
		end, function()
			return true
		end)
	end
	local function choices(
		id: string,
		titleText: string,
		map: any,
		values: { string },
		current: () -> string,
		choose: (string) -> ...any
	)
		local options = {}
		for _, v in values do
			table.insert(options, { value = v, title = v })
		end
		Registry.options(frame, "Settings.Choice." .. id, titleText, "Theme", map, options, choose, current)
	end
	choices("ThemeMode", "Theme", appearance.buttons, { "Dark", "Studio", "Light" }, function()
		return prefs.themeMode
	end, function(v)
		return invoke("ThemeMode", v)
	end)
	choices("LightBrightness", "Light brightness", brightness.buttons, { "Grey", "Soft", "White" }, function()
		return prefs.lightBrightness
	end, function(v)
		return invoke("LightBrightness", { value = v, commit = true })
	end)
	choices(
		"Accent",
		"Accent color",
		accent.buttons,
		(function()
			local ids = {}
			for id in accent.buttons do
				table.insert(ids, id)
			end
			table.sort(ids)
			return ids
		end)(),
		function()
			return prefs.accent
		end,
		accent.choose
	)
	do
		local ids = {}
		for id in tint.buttons do
			table.insert(ids, id)
		end
		table.sort(ids)
		choices("ThemeTint", "Panel tint", tint.buttons, ids, function()
			return prefs.themeTint.preset
		end, tint.choose)
	end
	do
		local options = {}
		for _, option in NewEffects.options do
			table.insert(options, { value = option.texture, title = option.label })
		end
		Registry.options(
			frame,
			"Settings.Choice.NewEffectTexture",
			"Texture for new effects",
			"Theme",
			textureButtons,
			options,
			function(v)
				return invoke("NewEffectTexture", v)
			end,
			function()
				return prefs.newEffectTexture
			end
		)
	end
	scope:track(closeButton.Activated:Connect(acceptClose))
	local function key(keyName: string, leftShift: boolean, control: boolean, alt: boolean): boolean
		if not frame.Visible then
			return false
		end
		if page == "Mouse" and mouseView.key(keyName) then
			return true
		end
		if keyName == "Escape" then
			if examples.dismiss() then
				return true
			end
			if ownsCapture() and input then
				input:finish(true)
				return true
			end
			if editAction then
				clearKeyConflicts()
				keyEpoch += 1
				editAction = nil
				help.Text = "Shortcut change cancelled."
				render()
			elseif searching() then
				searchView.close()
			else
				close()
			end
			return true
		end
		if not editAction then
			return true
		end
		if
			keyName == "LeftShift"
			or keyName == "RightShift"
			or keyName == "LeftControl"
			or keyName == "RightControl"
			or keyName == "LeftAlt"
			or keyName == "RightAlt"
		then
			return true
		end
		if keyName == "Delete" or keyName == "Backspace" then
			help.Text = "Use a key with Ctrl, Alt or Shift. Avoid Studio shortcuts."
			return true
		end
		local chord = Shortcuts.chord(keyName, leftShift, control, alt)
		writeBinding(editAction, chord)
		return true
	end
	local fallbackOwner = { closed = false, message = "", emit = function() end }
	local toleranceControl: any = nil
	local function toleranceContext(): Draft.Context?
		if not frame.Visible then
			return nil
		end
		return if numericContext
			then numericContext()
			else { owner = fallbackOwner, epoch = 0, revision = 0, keyId = "Tolerance" }
	end
	toleranceDraft = Draft.bind(tolerance, scope, toleranceContext, function(text)
		if toleranceControl and toleranceControl.dragging then
			return true
		end
		local n, message = Arithmetic.evaluate(text, prefs.tolerance)
		if n and n == n and math.abs(n) < math.huge then
			local applied, limited = Accuracy.clamp(n, defaultValue())
			local low, high = Accuracy.range(defaultValue())
			numericHelp.Text = if limited then string.format("Limited to %g-%g", low, high) else dragHelp()
			numericHelp.Visible = tolerance.Visible
			if toleranceChanged(applied) == false then
				return false
			end
			tolerance.Text = Gui.number(prefs.tolerance)
			return true
		end
		numericHelp.Text = message or "Enter a finite value, or press Escape."
		numericHelp.Visible = true
		return false
	end, function()
		return prefs.tolerance
	end, function()
		local minimum = Accuracy.range(defaultValue())
		return minimum
	end)
	if input then
		local before = prefs.tolerance
		local captured: Draft.Context? = nil
		local lastOwn = before
		local function owns(): boolean
			local current = toleranceContext()
			return captured ~= nil
				and current ~= nil
				and current.owner == captured.owner
				and current.epoch == captured.epoch
				and current.revision == captured.revision
				and current.keyId == captured.keyId
		end
		toleranceControl = Numeric.attach(tolerance, input, scope, {
			read = function()
				return prefs.tolerance
			end,
			step = function()
				return defaultValue() / 10
			end,
			clamp = function(n)
				local applied, limited = Accuracy.clamp(n, defaultValue())
				local low, high = Accuracy.range(defaultValue())
				numericHelp.Text = if limited
					then string.format("Limited to %g-%g", low, high)
					else dragHelp()
				numericHelp.Visible = tolerance.Visible
				return applied
			end,
			beforeDrag = function()
				toleranceDraft.cancel()
				tolerance:ReleaseFocus(false)
			end,
			begin = function()
				before = prefs.tolerance
				lastOwn = before
				captured = toleranceContext()
				return captured ~= nil
			end,
			change = function(n)
				if not owns() then
					return false
				end
				prefs.tolerance = n
				lastOwn = n
				return true
			end,
			finish = function(cancel)
				if not owns() then
					captured = nil
					return
				end
				if cancel then
					if prefs.tolerance == lastOwn then
						prefs.tolerance = before
					end
				else
					toleranceChanged(prefs.tolerance)
				end
				captured = nil
				render()
			end,
		})
		toleranceDraft.enableLive(toleranceControl.options)
	end
	scope:track(frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if not frame.Visible or scope.destroyed then
			return
		end
		if layoutRequested then
			layoutRequested()
			return
		end
		if layoutPending then
			return
		end
		local revision = layoutRevision
		layoutPending = game:GetService("RunService").Heartbeat:Once(function()
			-- Deferred delivery may already have queued this disconnected callback.
			if revision ~= layoutRevision then
				return
			end
			layoutPending = nil
			if not scope.destroyed and frame.Parent and frame.Visible then
				layout()
			end
		end)
	end))
	scope:addCleanup(function()
		cancelLayout()
		if bindingReveal then
			bindingReveal:Disconnect()
			bindingReveal = nil
		end
		layoutRequested = nil
	end)
	return {
		onLayoutRequested = function(callback: () -> ())
			cancelLayout()
			layoutRequested = callback
		end,
		frame = frame,
		shield = shield,
		sizing = sizing,
		dismiss = dismiss,
		contains = contains,
		closeButton = closeButton,
		runtimeCard = {
			frame = runtimeCard,
			summary = scriptSummary,
			status = runtimeLabel,
			description = description,
			primary = runtimeAction,
			details = detailToggle,
			remove = removeScript,
			automatic = autoSwitch,
			automaticSwitch = autoControl,
			setExpanded = function(value: boolean)
				expanded = value
				render()
			end,
			toggleAuto = function()
				if runtimePort and runtimePort.toggleAuto then
					runtimePort.toggleAuto()
					render()
					return true
				end
				return false
			end,
		},
		selectionChoices = policyChoices.buttons,
		appearance = appearance,
		brightness = brightness,
		panelSize = panelSize,
		pathsCard = pathsCard,
		leftColumn = { rows = columnRows, press = columnPress, reset = columnReset },
		scaleControls = scaleControls,
		search = searchView,
		searchKey = function(keyName: string, control: boolean): boolean
			return searchView ~= nil and searchView.key(keyName, control)
		end,
		examples = examples,
		open = open,
		close = close,
		lastClose = function()
			return lastClose
		end,
		acceptClose = acceptClose,
		key = key,
		render = render,
		details = details,
		tolerance = tolerance,
		typing = function()
			return tolerance:IsFocused() or panelSize.percent:IsFocused() or growValue:IsFocused()
		end,
		toleranceDraft = toleranceDraft,
		toleranceControl = toleranceControl,
		resetTolerance = resetTolerance,
		resetButton = reset,
		chooseAccuracy = chooseAccuracy,
		accuracyButtons = modes.buttons,
		accuracyStats = accuracyStats,
		tint = tint,
		newEffectButtons = textureButtons,
		limitStatus = numericHelp,
		toleranceLabel = toleranceLabel,
		buttons = buttons,
		tabs = tabButtons,
		pages = pages,
		setPage = setPage,
		toggleDiagnostics = toggleDiagnostics,
		chooseSetting = invoke,
		accent = accent,
		envelopeChoices = envelopeChoices.buttons,
		mouseView = mouseView,
		edgeButtons = edgeChoices.buttons,
		grow = {
			card = growCard,
			hit = growHit,
			track = growTrack,
			fill = growFill,
			knob = growKnob,
			value = growValue,
			valuePress = growValuePress,
			press = growPress,
			valueAt = growValueAt,
		},
		heightButtons = heights.buttons,
		layoutButtons = layouts.buttons,
		beginBinding = beginBinding,
		recordingKey = function()
			return editAction ~= nil
		end,
		resolveKeyConflict = resolveKeyConflict,
		keyConflictCounter = keyConflictCounter,
		removeActions = removeActions,
		removeBinding = removeBinding,
		removeKeys = removeKeys,
		bindings = bindings,
		bindingActions = bindingActions,
		resetKeys = resetKeys,
		resetActions = resetActions,
		resetBinding = resetBinding,
		resetAllShortcuts = resetShortcuts,
		keyHelp = help,
		setInspectorHeight = function(n: number, _persist: boolean?)
			invoke("InspectorHeight", n)
		end,
		getPage = function()
			return if page == "Editor" then context().label else page
		end,
	}
end
return Settings
