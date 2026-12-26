--!strict
local RunService = game:GetService("RunService")
local Identity = require(script.Parent.Shared.ProductIdentity)
local ToolbarIcons = require(script.Parent.ToolbarIcons)
local Selection = game:GetService("Selection")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local Types = require(script.Parent.Shared.Types)
local ErrorText = require(script.Parent.Shared.ErrorText)
local ValueRange = require(script.Parent.Shared.ValueRange)
local Commands = require(script.Parent.editor.Commands)
local Preferences = require(script.Parent.editor.Preferences)
local FitAccuracy = require(script.Parent.editor.FitAccuracy)
local Shortcuts = require(script.Parent.editor.ShortcutController)
local Presets = require(script.Parent.editor.Presets)
local Target = require(script.Parent.studio.TargetController)
local SelectionSessionCoordinator = require(script.Parent.studio.SelectionSessionCoordinator)
local OverlaySettlementController = require(script.Parent.studio.OverlaySettlementController)
local PreferenceStore = require(script.Parent.studio.PreferenceStore)
local PreferenceProjection = require(script.Parent.studio.PreferenceProjectionController)
local ActionHistory = require(script.Parent.studio.ActionHistory)
local CommandRegistry = require(script.Parent.editor.CommandRegistry)
local SavedColorStore = require(script.Parent.studio.SavedColorStore)
local ShelfLayoutStore = require(script.Parent.studio.ShelfLayoutStore)
local Draft = require(script.Parent.ui.TextDraft)
local CurveRow = require(script.Parent.ui.CurveRow)
local Scope = require(script.Parent.ui.Scope)
local Input = require(script.Parent.ui.InputAdapter)
local InputRouter = require(script.Parent.ui.InputRouter)
local Confirm = require(script.Parent.ui.ConfirmDialog)
local PopupScale = require(script.Parent.ui.PopupScale)
local PanelScale = require(script.Parent.ui.PanelScale)
local Graph = require(script.Parent.ui.GraphView)
local Styles = require(script.Parent.ui.GraphStyle)
local Icons = require(script.Parent.ui.Icons)
local Gui = require(script.Parent.ui.Gui)
local MouseGestures = require(script.Parent.editor.MouseGestures)
local NarrowPanel = require(script.Parent.ui.NarrowPanel)
local ThemeRegistry = require(script.Parent.ui.ThemeRegistry)
local AccentPalette = require(script.Parent.ui.AccentPalette)
local EditorView = require(script.Parent.ui.EditorView)
local Inspector = require(script.Parent.ui.InspectorController)
local Settings = require(script.Parent.ui.SettingsView)
local SnapPopover = require(script.Parent.ui.SnapPopover)
local Help = require(script.Parent.ui.HelpContent)
local KeyMenu = require(script.Parent.ui.KeyMenu)
local ShapeBar = require(script.Parent.ui.ShapeBar)
local LifeStrip = require(script.Parent.ui.ParticleLifeStrip)
local WheelDiagnostics = require(script.Parent.ui.WheelDiagnostics)
local Launcher = require(script.Parent.ui.LauncherView)
local WheelNumbers = require(script.Parent.ui.WheelNumbers)
local PanelSizeNotice = require(script.Parent.ui.PanelSizeNotice)
local PanelSizeInput = require(script.Parent.ui.PanelSizeInput)
local PanelSizes = require(script.Parent.editor.PanelSizes)
local App = {}
local Definitions = require(script.Parent.Shared.PropertyDefinitions)
local Sources = require(script.Parent.Shared.curves.ValueSource)
local Store = require(script.Parent.studio.DocumentStore)
local EditorService = require(script.Parent.editor.EditorService)
local Session = require(script.Parent.editor.EditorSession)
local PresetService = require(script.Parent.editor.PresetService)
local ColorView = require(script.Parent.ui.ColorView)
local BrightnessView = require(script.Parent.ui.BrightnessView)
local ColorLighting = require(script.Parent.studio.ColorLighting)
local TextureView = require(script.Parent.ui.TextureView)
local TextureId = require(script.Parent.studio.TextureId)
local TextureDragData = require(script.Parent.studio.TextureDragData)
local TemporaryPreview = require(script.Parent.studio.TemporaryPreview)
local EffectCreator = require(script.Parent.studio.EffectCreator)
local NewEffects = require(script.Parent.editor.NewEffectDefaults)
local CreateEffectMenu = require(script.Parent.ui.CreateEffectMenu)
local SelectEmitters = require(script.Parent.ui.SelectEmitters)
local ExplorerSelect = require(script.Parent.studio.ExplorerSelect)
local EffectPresets = require(script.Parent.studio.EffectPresets)
local EmitterIsolation = require(script.Parent.studio.EmitterIsolation)
local SourceEnabled = require(script.Parent.studio.SourceEnabled)
local MutedBadges = require(script.Parent.studio.MutedBadges)
local SpawnBinding = require(script.Parent.studio.SpawnBinding)
local Schema = require(script.Parent.Runtime.Schema)
local SpawnView = require(script.Parent.ui.SpawnView)
local SpawnCopies = require(script.Parent.studio.SpawnCopies)
local SpawnPreview = require(script.Parent.studio.SpawnPreview)
local GroupSelection = require(script.Parent.studio.GroupSelection)
local GroupAuthoring = require(script.Parent.studio.GroupAuthoring)
local GroupEditView = require(script.Parent.ui.GroupEditView)
local GroupEditTargets = require(script.Parent.ui.GroupEditTargets)
local GroupDifferences = require(script.Parent.studio.GroupDifferences)
local LightPalette = require(script.Parent.ui.LightPalette)
local PathController = require(script.Parent.studio.PathController)
local PathsPopover = require(script.Parent.ui.PathsPopover)
local RailLayout = require(script.Parent.editor.RailLayout)
local ActionNotice = require(script.Parent.ui.ActionNotice)
local FavoriteActions = require(script.Parent.studio.FavoriteActions)
local ShapeSelection = require(script.Parent.editor.ShapeSelection)
local ActionLease = require(script.Parent.ui.ActionLease)
local SelectionEmitters = require(script.Parent.studio.SelectionEmitters)
local GroupPreviewCard = require(script.Parent.ui.GroupPreviewCard)
local PreviewActions = require(script.Parent.studio.PreviewActions)
local RuntimeInstaller = require(script.Parent.studio.RuntimeInstaller)
local function pickerRectangle(preferences: Preferences.Settings, save: (string) -> boolean)
	return {
		read = function()
			return Vector2.new(preferences.colorPickerWidth, preferences.colorPickerHeight),
				Vector2.new(preferences.colorPickerX, preferences.colorPickerY)
		end,
		write = function(size: Vector2, position: Vector2)
			preferences.colorPickerWidth, preferences.colorPickerHeight = size.X, size.Y
			preferences.colorPickerX, preferences.colorPickerY = position.X, position.Y
			save("Color picker layout")
		end,
	}
end
function App.mount(
	pluginInstance: Plugin,
	originalDefinition: Types.PropertyDefinition,
	buildId: string,
	widgetInfo: DockWidgetPluginGuiInfo?
)
	local definition = table.clone(originalDefinition)
	local scope = Scope.new()
	local unload = function()
		scope:destroy()
	end
	scope:track(pluginInstance.Unloading:Connect(function()
		unload()
	end))
	scope:addCleanup(SourceEnabled.retainHistory())
	local uiHistory = ActionHistory.new(scope)
	local quick: any = nil
	local commands = CommandRegistry.new(function()
		return {}
	end)
	scope:addCleanup(function()
		commands:close()
	end)
	local toolbar = pluginInstance:CreateToolbar(Identity.name)
	scope:own(toolbar)
	local toggle = toolbar:CreateButton(
		Identity.idPrefix .. "Editor",
		"Show or hide the Prometheus FX editor",
		ToolbarIcons.Editor,
		"Editor"
	)
	toggle.ClickableWhenViewportHidden = true
	local stored, settingsAvailable = PreferenceStore.read(pluginInstance)
	if scope.destroyed then
		return
	end
	local preferences =
		Preferences.load(stored, definition.absoluteTolerance, definition.id, Styles.initial())
	local firstOpenForBuild = settingsAvailable
		and preferences.lastOpenedBuild ~= buildId
		and (
			type(stored) ~= "table"
			or type(stored.behaviorVersion) ~= "number"
			or stored.behaviorVersion <= Preferences.version
		)
	definition.keepInRange = if definition.valueType == "Scalar"
			and definition.id ~= Definitions.Brightness.id
		then preferences.keepInRange
		else nil
	local renderedLightBrightness = preferences.lightBrightness
	local widget = pluginInstance:CreateDockWidgetPluginGuiAsync(
		Identity.idPrefix .. definition.id .. ".v1",
		widgetInfo
			or DockWidgetPluginGuiInfo.new(
				Enum.InitialDockState.Right,
				preferences.panelOpen,
				false,
				460,
				660,
				360,
				420
			)
	)
	scope:own(widget)
	if scope.destroyed then
		return
	end
	if firstOpenForBuild then
		preferences.lastOpenedBuild = buildId
	end
	preferences.panelOpen = widget.Enabled
	widget.Title = Identity.name
	widget.ZIndexBehavior = Enum.ZIndexBehavior.Global
	local physicalHost: GuiBase2d = if type(widget) == "table" then (widget :: any).container else widget
	CommandRegistry.attach(physicalHost, commands)
	local panelScale = PanelScale.attach(physicalHost, scope)
	panelScale.set(preferences.panelScale)
	local panelRoot = panelScale.root
	panelRoot.ZIndex = 0
	panelRoot.BackgroundTransparency = 0
	local uiHost: DockWidgetPluginGui = setmetatable({
		container = panelRoot,
		WindowFocused = widget.WindowFocused,
		WindowFocusReleased = widget.WindowFocusReleased,
		GetRelativeMousePosition = function()
			return widget:GetRelativeMousePosition()
		end,
		GetPropertyChangedSignal = function(_self, property)
			return widget:GetPropertyChangedSignal(property)
		end,
		BindToClose = function(_self, callback)
			widget:BindToClose(callback)
		end,
	}, {
		__index = function(_self, key)
			return (widget :: any)[key]
		end,
		__newindex = function(_self, key, value)
			(widget :: any)[key] = value
		end,
	}) :: any
	local theme = ThemeRegistry.new(
		if type(widget) == "table" then (widget :: any).container else widget,
		preferences.themeTint,
		nil,
		true
	)
	theme.setAccent(preferences.accent, preferences.accentCustom)
	theme.setLightBrightness(preferences.lightBrightness)
	theme.setMode(preferences.themeMode)
	scope:addCleanup(theme.close)
	-- At 200% an odd physical width can leave a 1px rounding seam between the left
	-- column and the page. Paint the scaled root after ThemeRegistry mounts so both
	-- the seam and SmallTopBar follow Dark custom tints, Light and Studio themes.
	Gui.paint(panelRoot, "BackgroundColor3", Gui.tint("panel", Gui.colors.panel))
	local panelNotice = PanelSizeNotice.new(panelRoot, scope)
	local function resolveAccuracy()
		if
			originalDefinition.id == Definitions.Color.id
			or originalDefinition.id == Definitions.Brightness.id
		then
			preferences.tolerance = originalDefinition.absoluteTolerance
			return
		end
		local absolute, relative = FitAccuracy.resolve(
			originalDefinition,
			preferences.fitModes[definition.id] or "Normal",
			preferences.tolerances[definition.id]
		)
		definition.absoluteTolerance, definition.relativeTolerance =
			absolute or originalDefinition.absoluteTolerance, relative or originalDefinition.relativeTolerance
		preferences.tolerance = definition.absoluteTolerance
	end
	resolveAccuracy()
	local view = EditorView.new(uiHost, definition.property, scope)
	view.hints.gestureSource(function()
		return preferences.mouse
	end)
	local overlays = Gui.frame(uiHost, {
		Name = "Overlays",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Active = false,
		ZIndex = 20,
	})
	overlays:SetAttribute("PFXWheelPassThrough", true)
	overlays:SetAttribute("PFXPressPassThrough", true)
	local actionNotice = ActionNotice.new(overlays, scope)
	view.root:SetAttribute("InspectorHeight", preferences.inspectorHeight)
	view.root.Position = UDim2.fromOffset(preferences.railWidth, 32)
	view.root.Size = UDim2.new(1, -preferences.railWidth, 1, -32)
	local rail = Gui.frame(uiHost, {
		Name = "Modules",
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Size = UDim2.new(0, preferences.railWidth, 1, 0),
	})
	local tabs = Gui.frame(uiHost, {
		Name = "Properties",
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Position = UDim2.fromOffset(preferences.railWidth, 0),
		Size = UDim2.new(1, -preferences.railWidth, 0, 32),
	})
	local panelUi = {
		buttons = {} :: { [string]: TextButton },
		icons = {} :: { [string]: Frame },
		iconNames = {
			Size = "SizeTab",
			Transparency = "TransparencyTab",
			Squash = "SquashTab",
			Color = "ColorTab",
		} :: { [string]: string },
		labelWidth = 0,
		tabHeight = 32,
		grid = Instance.new("UIGridLayout"),
		padding = Instance.new("UIPadding"),
		inspectorResize = nil :: any,
		sizeInput = nil :: any,
		smallLayout = false,
		smallModules = nil :: any,
		bodyScroll = nil :: any,
		evaluateSmall = nil :: any,
		requestSmall = nil :: any,
	}
	function panelUi.anchor(ordinary: GuiObject): GuiObject
		return if panelUi.smallLayout and panelUi.smallModules then panelUi.smallModules.button else ordinary
	end
	panelUi.grid.SortOrder = Enum.SortOrder.LayoutOrder
	panelUi.grid.CellPadding = UDim2.fromOffset(2, 0)
	panelUi.grid.FillDirectionMaxCells = #Definitions.product
	panelUi.grid.Parent = tabs
	panelUi.padding.Parent = tabs
	local switchProperty: (Types.PropertyDefinition, boolean?, boolean?) -> ()
	local switchModule: (string, boolean?, boolean?, ParticleEmitter?) -> boolean
	local module = "Curves"
	local actionMessage = ""
	local compact = false
	local templateEpoch = 0
	local curveRow: any = nil
	local colorContext: any = {}
	local textureEditor: any = nil
	local p499: any = { fitCountCache = nil, nativeBridges = {} }
	local textureRecent = TextureId.store(pluginInstance)
	local bindTextureRecent, acknowledgeTextureRecent = require(script.Parent.studio.TextureRecentObserver).new(
		scope,
		textureRecent,
		function()
			return widget.Enabled and not compact
		end,
		function()
			if textureEditor then
				textureEditor.refreshRecent()
			end
		end
	)
	local spawnEditor: any = nil
	local spawnPreview: any = nil
	local groupSelection: any = nil
	local paths: any = nil
	local pathsPopup: any = nil
	local groupCard: any = nil
	local groupMode = false
	local groupEdit: any = {
		order = GroupAuthoring.order(),
		open = false,
		gesture = false,
		metrics = { reads = {}, elapsedMs = 0, updates = 0 },
	}
	local spawnCommitted: ((ParticleEmitter?) -> ())? = nil
	local previewActions: any = nil
	local triggerPreview: (string, string) -> boolean
	local runtimeController: any = nil
	local inputRouter: any = nil
	local railResize: any = nil
	local openSettings: () -> boolean
	local modules: { [string]: { root: GuiObject, render: () -> (), typing: () -> boolean, fit: (() -> ())? } } =
		{}
	local creation: any = nil
	local launcherCreation: any = nil
	local effectPresets: EffectPresets.Controller
	local soloButton: TextButton
	local selectEmitters: any = nil
	local soloIcon: Frame
	local soloCaption: TextLabel
	local createEffect: (EffectCreator.Kind, string?, string?) -> EffectPresets.Result
	local cachedTarget: Instance? = nil
	local cachedViews: { [string]: any } = {}
	local input = Input.new(widget, view.root, scope, pluginInstance)
	local propertyHints: { [string]: string } = {
		Size = "Size — Make particles bigger or smaller over their life.",
		Transparency = "Transparency — Make particles fade in or out.",
		Squash = "Squash — Stretch particles tall or wide.",
		Color = "Color — Change how particles change color over time.",
	}
	for i, def in Definitions.product do
		local button = Gui.button(tabs, def.property, {
			Name = "Property" .. def.property,
			Position = UDim2.fromScale((i - 1) / #Definitions.product, 0),
			Size = UDim2.new(1 / #Definitions.product, -2, 1, -2),
			TextSize = 10,
		})
		panelUi.buttons[def.id] = button
		panelUi.labelWidth = math.max(
			panelUi.labelWidth,
			game:GetService("TextService")
				:GetTextSize(def.property, button.TextSize, button.Font, Vector2.new(1000, 32)).X
		)
		button.LayoutOrder = i
		local icon = Icons.mount(button, panelUi.iconNames[def.property], Gui.colors.text, 16)
		icon.Visible = false
		panelUi.icons[def.id] = icon
		button:SetAttribute("PFXLongHintDelay", true)
		view.hint(button, propertyHints[def.property] or def.property)
		scope:track(button.Activated:Connect(function(event)
			if not event or (not input:pressConsumed(event) and not Input.eventModifiers(event)) then
				switchProperty(def)
			end
		end))
	end
	local moduleHints: { [string]: string } = {
		Curves = "Curves — Shape how particles change over their life.",
		Emitter = "Emitter — Control how fast and when particles spawn.",
		Texture = "Texture — Pick the picture or flipbook each particle uses.",
	}
	for i, name in { "Curves", "Emitter", "Texture" } do
		local button = Gui.button(rail, "", {
			Name = name,
			Position = UDim2.fromOffset(8, 8 + (i - 1) * 48),
			Size = UDim2.fromOffset(28, 28),
			TextSize = 10,
		})
		Gui.label(rail, {
			Name = name .. "Label",
			Text = name,
			TextSize = 8,
			TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(2, 38 + (i - 1) * 48),
			Size = UDim2.fromOffset(40, 12),
		})
		Icons.mount(button, name, Gui.colors.muted, 18)
		button:SetAttribute("PFXLongHintDelay", true)
		view.hint(button, moduleHints[name] or name)
		scope:track(button.Activated:Connect(function()
			switchModule(name, true)
		end))
	end
	input.wheelDiagnostics = WheelDiagnostics.new(scope)
	view.overflow.bind(input)
	input.mouseSettings = preferences.mouse
	input.root:SetAttribute(PopupScale.attribute, preferences.popupScale)
	local wheel = WheelNumbers.new(input, scope, view.hints)
	input.wheel = wheel
	view.setHintFilter(function(button)
		return not input:modalBlocked(button)
	end)
	local graph = Graph.new(view.graphParent, input, scope, function()
		return preferences.newKeyShape, preferences.newKeyTangents
	end)
	graph.mouseSettings = preferences.mouse
	local renderPending = true
	local lifeStrip = LifeStrip.new(view.lifeStrip, scope, function()
		renderPending = true
	end, view.hint)
	graph.snap = preferences.snap
	graph.snapStep = preferences.snapStep
	graph.crossing = preferences.crossing
	graph.autoFit = true
	graph.autoShrink = preferences.autoShrink
	graph.edgeBehavior = preferences.edgeBehavior
	graph.growSpeed = preferences.growSpeed
	graph.bumpAtLimits = preferences.bumpAtLimits
	graph.dragValues = preferences.dragValues
	local function applyGraphStyle()
		local style = Styles.get("A", preferences.themeMode, preferences.lightBrightness, preferences.accent)
		style.gridStyle = preferences.gridStyle
		style.filledEnvelope = if preferences.envelopeFill == "Default"
			then style.classic
			else preferences.envelopeFill == "Filled"
		style.envelopeFillColor = if preferences.envelopeFill == "Filled" then theme.accentColor() else nil
		if preferences.envelopeFill == "Outline" then
			-- The outline follows the chosen Highlight instead of the fixed theme envelope color.
			local accent = theme.accentColor()
			style.envelope, style.envelopeHandle = accent, accent
			style.continuationEnvelope = accent:Lerp(style.canvas, 0.45)
		end
		graph:setStyle(style)
		renderedLightBrightness = preferences.lightBrightness
	end
	applyGraphStyle()
	scope:track(theme.changed:Connect(function()
		if preferences.envelopeFill == "Filled" or preferences.envelopeFill == "Outline" then
			applyGraphStyle()
			renderPending = true
		end
	end))
	local cleaned, pendingFit, pendingNormalize = false, false, false
	-- Refit after I let go (Off-screen / Stop): expand-only refit at gesture end.
	local pendingRefit = false
	local expectedEnabled = widget.Enabled
	local reconcileQueued = false
	local render: () -> ()
	local setOpen: (boolean, boolean?) -> ()
	local refreshSelection: ({ Instance }?) -> ()
	local applySelection: () -> ()
	local dispatch: (string) -> ()
	local settingsAction: (string, any?) -> boolean
	local isolation = EmitterIsolation.new(workspace, function()
		renderPending = true
	end, nil, { recoveryRoot = game, explorerNames = preferences.showMutedInExplorer })
	local badgeService = MutedBadges.new(workspace)
	local isolationBanner = Gui.frame(uiHost, {
		Name = "IsolationStatus",
		BackgroundColor3 = Gui.tint("selection", require(script.Parent.ui.DesignTokens).colors.selFill),
		Position = UDim2.new(0, preferences.railWidth, 1, -36),
		Size = UDim2.new(1, -preferences.railWidth, 0, 36),
		Visible = false,
		ZIndex = 70,
	})
	local isolationWarning = Gui.label(isolationBanner, {
		Name = "Warning",
		Text = "",
		Position = UDim2.fromOffset(74, 2),
		Size = UDim2.new(1, -82, 1, -4),
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		TextSize = 11,
		TextColor3 = Gui.colors.text,
		ZIndex = 71,
	})
	local bannerRestore = Gui.button(isolationBanner, "Restore", {
		Name = "Restore",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.new(0, 4, 0.5, 0),
		Size = UDim2.fromOffset(66, 28),
		TextSize = 11,
		ZIndex = 71,
	})
	view.hint(isolationWarning, "Muted emitters")
	local selectSoloIssues = Gui.button(isolationBanner, "Select", {
		Name = "SelectIssues",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(48, 24),
		Visible = false,
		ZIndex = 71,
	})
	scope:track(selectSoloIssues.Activated:Connect(function()
		local _, targets = isolation.issueInfo()
		if #targets > 0 then
			game:GetService("Selection"):Set(targets)
		end
	end))
	local frameMetrics = {
		selectionEvents = 0,
		selectionHandlingMs = 0,
		frames = 0,
		lastMs = 0,
		renders = 0,
		settingsRenders = 0,
		graphRenders = 0,
		times = {} :: { number },
		callbackTimes = {} :: { number },
	}
	local keyDiagnostics = function(): string
		return "Last key: none"
	end
	local controller = Target.new(definition, function()
		if widget.Enabled and not cleaned then
			renderPending = true
		end
	end)
	local shortcuts = Shortcuts.new(preferences.shortcuts)
	local projectPreferences: (PreferenceProjection.Fields?) -> () = function(_dirty) end
	local preferenceStore = PreferenceStore.new(
		pluginInstance,
		function(message)
			actionMessage = message
			renderPending = true
			if controller.session and not cleaned then
				controller.session.message = message
				controller.session:emit()
			end
		end,
		settingsAvailable,
		function(dirty)
			projectPreferences(dirty)
		end,
		preferences
	)
	commands.context = function()
		return {
			module = module,
			settingsWritable = preferenceStore:canSave() and not (type(stored) == "table" and type(
				stored.behaviorVersion
			) == "number" and stored.behaviorVersion > Preferences.version),
		}
	end
	local appearanceActions: { [string]: string } = {
		ThemeMode = "themeMode",
		ThemeTint = "themeTint",
		Accent = "accent",
		AccentCustom = "accentCustom",
		LightBrightness = "lightBrightness",
		Style = "style",
		GridStyle = "gridStyle",
		EnvelopeFill = "envelopeFill",
	}
	local prefHistory = require(script.Parent.studio.PreferenceHistory).new(
		preferences,
		preferenceStore,
		uiHistory,
		function(changes)
			local dirty = {}
			for _, change in changes do
				dirty[change.field] = true
			end
			projectPreferences(dirty)
			render()
		end,
		function(edits)
			if isolation.active() then
				for _, edit in edits do
					if edit.field == "showMutedInExplorer" then
						return false
					end
				end
			end
			return true
		end
	)
	local function savePreferences(actionName: string?, explicitFields: { [string]: boolean }?): boolean
		projectPreferences(nil)
		local field = if actionName then appearanceActions[actionName] else nil
		local saved, before, after, receipt = preferenceStore:save(
			preferences,
			explicitFields or (if field then { [field] = true } else {}),
			actionName ~= nil
		)
		if actionName then
			if saved then
				prefHistory.record(actionName, before, after, receipt)
			else
				prefHistory.sync()
			end
		end
		return saved
	end
	-- P498 items 14 and 17: physical Ctrl+Z goes to Studio's native history, so
	-- proportion changes and Saved colors edits leave a native waypoint whose Undo
	-- restores them (the GradientHistory bridge, as Texture Recent uses).
	p499.SettingsRead = require(script.Parent.studio.SettingsRead)
	function p499.nativeBridge(recording: string, folder: string, subject: string)
		local bridge = p499.nativeBridges[recording]
		if not bridge then
			bridge = require(script.Parent.studio.GradientHistory).new(pluginInstance, function() end, nil, {
				recording = recording,
				folder = folder,
				subject = subject,
				record = uiHistory.record,
				owner = uiHistory,
			})
			p499.nativeBridges[recording] = bridge
			scope:addCleanup(bridge.close)
			uiHistory.guardNative(recording, bridge.prepareSetting)
		end
		return bridge
	end
	function p499.recordProportion(label: string, field: string, before: any, after: any): (boolean, string?)
		if p499.SettingsRead.equal(before, after) then
			return true, nil
		end
		local edits = {
			{
				field = field,
				before = p499.SettingsRead.copy(before),
				after = p499.SettingsRead.copy(after),
			},
		}
		local bridge =
			p499.nativeBridge("PrometheusFX.Proportions", "Prometheus FX Proportion Undo", "Proportions")
		local ok, reason = bridge.changeSetting(label, function(redo: boolean): (boolean, string?)
			local saved, problem = preferenceStore:patchUserSettings(preferences, edits, not redo)
			if saved then
				prefHistory.sync()
				if field == "railWidth" and panelUi.requestSmall then
					panelUi.requestSmall()
				end
				renderPending = true
			end
			return saved, problem
		end)
		if not ok and ChangeHistoryService:IsRecordingInProgress() then
			-- Studio is recording another edit; keep the change via checked local history.
			local saved, problem = prefHistory.patch(label, edits)
			if saved then
				if field == "railWidth" and panelUi.requestSmall then
					panelUi.requestSmall()
				end
				renderPending = true
			end
			return saved, problem
		end
		return ok, reason
	end
	local function refreshSavedPalettes()
		local gradient = colorContext.gradient
		if gradient and gradient.picker and gradient.picker.palette then
			gradient.picker.palette.render()
		end
		if pathsPopup and pathsPopup.picker and pathsPopup.picker.palette then
			pathsPopup.picker.palette.render()
		end
	end
	function p499.undoableSavedColors(port: any): any
		return {
			read = port.read,
			write = function(edit: ({ string }) -> boolean): (boolean, string?)
				local before = port.read()
				local after = table.clone(before)
				local edited, accepted = pcall(edit, after)
				if not edited or accepted ~= true then
					return port.write(edit)
				end
				if p499.SettingsRead.equal(before, after) then
					return true, nil
				end
				local function filled(slots: { string }): number
					local count = 0
					for _, value in slots do
						if type(value) == "string" and value ~= "" then
							count += 1
						end
					end
					return count
				end
				-- Only a removal gets its own Undo step; saves and moves keep the plain
				-- write, and an active picker recording is never interrupted.
				if filled(after) >= filled(before) then
					return port.write(edit)
				end
				if ChangeHistoryService:IsRecordingInProgress() then
					local saved, issue = port.write(edit)
					if saved then
						uiHistory.record("Saved colors", function()
							local okRestore = port.write(function(slots)
								table.clear(slots)
								for index, value in before do
									slots[index] = value
								end
								return true
							end)
							refreshSavedPalettes()
							renderPending = true
							return okRestore
						end, function()
							local okRedo = port.write(function(slots)
								table.clear(slots)
								for index, value in after do
									slots[index] = value
								end
								return true
							end)
							refreshSavedPalettes()
							renderPending = true
							return okRedo
						end)
					end
					return saved, issue
				end
				local bridge = p499.nativeBridge(
					"PrometheusFX.SavedColors",
					"Prometheus FX Saved Colors Undo",
					"Saved colors"
				)
				local ok, problem = bridge.changeSetting(
					"Saved colors",
					function(redo: boolean): (boolean, string?)
						local target = if redo then after else before
						local saved, issue = port.write(function(slots)
							table.clear(slots)
							for index, value in target do
								slots[index] = value
							end
							return true
						end)
						refreshSavedPalettes()
						renderPending = true
						return saved, issue
					end
				)
				if not ok and ChangeHistoryService:IsRecordingInProgress() then
					return port.write(edit)
				end
				return ok, problem
			end,
		}
	end
	Confirm.get(input).storage(function()
		return Vector2.new(preferences.confirmWidth, preferences.confirmHeight)
	end, function(size)
		preferences.confirmWidth, preferences.confirmHeight = size.X, size.Y
		savePreferences("Resize confirmation")
	end)
	local preferenceOwner = {
		closed = false,
		message = "",
		emit = function()
			renderPending = true
		end,
	}
	local explorerSelection = {}
	do
		local EffectTargets = require(script.Parent.studio.EffectTargets)
		local recent: { Instance } = {}
		local singles: { [ParticleEmitter]: number } = {}
		setmetatable(singles, { __mode = "k" })
		local singleOrder = 0
		local lastAdded: ParticleEmitter? = nil
		local previousSelection: { [Instance]: boolean } = {}
		local function observePicks(selected: { Instance }, knownMembers: { [Instance]: boolean }?)
			local present: { [Instance]: boolean } = knownMembers or {}
			local temporary = TemporaryPreview.readScope()
			local added: ParticleEmitter? = nil
			for index = #selected, 1, -1 do
				local object = selected[index]
				if not knownMembers then
					present[object] = true
				end
				if
					not added
					and not previousSelection[object]
					and object:IsA("ParticleEmitter")
					and object:IsDescendantOf(game)
					and not temporary(object)
				then
					added = object
					if knownMembers then
						break
					end
				end
			end
			lastAdded = added or lastAdded
			previousSelection = present
			local single = selected[1]
			if
				#selected == 1
				and single:IsA("ParticleEmitter")
				and single:IsDescendantOf(game)
				and not temporary(single)
			then
				singleOrder += 1
				singles[single] = singleOrder
			end
		end
		local function confirmed(selected: { Instance }): SelectionEmitters.Result?
			local result = groupSelection and groupSelection.result
			if result and not groupSelection.pending and SelectionEmitters.same(result.roots, selected) then
				return result
			end
			return nil
		end
		local function target(selected: { Instance }, result: SelectionEmitters.Result?): Instance?
			if result then
				local members = result.members
				if #members == 1 then
					return members[1]
				end
				if #members > 1 then
					return nil
				end
			end
			if #selected ~= 1 then
				return nil
			end
			local object = selected[1]
			if not object:IsDescendantOf(game) or TemporaryPreview.is(object) then
				return nil
			end
			if object:IsA(definition.className) then
				return object
			end
			if not Schema.isPartContainer(object) and not object:IsA("Attachment") then
				return nil
			end
			local found: Instance? = nil
			for _, child in object:GetDescendants() do
				if child:IsA(definition.className) and not TemporaryPreview.is(child) then
					if found then
						return nil
					end
					found = child
				end
			end
			return found
		end
		function explorerSelection.target(current: { Instance }?): Instance?
			local selected = current or Selection:Get()
			return target(selected, confirmed(selected))
		end
		function explorerSelection.observe(
			grouped: boolean
		): ({ Instance }, Instance?, { [Instance]: boolean }?)
			local selected = Selection:Get()
			local result = confirmed(selected)
			-- A verified prepared leaf roster uses one immutable table for
			-- both roots and areas. Its membership already describes the picks.
			local known: { [Instance]: boolean }? = if result and result.roots == result.areas
				then result.membership :: any
				else nil
			observePicks(selected, known)
			local single = if grouped then nil else target(selected, result)
			if result and #result.members > 0 then
				recent = result.areas
			elseif single then
				recent = { single }
			end
			return selected, single, known
		end
		function explorerSelection.recallSingle(): { Instance }?
			local selected = Selection:Get()
			observePicks(selected)
			local newest, order = nil, 0
			local temporary = TemporaryPreview.readScope()
			for emitter, seenAt in pairs(singles) do
				if not emitter:IsDescendantOf(game) or temporary(emitter) then
					singles[emitter] = nil
				elseif seenAt > order then
					newest, order = emitter, seenAt
				end
			end
			if newest then
				return { newest :: Instance }
			end
			return explorerSelection.recall()
		end
		function explorerSelection.recall(): { Instance }?
			local selected = Selection:Get()
			observePicks(selected)
			if #selected > 1 and lastAdded and previousSelection[lastAdded] then
				local current = EffectTargets.collect("Selection", selected, game)
				local parent = EffectTargets.collect("Parent", { lastAdded }, game)
				local expanded: { Instance } = {}
				for _, emitter in current.members do
					table.insert(expanded, emitter)
				end
				for _, emitter in parent.members do
					if not current.membership[emitter] then
						table.insert(expanded, emitter)
					end
				end
				return expanded
			end
			local result = confirmed(selected)
			local roots = recent
			if
				result
				and #result.members > 0
				and (#selected ~= 1 or not selected[1]:IsA("ParticleEmitter"))
			then
				roots = result.areas
			elseif target(selected, result) then
				-- A currently selected emitter still uses the nearby selection scope.
				return nil
			elseif groupSelection.pending and SelectionEmitters.same(groupSelection.roots, selected) then
				return {}
			end
			local live = {}
			local temporary = TemporaryPreview.readScope()
			for _, root in roots do
				if root:IsDescendantOf(game) and not temporary(root) then
					table.insert(live, root)
				end
			end
			return live
		end
	end
	local function getSession()
		return controller.session
	end
	local service = EditorService.new(getSession, PresetService.new(pluginInstance, getSession))
	local function perform(command: Commands.Command): boolean
		wheel.finish(false)
		input:finish(true)
		local s = controller.session
		if not s then
			return false
		end
		graph:captureEdit()
		if s.ending then
			s:settle()
		end
		local snapshot = service.getSnapshot()
		local result = service.applyCommands({
			targetHandle = snapshot.targetHandle or "",
			propertyId = s.definition.id,
			documentId = s.document.id,
			revision = s.revision,
			epoch = s.epoch,
			commands = { command },
		})
		if result.status == "Unchanged" then
			graph.editBefore, graph.editFocus = nil, nil
			return true
		end
		if result.status == "Applied" or result.authorApplied == true then
			if command.kind == "Replace" then
				graph:fit(false)
				graph.editBefore, graph.editFocus = nil, nil
				pendingFit = false
			else
				pendingFit = command.kind == "Edit" or command.kind == "EditSelected"
				if not pendingFit then
					graph.editBefore, graph.editFocus = nil, nil
				end
			end
			return true
		else
			s.message = result.message or result.status
			s:emit()
			graph.editBefore = nil
			graph.editFocus = nil
			return false
		end
	end
	local inspector = Inspector.new(
		view.fields,
		scope,
		getSession,
		function()
			input:finish(true)
		end,
		perform,
		input,
		function()
			pendingFit = true
		end,
		function()
			return graph.crossing
		end,
		function()
			graph:captureEdit()
		end
	)
	local settlement = OverlaySettlementController.new({
		host = physicalHost,
		emission = function()
			return colorContext.view
		end,
		gradient = function()
			return colorContext.gradient
		end,
		inspector = inspector,
		session = function()
			return controller.session
		end,
		finishWheel = wheel.finish,
		finishInput = function(cancel)
			input:finish(cancel)
		end,
		settleSpawn = function()
			return not spawnEditor or spawnEditor.settle()
		end,
	})
	local settleCurves = settlement.curves
	local spawnBinding: SpawnBinding.Binding
	spawnBinding = SpawnBinding.new({
		before = settleCurves,
		groupActive = function()
			return groupEdit.open and module == "Emitter" and groupEdit.roster ~= nil
		end,
		group = function(): SpawnBinding.GroupScope?
			if not groupEdit.open or module ~= "Emitter" or not groupEdit.roster then
				return nil
			end
			local members = {}
			local parents: { [ParticleEmitter]: Instance? } = {}
			for _, member in groupEdit.roster.eligible do
				table.insert(members, member.emitter)
				parents[member.emitter] = member.emitter.Parent
			end
			local function eligible(emitter)
				return emitter.Parent == parents[emitter] and GroupAuthoring.blocked(emitter) == nil
			end
			return {
				members = members,
				current = groupEdit.current,
				eligible = eligible,
				started = groupEdit.started,
				released = groupEdit.released,
				preview = if spawnBinding.target
					then GroupAuthoring.previewStage(
						members,
						spawnBinding.target,
						eligible,
						groupEdit.preview,
						groupEdit.roster.size > GroupAuthoring.previewLimit
					)
					else nil,
			}
		end,
		previewWritable = function(force)
			return runtimeController:previewWritable(force)
		end,
		committed = function()
			if spawnCommitted then
				spawnCommitted(nil)
			end
		end,
		changed = function()
			renderPending = true
		end,
	})
	local copies = SpawnCopies.new(isolation.enroll)
	runtimeController = RuntimeInstaller.new({
		bundle = script.Parent.Runtime,
		before = function()
			input:finish(false)
			return settleCurves() and (not spawnEditor or spawnEditor.settle())
		end,
		changed = function()
			renderPending = true
		end,
	})
	local autoScript: any = nil
	local autoToast = Gui.frame(overlays, {
		Name = "GameScriptNotice",
		Visible = false,
		Position = UDim2.new(0, 6, 1, -48),
		Size = UDim2.new(1, -12, 0, 41),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 121,
	})
	Gui.corner(autoToast, 6)
	local toastIcon = Icons.mount(autoToast, "GameScriptAuto", Gui.colors.muted, 16)
	toastIcon.Position = UDim2.new(0, 12, 0.5, 0)
	local autoText = Gui.label(autoToast, {
		Name = "Message",
		Text = "",
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextWrapped = true,
		Position = UDim2.fromOffset(23, 0),
		Size = UDim2.new(1, -85, 1, 0),
		ZIndex = 122,
	})
	local autoUndo = Gui.button(autoToast, "Undo", {
		Position = UDim2.new(1, -58, 0.5, -11),
		Size = UDim2.fromOffset(50, 22),
		BackgroundTransparency = 1,
		TextColor3 = Gui.colors.accent,
		ZIndex = 122,
	})
	local toastWidth, lastToast, lastUndo = -1, "", false
	local function layoutScriptToast()
		if not autoToast.Visible then
			return
		end
		local left = if compact or panelUi.smallLayout then 0 else preferences.railWidth
		local bottom = if isolationBanner.Visible then 36 else 0
		local width = math.max(1, PanelScale.logicalSize(overlays).X - left - 12)
		if width ~= toastWidth or autoText.Text ~= lastToast or autoUndo.Visible ~= lastUndo then
			toastWidth, lastToast, lastUndo = width, autoText.Text, autoUndo.Visible
			local stacked = lastUndo and width < 170
			local actionWidth = if lastUndo and not stacked then 48 else 0
			local textWidth = math.max(1, width - 48 - actionWidth)
			local textHeight = math.max(
				22,
				game:GetService("TextService")
					:GetTextSize(lastToast, autoText.TextSize, autoText.Font, Vector2.new(textWidth, 4096)).Y
			)
			local height = textHeight + 16 + (if stacked then 26 else 0)
			autoToast.Size = UDim2.fromOffset(width, height)
			toastIcon.Position = UDim2.fromOffset(20, 8 + textHeight / 2)
			autoText.Position, autoText.Size =
				UDim2.fromOffset(36, 8), UDim2.fromOffset(textWidth, textHeight)
			autoUndo.Size = UDim2.fromOffset(40, 22)
			autoUndo.Position = UDim2.new(1, -52, 0, if stacked then height - 30 else (height - 22) / 2)
		end
		autoToast.Position = UDim2.new(0, left + 6, 1, -bottom - autoToast.Size.Y.Offset - 6)
	end
	local toastGeneration = 0
	local function clearScriptToast()
		toastGeneration += 1
		autoToast.Visible = false
	end
	local function showScriptToast(message: string, undo: boolean)
		if cleaned or compact or not widget.Enabled then
			return
		end
		toastGeneration += 1
		local stamp = toastGeneration
		autoText.Text = message
		autoUndo.Visible = undo
		autoToast.Visible = true
		layoutScriptToast()
		renderPending = true
		task.delay(6, function()
			if not cleaned and stamp == toastGeneration then
				autoToast.Visible = false
			end
		end)
	end
	autoScript = require(script.Parent.studio.AutoGameScript).new(
		game,
		runtimeController,
		function()
			return input.active or spawnBinding.operation ~= nil
		end,
		showScriptToast,
		false,
		function()
			renderPending = true
		end
	)
	scope:addCleanup(autoScript.close)
	scope:track(autoUndo.Activated:Connect(function()
		clearScriptToast()
		autoScript.undo()
	end))
	if preferences.autoGameScript then
		task.defer(function()
			if not cleaned then
				autoScript.set(true, true)
			end
		end)
	end
	spawnPreview = SpawnPreview.new({ allowed = isolation.allows }, function(emitter)
		return spawnBinding:previewConfig(emitter)
	end, {
		limitEditHitches = true,
		previewWritable = function(force)
			return runtimeController:previewWritable(force)
		end,
		muted = function(emitter)
			local config = spawnBinding.config
			if emitter ~= spawnBinding.target or not config then
				return false
			end
			if not spawnBinding.controlled then
				return spawnBinding:isMuted("stream")
			end
			local count = (
				if config.stream then 1 + (if config.moreStreams then #config.moreStreams else 0) else 0
			) + #config.bursts
			return count > 0 and spawnBinding:mutedCount() == count
		end,
		selection = function()
			return Selection:Get()
		end,
		changed = function(message)
			spawnBinding.message = message
			if widget.Enabled then
				renderPending = true
			end
		end,
	})
	spawnPreview:setLabelVisible(preferences.textureCopyLabel)
	groupSelection = GroupSelection.new({
		reader = function(emitter)
			return spawnBinding:previewConfig(emitter)
		end,
		allowed = isolation.allows,
		changed = function()
			if applySelection then
				applySelection()
			end
		end,
	})
	local transport = require(script.Parent.studio.PreviewTransportController).new({
		scope = scope,
		binding = spawnBinding,
		preview = spawnPreview,
		visible = function()
			return widget.Enabled and not compact
		end,
		grouped = function()
			return groupMode
		end,
		groupRoots = function()
			local selected = if groupMode and groupCard then groupCard.list.selection() else {}
			return if #selected > 0 then selected else Selection:Get()
		end,
		playbackMembers = function()
			local selected = if groupCard then groupCard.list.selection() else {}
			local result = groupSelection.result
			return if #selected > 0 then selected elseif result then result.members else {}
		end,
		groupMembers = function()
			local targets = {}
			if groupEdit.open and groupEdit.roster then
				for _, member in groupEdit.roster.eligible do
					table.insert(targets, member.emitter)
				end
			end
			return targets
		end,
		cancelAction = function()
			if previewActions and (previewActions.pending or previewActions.flushing) then
				previewActions:cancel(true)
			end
		end,
	})
	-- The header and the quick commands share one answer about what can play.
	local function canPreview(): (boolean, string?)
		if not groupMode then
			local target = spawnBinding.target
			if not target then
				return false, "Select an emitter."
			end
			local info = spawnPreview:inspect(target)
			-- The native exclusion has its own header text.
			local roblox = info.native and require(script.Parent.Runtime.EditorState).authoredEnabled(target)
			return info.canEmit, if roblox then nil else info.reason
		end
		local picked = if groupCard then groupCard.list.selection() else {}
		local result = groupSelection.result
		local members = if #picked > 0 then picked elseif result then result.members else {}
		if #picked == 0 and not groupSelection.pending then
			if groupSelection.previewable > 0 then
				return true, nil
			end
			members = if spawnBinding.target then { spawnBinding.target } else {}
		end
		local inspect = require(script.Parent.studio.PreviewConfig).inspect
		for _, member in members do
			if inspect(member, spawnPreview.readConfig, spawnPreview.features, isolation.allows).canEmit then
				return true, nil
			end
		end
		return false, "No selected emitter has a PFX stream or burst to preview."
	end
	local updatePreview, stopPreview = transport.update, transport.stop
	spawnCommitted = transport.committed
	groupCard = GroupPreviewCard.new(uiHost, scope, input, {
		light = function()
			return theme.mode() == "Light"
		end,
		context = function()
			if not groupMode or not widget.Enabled then
				return nil
			end
			return { owner = preferenceOwner, epoch = groupSelection.epoch, revision = 0, keyId = "group" }
		end,
		generation = function()
			return groupSelection.epoch
		end,
		settle = function()
			wheel.finish(false)
			input:finish(false)
			return settleCurves() and (not spawnEditor or spawnEditor.settle())
		end,
		emit = function()
			spawnPreview:setEditFocused(true)
			updatePreview(0)
			return spawnPreview:emitExplicit(transport.groupRoots(), "Panel", "Selection")
		end,
		stop = function()
			stopPreview()
		end,
		replay = function(value)
			updatePreview(0)
			return transport.setCurrentLoop(value)
		end,
		state = function()
			local result = groupSelection.result
			local control = spawnPreview:groupController(if result then result.members else nil)
			local core = control.session
			local skipped = if control.snapshot and control.kind == "Selection"
				then core.skipped
				else groupSelection.skipped
			if control.snapshot and control.kind == "Selection" and #control.ignoredRoots > 0 then
				skipped = table.clone(skipped)
				for _, entry in control.ignoredRoots do
					table.insert(skipped, { name = entry.root.Name, reason = entry.reason })
				end
			end
			return {
				title = groupSelection:title(),
				count = if result then #result.members else 0,
				previewable = groupSelection.previewable,
				preparing = groupSelection.pending
					or spawnPreview.request ~= nil
					or control.resolving
					or core.state == "Preparing",
				stoppable = spawnPreview:canStop(),
				replay = transport.currentLoop(),
				playing = core.handle ~= nil and core.handle:isPlaying(),
				timer = preferences.effectTimer,
				elapsed = core.elapsed,
				phase = core.state,
				skipped = skipped,
				message = if groupSelection.message ~= ""
					then groupSelection.message
					else spawnPreview.message,
			}
		end,
		hint = view.hint,
		primary = function(member)
			return #groupEdit.order.members() > 1 and groupEdit.primaryMember() == member
		end,
		primarySpacing = function()
			return #groupEdit.order.members() > 1
		end,
		parentLabel = function(member)
			local parent = member.Parent
			return if #groupEdit.order.members() > 1 and parent then parent:GetFullName() else nil
		end,
		canUsePrimary = function(member)
			local members = groupEdit.order.members()
			return #members > 1
				and table.find(members, member) ~= nil
				and GroupAuthoring.blocked(member) == nil
		end,
		usePrimary = function(member)
			if groupEdit.gesture or #groupEdit.order.members() < 2 or GroupAuthoring.blocked(member) then
				return false
			end
			if groupEdit.order.use(member) then
				if groupEdit.open then
					applySelection()
				else
					groupCard.render()
				end
				return true
			end
			return false
		end,
		openEmitter = function(member)
			return member:IsA("ParticleEmitter") and switchModule("Emitter", nil, nil, member)
		end,
		members = function()
			local result = groupSelection.result
			return if result then result.members else {}
		end,
		committed = transport.committed,
		select = function(emitter)
			Selection:Set({ emitter })
		end,
		soloState = function(emitter)
			if not emitter:IsDescendantOf(workspace) then
				return "outside"
			end
			local issue = isolation.issueInfo()
			if issue == "Solo belongs to another Studio user." then
				return "blocked"
			end
			if isolation.soloed(emitter) then
				return "solo"
			end
			return if isolation.allows(emitter) then "normal" else "hidden"
		end,
		solo = function(emitter, selected)
			local ok, err
			if selected and #selected > 0 then
				ok, err = isolation.toggle(selected, false)
			else
				ok, err = isolation.soloOne(emitter)
			end
			actionMessage = if ok then "" else err
			bannerRestore.Active = isolation.active()
			renderPending = true
			return ok, err
		end,
		soloAll = function(emitters, on)
			local ok, err = isolation.soloAll(emitters, on)
			actionMessage = if ok then "" else err
			bannerRestore.Active = isolation.active()
			renderPending = true
			return ok, err
		end,
		soloActive = function()
			return isolation.active()
		end,
		clearSolo = function()
			local ok, err = isolation.restore()
			actionMessage = if ok then "" else err
			bannerRestore.Active = isolation.active()
			renderPending = true
			return ok, err
		end,
	})
	modules.Curves = {
		root = view.root,
		render = function()
			graph:render()
			if colorContext.gradient then
				colorContext.gradient.render()
			end
		end,
		typing = function()
			return inspector.typing() or (colorContext.gradient ~= nil and colorContext.gradient.typing())
		end,
	}
	local function setAccuracy(mode: string, custom: number?, reset: boolean?): boolean
		if
			originalDefinition.id == Definitions.Color.id
			or originalDefinition.id == Definitions.Brightness.id
		then
			return false
		end
		local absolute, relative =
			FitAccuracy.resolve(originalDefinition, mode, custom or preferences.tolerances[definition.id])
		if absolute == nil or relative == nil then
			return false
		end
		local s = controller.session
		if s and not s:setTolerance(absolute, relative) then
			return false
		end
		definition.absoluteTolerance, definition.relativeTolerance = absolute, relative
		preferences.tolerance = absolute
		preferences.fitModes[definition.id] = mode
		if reset then
			preferences.tolerances[definition.id] = nil
		elseif mode == "Custom" then
			preferences.tolerances[definition.id] = absolute
		end
		savePreferences("Fit accuracy")
		render()
		return true
	end
	local settings = Settings.new(
		overlays,
		scope,
		preferences,
		function(name, value)
			return settingsAction(name, value)
		end,
		function(n, reset)
			return setAccuracy(if reset then "Normal" else "Custom", n, reset)
		end,
		function()
			savePreferences("Settings layout")
		end,
		input,
		function()
			return originalDefinition.absoluteTolerance
		end,
		function()
			return preferences.fitModes[definition.id] == "Custom"
		end,
		function()
			return definition.relativeTolerance > 0
		end,
		function()
			local s = controller.session
			return {
				owner = if s then Draft.owner(s) else preferenceOwner,
				epoch = if s then s.epoch else 0,
				revision = if s then s.revision else 0,
				keyId = definition.id,
			}
		end,
		{
			definition = function()
				return originalDefinition
			end,
			mode = function()
				return preferences.fitModes[definition.id] or "Normal"
			end,
			choose = function(mode)
				return setAccuracy(mode)
			end,
			counts = function(): { [string]: number }?
				local s = controller.session
				if not s then
					return nil
				end
				local cache = p499.fitCountCache
				if cache and cache.session == s and cache.revision == s.revision then
					return cache.counts
				end
				local Compiler = require(script.Parent.Shared.compile.BackendCompiler)
				local result: { [string]: number } = {}
				for _, mode in { "Loose", "Normal", "Precise" } do
					local absolute, relative = FitAccuracy.resolve(originalDefinition, mode, nil)
					local policy = table.clone(s.definition)
					policy.absoluteTolerance, policy.relativeTolerance =
						absolute :: number, relative :: number
					local ok, artifact = pcall(
						Compiler.compile,
						s.document,
						policy,
						policy.backends[1] or "Unsupported",
						s.revision
					)
					if not ok or not artifact or not artifact.points then
						p499.fitCountCache = { session = s, revision = s.revision, counts = nil }
						return nil
					end
					result[mode] = #artifact.points
				end
				p499.fitCountCache = { session = s, revision = s.revision, counts = result }
				return result
			end,
			artifact = function()
				local s = controller.session
				local artifact = if s then s.compiled else nil
				return if s
						and artifact
						and artifact.revision == s.revision
						and not artifact.provisional
					then artifact
					else nil
			end,
		},
		view.root,
		{
			read = function()
				return preferenceStore:readShortcuts(preferences)
			end,
			write = function(name, expected, desired, guard)
				prefHistory.sync()
				local ok, reason = preferenceStore:patchShortcut(preferences, name, expected, desired, guard)
				if ok then
					prefHistory.record("Shortcut")
				end
				return ok, reason
			end,
			transaction = function(expected, desired, guard)
				prefHistory.sync()
				local ok, reason =
					preferenceStore:patchBindings(preferences, "shortcuts", expected, desired, guard)
				if ok then
					prefHistory.record("Shortcuts")
				end
				return ok, reason
			end,
		},
		{
			read = function()
				local label, button = runtimeController:label()
				local state = runtimeController:displayStatus()
				return label,
					button,
					if runtimeController.review then runtimeController.diff else runtimeController.message,
					state ~= "Current"
						and state ~= "Newer"
						and (state ~= "Conflict" or runtimeController.conflict ~= nil),
					runtimeController:canRemove(),
					runtimeController:card()
			end,
			auto = function()
				return preferences.autoGameScript, autoScript.reason()
			end,
			toggleAuto = function()
				local previous = preferences.autoGameScript
				preferences.autoGameScript = not previous
				if savePreferences("Auto game script") then
					autoScript.set(preferences.autoGameScript)
				else
					preferences.autoGameScript = previous
				end
				renderPending = true
			end,
			remove = function()
				return runtimeController:remove()
			end,
			activate = function()
				if runtimeController.conflict then
					Selection:Set({ runtimeController.conflict })
				else
					runtimeController:activate()
				end
			end,
		},
		uiHistory.record
	)
	settings.onLayoutRequested(function()
		renderPending = true
	end)
	local panelHost: GuiBase2d = panelRoot
	local narrowPanel = NarrowPanel.new(
		panelHost,
		settings.frame,
		function()
			return PopupScale.factor(input.root)
		end,
		scope,
		function()
			input:finish(true)
		end,
		function()
			renderPending = true
			PanelScale.invalidate()
		end
	)
	local function propertyLabels()
		if panelUi.smallLayout then
			local width = PanelScale.logicalSize(panelRoot).X
			local pitch = math.max(1, math.min(27, math.floor((width - 43) / 4)))
			panelUi.tabHeight = 32
			panelUi.grid.FillDirectionMaxCells = 4
			panelUi.grid.CellSize, panelUi.grid.CellPadding =
				UDim2.fromOffset(pitch - 1, 26), UDim2.fromOffset(1, 0)
			panelUi.padding.PaddingTop, panelUi.padding.PaddingBottom = UDim.new(0, 3), UDim.new()
			for _, def in Definitions.product do
				local button, icon = panelUi.buttons[def.id], panelUi.icons[def.id]
				button.LayoutOrder = table.find(preferences.propertyOrder, def.property) or 0
				button.Text, icon.Visible = "", true
				button:SetAttribute("PFXCompactHint", true)
				Icons.color(icon, button.TextColor3)
			end
			return
		end
		local width = math.max(1, PanelScale.logicalSize(panelHost).X - preferences.railWidth)
		local iconsOnly = width / #Definitions.product - 2 < panelUi.labelWidth + 12
		local columns = if iconsOnly
			then math.min(#Definitions.product, math.max(1, math.floor((width + 2) / 34)))
			else #Definitions.product
		local rows = math.ceil(#Definitions.product / columns)
		panelUi.tabHeight = if iconsOnly then rows * 24 + (rows - 1) * 2 + 8 else 32
		panelUi.grid.FillDirectionMaxCells = columns
		panelUi.grid.CellSize = if iconsOnly
			then UDim2.fromOffset(32, 24)
			else UDim2.new(1 / #Definitions.product, -2, 0, 30)
		panelUi.grid.CellPadding = UDim2.fromOffset(2, if iconsOnly then 2 else 0)
		panelUi.padding.PaddingTop, panelUi.padding.PaddingBottom =
			UDim.new(0, if iconsOnly then 4 else 0), UDim.new(0, if iconsOnly then 4 else 0)
		for _, def in Definitions.product do
			local button, icon = panelUi.buttons[def.id], panelUi.icons[def.id]
			button.LayoutOrder = table.find(preferences.propertyOrder, def.property) or 0
			button.Text = if iconsOnly then "" else def.property
			icon.Visible = iconsOnly
			button:SetAttribute("PFXCompactHint", iconsOnly)
			Icons.color(icon, button.TextColor3)
		end
	end
	scope:track(panelHost:GetPropertyChangedSignal("AbsoluteSize"):Connect(propertyLabels))
	propertyLabels()
	settings.examples.setTextureSource(function()
		if lifeStrip.textureState() ~= "Loaded" then
			return nil
		end
		for _, cell in lifeStrip.cells do
			if cell.image.IsLoaded then
				return cell.image
			end
		end
		return nil
	end)
	view.hint(settings.sizing.handles.Move, "Drag to move Settings")
	scope:track(settings.frame:GetPropertyChangedSignal("Visible"):Connect(function()
		renderPending = true
	end))
	local snap = SnapPopover.new(view.root, view.tools[3], input, scope, preferences.snapStep, function(step)
		preferences.snapStep = step
		graph.snapStep = step
	end, function(step)
		preferences.snapStep = step
		graph.snapStep = step
		savePreferences("Snap step")
	end, function()
		return preferences.snapStep
	end)
	local menu = KeyMenu.new(view.root, scope, function(name)
		dispatch(name)
	end, preferences.shortcuts)
	local shapeBar = ShapeBar.new(view.shapeBar, scope, function(name)
		dispatch(name)
	end, view.hint)
	local openedContext: { Instance }? = nil
	local function openEditor()
		openedContext = Selection:Get()
		setOpen(true)
	end
	local launcherRoot, launcherButton, launcherCard =
		Launcher.new(uiHost, scope, openEditor, view.hint, Identity.selectionHint)
	local launcherInput = input
	local function closeOverlays(
		cancelPicker: boolean?,
		releaseCurveImages: boolean?,
		settingsWindow: "Preserve"?,
		keepGroupDifferences: boolean?
	)
		Confirm.get(input).finish(false)
		if textureEditor then
			textureEditor.closeChannelMenu()
		end
		if panelUi.smallModules then
			panelUi.smallModules.close()
		end
		if groupEdit.chrome and not keepGroupDifferences then
			groupEdit.chrome.popup.close()
		end
		actionNotice.clear()
		panelNotice.clear()
		clearScriptToast()
		if railResize then
			railResize.closeMore()
		end
		if quick and not quick.applyingChoice() then
			quick.close()
		end
		view.overflow.close()
		templateEpoch += 1
		if selectEmitters then
			selectEmitters.close()
		end
		if curveRow then
			curveRow.close(releaseCurveImages == true)
		end
		if launcherCreation then
			launcherCreation.close()
		end
		if creation then
			creation.close()
		end
		if colorContext.gradient then
			colorContext.gradient.closePicker(cancelPicker ~= false, true)
		end
		if spawnEditor then
			spawnEditor.closePopovers()
		end
		snap.close()
		if pathsPopup then
			pathsPopup.close(false)
		end
		if settingsWindow ~= "Preserve" then
			settings.close()
		end
		menu.close()
		view.hints.hide()
	end
	openSettings = function(): boolean
		if cleaned or not preferences.panelOpen then
			return false
		end
		templateEpoch += 1
		if colorContext.gradient and colorContext.gradient.picker.frame.Visible then
			return false
		end
		input:finish(false)
		if not settleCurves() or (module == "Emitter" and spawnEditor and not spawnEditor.settle()) then
			return false
		end
		local focused = game:GetService("UserInputService"):GetFocusedTextBox()
		if focused and overlays.Parent and focused:IsDescendantOf(overlays.Parent) then
			focused:ReleaseFocus(false)
		end
		closeOverlays()
		settings.frame:SetAttribute("Module", module)
		settings.frame:SetAttribute("Property", definition.property)
		settings.frame:SetAttribute("EditorKind", definition.valueEditor)
		settings.open()
		if inputRouter then
			inputRouter.synchronize()
		end
		return true
	end
	local function saveView()
		local s = controller.session
		if s and not s.deleted then
			s:settle()
			cachedViews[definition.id] = {
				bounds = table.clone(graph.bounds),
				selection = table.clone(s.selection),
				active = s.activeId,
				document = Sources.copyDocument(s.document),
				expected = s.expected,
			}
		end
	end
	local function attachSession(picking: boolean?)
		local s = controller.session
		local cached = if controller.target == cachedTarget then cachedViews[definition.id] else nil
		if
			s
			and cached
			and Store.sameNative(s.expected.native, cached.expected.native)
			and s.expected.metadata == cached.expected.metadata
		then
			s.document = Sources.copyDocument(cached.document)
			s.selection = table.clone(cached.selection)
			s.activeId = cached.active
			if s.initial then
				s.initial.doc = Sources.copyDocument(s.document)
			end
		end
		-- Picking another emitter always fits its curve (the old AutoFit setting
		-- is retired; its stored value is preserved but ignored). graph.autoFit
		-- stays as an internal switch for tests that need a fixed view.
		local restored = if s
				and cached
				and Store.sameNative(s.expected.native, cached.expected.native)
				and (picking == false or not graph.autoFit)
			then cached.bounds
			else nil
		graph:setSession(s, picking ~= false, restored)
	end
	colorContext.setDefinition = function(nextDefinition: Types.PropertyDefinition)
		originalDefinition = nextDefinition
		definition = table.clone(nextDefinition)
		definition.keepInRange = if definition.valueType == "Scalar"
				and definition.id ~= Definitions.Brightness.id
			then preferences.keepInRange
			else nil
		resolveAccuracy()
		controller.definition = definition
	end
	groupEdit.primaryMember = function()
		local members, first = groupEdit.order.members(), groupEdit.order.first()
		if first and not GroupAuthoring.blocked(first) then
			return first
		end
		for _, member in members do
			if not GroupAuthoring.blocked(member) then
				return member
			end
		end
		return nil
	end
	groupEdit.clear = function()
		groupEdit.open = false
		groupEdit.gesture, groupEdit.previewRows = false, nil
		groupEdit.roster, groupEdit.models, groupEdit.targets = nil, nil, nil
		if groupEdit.chrome then
			groupEdit.chrome.hide()
		end
		groupEdit.cache = nil
		groupEdit.flushPending = false
		if groupEdit.unwatch then
			groupEdit.unwatch()
			groupEdit.unwatch = nil
		end
		if groupEdit.refreshJob then
			task.cancel(groupEdit.refreshJob)
			groupEdit.refreshJob = nil
		end
	end
	groupEdit.inspectSpawn = function(member)
		local config, key, reason, details, controlled = spawnBinding:groupInfo(member.emitter)
		member.native, member.blocked, member.details = key, reason, details
		member.burstCount = if config then #config.bursts else 0
		member.streamCount = if config and config.stream
			then 1 + (if config.moreStreams then #config.moreStreams else 0)
			else 0
		member.controlled = controlled
	end
	groupEdit.prepare = function(name, requested)
		local members, anchor = groupEdit.order.members(), requested or groupEdit.order.first()
		local key = if name == "Curves" then definition.id else name
		local cache = groupEdit.cache
		if cache and not groupEdit.flushPending and cache.members == members and cache.anchor == anchor then
			return cache.reports[key]
		end
		return GroupAuthoring.describe(
			members,
			anchor,
			if name == "Curves" then definition else nil,
			if name == "Texture"
				then GroupAuthoring.inspectTexture
				elseif name == "Emitter" then groupEdit.inspectSpawn
				else nil
		)
	end
	groupEdit.refresh = function(rewire, prepared)
		local members, anchor = groupEdit.order.members(), groupEdit.order.first()
		local active = if module == "Curves" then definition.id else module
		local cache = groupEdit.cache
		local flush = groupEdit.flushPending
		groupEdit.flushPending = false
		local rebuild = rewire or not cache or (flush and cache.rebuild)
		-- A changed member list or anchor reuses every unchanged description and observer.
		local reshaped = not rebuild and (cache.members ~= members or cache.anchor ~= anchor)
		if not rebuild and not reshaped and not flush then
			groupEdit.roster = cache.reports[active]
			return groupEdit.roster.target
		end
		local started = os.clock()
		if reshaped then
			local present: { [ParticleEmitter]: boolean } = {}
			for _, member in members do
				present[member] = true
				if not cache.present[member] then
					cache.watcher.add(member)
				end
			end
			for member in cache.present do
				if not present[member] then
					cache.watcher.remove(member)
				end
			end
			cache.present, cache.members, cache.anchor = present, members, anchor
		end
		if rebuild then
			if groupEdit.unwatch then
				groupEdit.unwatch()
			end
			cache = {
				members = members,
				anchor = anchor,
				reports = {},
				dirty = {},
				present = {},
			}
			for _, member in members do
				cache.present[member] = true
			end
			groupEdit.cache = cache
			local watcher = GroupAuthoring.watcher("All", function(id, member)
				if cache ~= groupEdit.cache or not groupEdit.open then
					return
				end
				if id and member then
					local pending = cache.dirty[id]
					if not pending then
						pending = {}
						cache.dirty[id] = pending
					end
					pending[member] = true
				else
					cache.rebuild = true
				end
				if groupEdit.refreshJob or groupEdit.gesture then
					return
				end
				groupEdit.refreshJob = task.delay(0.075, function()
					groupEdit.refreshJob = nil
					if not cleaned and groupEdit.open and not groupEdit.gesture then
						groupEdit.flushPending = true
						applySelection()
					end
				end)
			end)
			for _, member in members do
				watcher.add(member)
			end
			cache.watcher = watcher
			groupEdit.unwatch = watcher.stop
		end
		local function report(
			id: string,
			property: Types.PropertyDefinition?,
			inspect: ((GroupAuthoring.Member) -> ())?
		)
			local previous, dirty = cache.reports[id], cache.dirty[id]
			if not previous or dirty or reshaped then
				local current = if id == active and prepared
					then prepared
					else GroupAuthoring.describe(members, anchor, property, inspect, previous, dirty)
				groupEdit.metrics.reads[id] = (groupEdit.metrics.reads[id] or 0) + current.reads
				cache.reports[id] = current
			end
		end
		for _, property in Definitions.product do
			report(property.id, property)
		end
		report(Definitions.Brightness.id, Definitions.Brightness)
		report(GroupAuthoring.lightingKey, nil, function(member)
			local emitter = member.emitter
			local influence = string.format("%.12g", emitter.LightInfluence)
			local emission = string.format("%.12g", emitter.LightEmission)
			member.details = { LightInfluence = influence, LightEmission = emission }
			member.native = influence .. "|" .. emission
		end)
		report("Texture", nil, GroupAuthoring.inspectTexture)
		report("Emitter", nil, groupEdit.inspectSpawn)
		local snapshot = table.clone(cache.reports)
		groupEdit.models = {
			Curves = GroupDifferences.compute("Curves", snapshot),
			Emitter = GroupDifferences.compute("Emitter", snapshot),
			Texture = GroupDifferences.compute("Texture", snapshot),
		}
		table.clear(cache.dirty)
		groupEdit.roster = cache.reports[active]
		groupEdit.metrics.updates += 1
		groupEdit.metrics.elapsedMs = (os.clock() - started) * 1000
		return groupEdit.roster.target
	end
	groupEdit.current = function()
		return groupEdit.open
			and not cleaned
			and widget.Enabled
			and (groupEdit.gesture or SelectionEmitters.same(groupSelection.roots, Selection:Get()))
	end
	groupEdit.preview = function(member)
		-- A gesture may update a running layer, never start an idle neighbor.
		if not spawnPreview:loopingMember(member) or not isolation.allows(member) then
			return false
		end
		local picked = groupEdit.previewRows
		return not picked or next(picked) == nil or picked[member] == true
	end
	groupEdit.started = function()
		groupEdit.gesture = true
		local picked = {}
		for _, member in groupCard.list.selection() do
			picked[member] = true
		end
		groupEdit.previewRows = picked
	end
	groupEdit.released = function()
		groupEdit.gesture = false
		groupEdit.previewRows = nil
		task.defer(function()
			if not cleaned and groupEdit.open then
				groupEdit.flushPending = true
				applySelection()
			end
		end)
	end
	groupEdit.wrap = function(
		instance: ParticleEmitter,
		property: Types.PropertyDefinition,
		binding: Session.PropertyBinding
	): (Session.PropertyBinding, Session.History?)
		if module ~= "Curves" then
			local viewing = table.clone(binding)
			viewing.writable = function()
				return false
			end
			return viewing, nil
		end
		return GroupAuthoring.curveBinding(instance, binding, property, {
			current = groupEdit.current,
			capture = function()
				return GroupAuthoring.describe(groupEdit.order.members(), groupEdit.order.first(), property)
			end,
			preview = groupEdit.preview,
			started = groupEdit.started,
			released = groupEdit.released,
		})
	end
	local selectionSessions = SelectionSessionCoordinator.new({
		target = controller,
		spawn = spawnBinding,
		prepare = function()
			Draft.finishNumbers(physicalHost)
			wheel.finish(false)
			input:finish(true)
			if spawnEditor then
				spawnEditor.cancelDrafts()
			end
		end,
		apply = function(instance, picking)
			if paths then
				paths.invalidate()
			end
			if textureEditor then
				textureEditor.setContext(instance, module == "Texture" and widget.Enabled and not compact)
			end
			actionMessage = ""
			closeOverlays()
			bindTextureRecent(instance)
			if instance == cachedTarget then
				saveView()
			else
				cachedViews = {}
				cachedTarget = instance
			end
			if
				picking
				and not groupEdit.open
				and (definition.id == Definitions.Color.id or definition.id == Definitions.Brightness.id)
			then
				colorContext.setDefinition(
					if ColorLighting.mode(instance) == "Brightness"
						then Definitions.Brightness
						else Definitions.Color
				)
				colorContext.updatePresentation()
			end
			controller:bind(instance, if groupEdit.open then groupEdit.wrap else nil)
			attachSession(picking)
			pendingFit, pendingNormalize, pendingRefit = false, false, false
			render()
		end,
	})
	local bind = selectionSessions.bind
	local function ensureEditor(name: string)
		if name == "Texture" then
			if not textureEditor then
				local recentRecording = "PrometheusFX.TextureRecent"
				local recentUndo = require(script.Parent.studio.GradientHistory).new(
					pluginInstance,
					function() end,
					nil,
					{
						recording = recentRecording,
						folder = "Prometheus FX Recent Undo",
						subject = "Recent",
						record = uiHistory.record,
					}
				)
				scope:addCleanup(recentUndo.close)
				uiHistory.guardNative(recentRecording, recentUndo.prepareSetting)
				textureEditor = TextureView.new(
					uiHost,
					scope,
					input,
					view.hint,
					openSettings,
					nil,
					nil,
					textureRecent,
					function()
						return { preferences.shortcuts.FitAll, preferences.shortcuts.FitSelection }
					end,
					{
						record = recentUndo.changeSetting,
						notice = function(message, changed)
							actionNotice.show(
								message,
								changed,
								input:position(overlays) + Vector2.new(0, 16),
								nil,
								true
							)
						end,
					},
					function()
						local roots = table.clone(groupSelection.roots)
						local epoch = groupSelection.epoch
						local editing = groupEdit.open
						return function()
							return groupSelection.epoch == epoch
								and (if editing then groupEdit.open and module == "Texture" else not groupMode)
								and SelectionEmitters.same(roots, Selection:Get())
						end
					end,
					function()
						if not groupEdit.open or module ~= "Texture" or not groupEdit.roster then
							return nil, nil
						end
						local members = {}
						for _, entry in groupEdit.roster.eligible do
							table.insert(members, entry.emitter)
						end
						return members,
							function(instance)
								return instance:IsA("ParticleEmitter")
									and GroupAuthoring.blocked(instance) == nil
							end
					end,
					{
						sync = function()
							return preferences.flipbookSync
						end,
						memory = require(script.Parent.studio.TextureGridMemory).new(pluginInstance),
						record = uiHistory.record,
						quickTarget = function(): TextureView.QuickTarget?
							if cleaned or not widget.Enabled or compact or RunService:IsRunning() then
								return nil
							end
							local roots = Selection:Get()
							local roster = if groupEdit.open
									and not groupSelection.pending
									and SelectionEmitters.same(groupSelection.roots, roots)
								then groupEdit.roster
								else nil
							local target = if roster then roster.primary else explorerSelection.target(roots)
							if not target or not target:IsA("ParticleEmitter") then
								return nil
							end
							local members: { Instance }? = nil
							if roster then
								local eligible: { Instance } = {}
								for _, entry in roster.eligible do
									table.insert(eligible, entry.emitter)
								end
								members = eligible
							end
							local parent = target.Parent
							return {
								target = target,
								members = members,
								allowed = function(member)
									return member:IsA("ParticleEmitter")
										and GroupAuthoring.blocked(member) == nil
								end,
								current = function()
									return not cleaned
										and target.Parent == parent
										and not RunService:IsRunning()
										and SelectionEmitters.same(roots, Selection:Get())
										and (not roster or groupEdit.roster == roster)
								end,
							}
						end,
						quickOpen = function(target)
							if target and controller.target ~= target then
								refreshSelection()
							end
							if target and controller.target ~= target then
								return false
							end
							return module == "Texture" or switchModule("Texture")
						end,
					},
					require(script.Parent.studio.TextureGalleryStorage).new(pluginInstance),
					acknowledgeTextureRecent
				)
				textureEditor.controller.preview.setLabelVisible(preferences.textureCopyLabel)
				textureEditor.root.Position = UDim2.fromOffset(preferences.railWidth, 0)
				textureEditor.root.Size = UDim2.new(1, -preferences.railWidth, 1, 0)
				modules.Texture = {
					root = textureEditor.root,
					render = function()
						textureEditor.render(controller.target)
					end,
					typing = function()
						local flipbook = textureEditor.flipbook
						return textureEditor.source:IsFocused() or (flipbook ~= nil and flipbook.typing())
					end,
					fit = textureEditor.fit,
				}
			end
		end
		if name == "Emitter" and not spawnEditor then
			spawnEditor = SpawnView.new(uiHost, scope, input, spawnBinding, {
				inGameGeometry = {
					requested = function()
						return Vector2.new(preferences.inGameWidth, preferences.inGameHeight)
					end,
					position = function()
						return Vector2.new(preferences.inGameX, preferences.inGameY)
					end,
					save = function(size, pos)
						preferences.inGameWidth, preferences.inGameHeight = size.X, size.Y
						preferences.inGameX, preferences.inGameY = pos.X, pos.Y
						savePreferences("In-game window")
					end,
					reset = function()
						preferences.inGameWidth, preferences.inGameHeight = 0, 0
						preferences.inGameX, preferences.inGameY = -1, -1
						savePreferences("Reset in-game window")
					end,
				},
				light = function()
					return theme.mode() == "Light"
				end,
				hint = view.hint,
				requestRender = function()
					renderPending = true
				end,
				play = function(group)
					spawnPreview:setEditFocused(true)
					updatePreview(0)
					if groupEdit.open then
						spawnPreview:emitExplicit(transport.groupRoots(), "Panel", "Selection")
					else
						spawnPreview:playExplicit(group)
					end
				end,
				stop = function(_clear)
					stopPreview()
				end,
				live = transport.currentLoop,
				setLive = function(value)
					updatePreview(0)
					transport.setCurrentLoop(value)
					renderPending = true
				end,
				replaying = transport.currentLoop,
				toggleReplay = function()
					updatePreview(0)
					transport.setCurrentLoop(not transport.currentLoop())
					renderPending = true
				end,
				layout = function()
					return preferences.emitterLayout
				end,
				timeline = function()
					return preferences.emitterTimeline
				end,
				settings = openSettings,
				timer = function()
					local info = spawnPreview:snapshot()
					if spawnPreview.observation.target ~= spawnBinding.target then
						return preferences.effectTimer, 0, "Before", false
					end
					return preferences.effectTimer, info.elapsed, info.state, info.scheduleRunning
				end,
				canPreview = canPreview,
				playing = function()
					local handle = spawnPreview:handleFor(spawnBinding.target, groupMode)
					return handle ~= nil and handle:isPlaying()
				end,
				emitting = function()
					local handle = spawnPreview:handleFor(spawnBinding.target, groupMode)
					return handle ~= nil and not handle.emissionFinished.fired
				end,
				canStop = function()
					return spawnPreview:canStop()
				end,
				placeCopy = function()
					if groupEdit.open then
						return
					end
					local target = spawnBinding.target
					if not target or not settleCurves() then
						return
					end
					local result = copies.place(target, workspace.InsertPoint)
					if result.ok and result.emitter then
						Selection:Set({ result.emitter })
						bind(result.emitter)
					end
					spawnBinding.message = result.message
					renderPending = true
				end,
				runtime = function()
					return runtimeController:label()
				end,
				autoAdded = autoScript.added,
				runtimeState = function()
					return runtimeController:displayStatus()
				end,
				revealConflict = function()
					local blocking = runtimeController.conflict
					if blocking and blocking.Parent then
						Selection:Set({ blocking })
					end
				end,
				review = function()
					return runtimeController.review, runtimeController.diff, runtimeController.message
				end,
				install = function()
					runtimeController:activate()
					spawnBinding.message = runtimeController.message
					if runtimeController.review then
						spawnEditor.showReview()
					end
					renderPending = true
				end,
				grouped = function()
					return groupEdit.open
				end,
				groupAutoPlayDiffers = function()
					local report = groupEdit.models and groupEdit.models.Emitter
					for _, row in if report then report.rows else {} do
						if row.key == "AutoPlay" then
							return true
						end
					end
					return false
				end,
				code = function()
					return runtimeController:gameCode(spawnBinding.target)
				end,
				import = function()
					if not groupEdit.open then
						spawnBinding:importLegacy(spawnBinding.importDraft ~= nil)
					end
				end,
				importHint = function()
					return if groupEdit.open then "Select one emitter" else spawnBinding:importHint()
				end,
			})
			modules.Emitter =
				{ root = spawnEditor.root, render = spawnEditor.render, typing = spawnEditor.typing }
		end
	end
	local function ensureColor()
		if not colorContext.gradient then
			colorContext.gradient = ColorView.new(
				view.graphParent,
				view.root,
				input,
				scope,
				pluginInstance,
				getSession,
				perform,
				function()
					return graph.crossing
				end,
				function()
					return if graph:snapping() then graph.snapStep else nil
				end,
				view.hint,
				p499.undoableSavedColors(SavedColorStore.new(pluginInstance, preferences, preferenceStore)),
				ShelfLayoutStore.new(pluginInstance, preferences, preferenceStore, uiHistory.record),
				{
					read = function()
						return preferences.colorRamp
					end,
					write = function(size, expected)
						local ok, problem =
							p499.recordProportion("Color gradient size", "colorRamp", expected, size)
						if not ok then
							actionMessage = problem or "Gradient size could not be saved"
							renderPending = true
						end
					end,
				},
				pickerRectangle(preferences, savePreferences),
				theme.accentColor
			)
		end
	end
	switchModule = function(name, remember, keepGroupDifferences, requested)
		if name ~= "Curves" and name ~= "Texture" and name ~= "Emitter" then
			return false
		end
		if
			not settlement.all(module == "Emitter", if module == "Emitter" then "Commit" else "CancelInput")
		then
			return false
		end
		local before = module
		if
			requested
			and (
				not groupMode
				or groupEdit.open
				or groupEdit.gesture
				or groupSelection.pending
				or #groupEdit.order.members() < 2
				or not table.find(groupEdit.order.members(), requested)
				or not SelectionEmitters.same(groupSelection.roots, Selection:Get())
				or GroupAuthoring.blocked(requested)
			)
		then
			return false
		end
		local function publishModule()
			if textureEditor and name ~= "Texture" then
				textureEditor.deactivate()
			end
			graph:stopFeedback()
			if name ~= "Curves" then
				graph:cancelGeometry()
			end
			closeOverlays(nil, name ~= "Curves", nil, keepGroupDifferences)
			module = name
			if panelUi.bodyScroll and name ~= before then
				panelUi.bodyScroll.reset()
			end
		end
		if
			groupMode
			and #groupEdit.order.members() > 1
			and not groupSelection.pending
			and (not groupEdit.open or name ~= before)
		then
			local roster = groupEdit.prepare(name, requested)
			if requested and roster.target ~= requested then
				return false
			end
			if
				not bind(roster.target, function()
					if requested then
						groupEdit.order.use(requested)
					end
					publishModule()
					groupEdit.open = true
					groupEdit.refresh(false, roster)
					if not groupEdit.chrome then
						groupEdit.chrome = GroupEditView.new(panelRoot, scope, view.hint, function()
							if settlement.all(true, "Commit") then
								bind(nil, groupEdit.clear)
							end
						end, {
							goTo = function(destination, row)
								groupEdit.goTo(destination, row)
							end,
							match = function(row)
								return groupEdit.match(row)
							end,
						})
					end
				end)
			then
				return false
			end
		else
			publishModule()
		end
		view.root.Visible = not compact and name == "Curves"
		tabs.Visible = not compact and name == "Curves"
		if name == "Texture" then
			shortcuts:release()
		end
		ensureEditor(name)
		for id, entry in modules do
			entry.root.Visible = not compact and id == name
		end
		if modules[name] then
			if inputRouter then
				inputRouter.synchronize(modules[name].root)
			end
		end
		render()
		if remember and name ~= before and not groupEdit.open then
			uiHistory.record("Switch to " .. name, function()
				return switchModule(before)
			end, function()
				return switchModule(name)
			end, function()
				return not groupMode and not groupEdit.open
			end)
		end
		return true
	end
	colorContext.updatePresentation = function()
		local gradient = definition.id == Definitions.Color.id
		local brightness = definition.id == Definitions.Brightness.id
		if (gradient or brightness) and not colorContext.view then
			colorContext.view = BrightnessView.new(
				view,
				graph,
				scope,
				input,
				colorContext.choose,
				colorContext.change,
				colorContext.beginEmission,
				preferences
			)
		end
		view.root:SetAttribute("ColorGradient", gradient)
		view.root:SetAttribute("ColorBrightness", brightness)
		if gradient then
			ensureColor()
		end
		graph.root.Visible = not gradient
		local inspectorFrame = view.fields[1].box.Parent :: Frame
		inspectorFrame.Visible = not gradient
		if colorContext.gradient then
			colorContext.gradient.setVisible(gradient)
		end
		for _, button in view.templates do
			button.Visible = not gradient
		end
		view.tools[1].Visible = not gradient
		view.tools[2].Visible = not gradient
	end
	colorContext.choose = function(mode: string): boolean
		local target = controller.target
		if
			not target
			or not target:IsA("ParticleEmitter")
			or not settleCurves()
			or controller.target ~= target
		then
			return false
		end
		local shown = if definition.id == Definitions.Brightness.id then "Brightness" else "Gradient"
		if ColorLighting.mode(target) ~= mode or shown ~= mode then
			if ChangeHistoryService:IsRecordingInProgress() or not ColorLighting.selectMode(target, mode) then
				return false
			end
			switchProperty(Definitions.Color)
		end
		return true
	end
	colorContext.change = function(property: string, value: number): boolean
		local model, session = controller.colorLighting, controller.session
		if
			not model
			or not session
			or session.definition.id ~= Definitions.Brightness.id
			or not settleCurves(property == "LightEmission")
			or controller.session ~= session
		then
			return false
		end
		local ok, problem
		if groupEdit.open then
			local roster = GroupAuthoring.lightingRoster(groupEdit.order.members(), groupEdit.order.first())
			ok, problem = GroupAuthoring.applyLighting(roster, property, value, groupEdit.current)
			groupEdit.flushPending = true
			applySelection()
		else
			ok, problem = model.lighting(property, value)
		end
		if controller.session then
			controller.session:observe()
			if not ok or problem then
				controller.session.message = problem or "Could not change lighting"
				controller.session:emit()
			end
		end
		render()
		return ok
	end
	colorContext.beginEmission = function(): ColorLighting.EmissionGesture?
		local model, session = controller.colorLighting, controller.session
		if
			not model
			or not session
			or session.definition.id ~= Definitions.Brightness.id
			or not settleCurves(true)
			or controller.session ~= session
		then
			return nil
		end
		if groupEdit.open then
			local roster = GroupAuthoring.lightingRoster(groupEdit.order.members(), groupEdit.order.first())
			local grouped = GroupAuthoring.beginEmission(
				roster,
				groupEdit.current,
				groupEdit.preview,
				function(ok, problem)
					groupEdit.released()
					if not ok then
						actionMessage = problem or "Could not apply Light emission"
						renderPending = true
					end
				end
			)
			if grouped then
				groupEdit.started()
			end
			return grouped
		end
		local gesture = model.beginEmission()
		if not gesture then
			return nil
		end
		return {
			move = gesture.move,
			finish = function(cancel)
				gesture.finish(cancel)
				if not cleaned and controller.session == session then
					session:observe()
					renderPending = true
				end
			end,
		}
	end
	switchProperty = function(nextDefinition, exactColorView, keepGroupDifferences)
		if not settlement.all(module == "Emitter", "CancelCurve") then
			return
		end
		closeOverlays(nil, nil, nil, keepGroupDifferences)
		saveView()
		local target = controller.target
		if
			not exactColorView
			and nextDefinition.id == Definitions.Color.id
			and ColorLighting.mode(target) == "Brightness"
		then
			nextDefinition = Definitions.Brightness
		end
		colorContext.setDefinition(nextDefinition)
		if groupEdit.open then
			target = groupEdit.refresh(false)
		end
		controller:bind(target, if groupEdit.open then groupEdit.wrap else nil)
		attachSession(false)
		colorContext.updatePresentation()
		local tab = if definition.id == Definitions.Brightness.id then Definitions.Color.id else definition.id
		for id, button in panelUi.buttons do
			Gui.paint(
				button,
				"BackgroundColor3",
				if id == tab
					then Gui.tint("selection", require(script.Parent.ui.DesignTokens).colors.selFill)
					else Gui.tint("panel", Gui.colors.panel)
			)
		end
		switchModule("Curves", nil, keepGroupDifferences)
		if inputRouter then
			inputRouter.synchronize()
		end
		pendingFit = false
		pendingNormalize = false
		render()
	end
	groupEdit.goTo = function(name: string, row: GroupDifferences.Row?)
		if not groupEdit.current() then
			return
		end
		if name ~= module and not switchModule(name) then
			return
		end
		if not row then
			groupEdit.chrome.popup.toggle()
			return
		end
		local tab = row.target
		if name == "Curves" then
			if tab == "LightInfluence" or tab == "LightEmission" then
				tab = Definitions.Brightness.id
			end
			local property = GroupEditTargets.definition(tab)
			if property and property.id ~= definition.id then
				switchProperty(property, true)
			end
		elseif name == "Emitter" then
			local index = tonumber(string.match(row.target, "^Burst(%d+)%."))
			local streamIndex = tonumber(string.match(row.target, "^Stream(%d+)%."))
			local track: (string | number)? = if string.match(row.target, "^Stream%.")
				then "stream"
				elseif streamIndex then (if streamIndex == 1
					then "stream"
					else "stream" .. tostring(streamIndex))
				else index
			if track and spawnBinding:trackId(track) then
				spawnBinding:selectTrack(track, true)
				render()
			end
		end
		local members = groupEdit.order.members()
		task.defer(function()
			RunService.Heartbeat:Wait()
			if
				cleaned
				or not groupEdit.current()
				or module ~= name
				or groupEdit.order.members() ~= members
			then
				return
			end
			local field = groupEdit.targets and groupEdit.targets[row.target]
			local target = if field
				then field.focus
				else if name == "Curves"
					then panelUi.buttons[if tab == Definitions.Brightness.id
						then Definitions.Color.id
						else tab]
					else nil
			if target and target:IsDescendantOf(panelRoot) then
				GroupEditView.reveal(target)
			end
		end)
	end
	groupEdit.match = function(row: GroupDifferences.Row): boolean
		local spec = row.match
		if not spec or not groupEdit.current() or not settleCurves() then
			return false
		end
		local label = "Match starred " .. row.label
		local applied = false
		if module == "Emitter" and spawnEditor and spawnEditor.settle() then
			applied = spawnBinding:matchStarred(spec.kind, spec.field, spec.index, label)
		elseif spec.kind == "Texture" and textureEditor then
			applied = textureEditor.matchStarred(spec.field, label)
		elseif spec.kind == "Lighting" and spec.field then
			local roster = GroupAuthoring.lightingRoster(groupEdit.order.members(), groupEdit.order.first())
			local target = roster.target
			if target then
				local value = if spec.field == "LightEmission"
					then target.LightEmission
					else target.LightInfluence
				applied = GroupAuthoring.applyLighting(roster, spec.field, value, groupEdit.current, label)
			end
		elseif spec.kind == "Curve" and spec.field then
			local property = GroupEditTargets.definition(spec.field)
			if property and definition.id ~= property.id then
				switchProperty(property, true, true)
			end
			local session = controller.session
			if session and session.definition.id == spec.field and not session.operation then
				local ok, result = pcall(function(): boolean
					if
						not session:command({
							kind = "Replace",
							preset = session:view(),
							historyLabel = label,
						})
					then
						return false
					end
					local operation = session.operation
					if not operation then
						return false
					end
					session:commit()
					session:settle()
					local outcome = session.lastResult
					return outcome ~= nil and outcome.token == operation.token and outcome.status == "Applied"
				end)
				applied = ok and result == true
				if not applied and session.operation then
					session:cancel()
				end
				if not ok then
					error(result, 0)
				end
			end
		end
		if applied then
			if groupEdit.cache then
				groupEdit.cache.rebuild = true
			end
			groupEdit.flushPending = true
			applySelection()
		end
		return applied
	end
	setOpen = function(open: boolean, collapsed: boolean?)
		if not open or collapsed then
			Draft.finishNumbers(physicalHost)
		end
		if cleaned then
			return
		end
		if not open or collapsed == true then
			wheel.finish(false)
		end
		if (open or collapsed ~= true) and preferences.panelOpen ~= open then
			preferences.panelOpen = open
			savePreferences()
		end
		closeOverlays(nil, not open or collapsed == true)
		compact = collapsed == true
		if not open or compact then
			lifeStrip.setActive(false)
			if textureEditor then
				textureEditor.deactivate()
			end
			input:finish(true)
			saveView()
			controller:release()
			graph:setSession(nil)
			pendingFit, pendingRefit = false, false
			pendingNormalize = false
			shortcuts:release()
		end
		if open and not compact then
			selectionSessions.resume(
				groupMode,
				groupEdit.open,
				explorerSelection.target(),
				if groupEdit.roster then groupEdit.roster.target else nil
			)
		end
		expectedEnabled = open
		if widget.Enabled ~= open then
			widget.Enabled = open
		end
		updatePreview(0)
		if (not open or compact) and spawnBinding:groupEditing() then
			spawnBinding:finish(true)
		end
		launcherRoot.Visible = open and compact
		if compact then
			soloButton.Parent = launcherCard
			soloButton.Visible = true
			soloButton.AnchorPoint = Vector2.zero
			soloButton.Position = UDim2.new(0.5, 3, 0, 130)
			soloButton.Size = UDim2.new(0.5, -19, 0, 26)
		elseif soloButton.Parent == launcherCard then
			soloButton.Parent = rail
			soloButton.AnchorPoint = Vector2.new(0, 1)
		end
		soloButton.Text = if compact then "" else "S"
		soloIcon.Visible = compact
		soloCaption.Visible = compact
		if inputRouter then
			inputRouter.synchronize(soloButton)
		end
		rail.Visible = not compact and not panelUi.smallLayout
		if paths then
			paths.sync()
		end
		if railResize then
			railResize.layout()
		end
		view.root.Visible = not compact and module == "Curves"
		tabs.Visible = not compact and module == "Curves"
		for id, entry in modules do
			entry.root.Visible = not compact and id == module
		end
		toggle:SetActive(preferences.panelOpen)
		groupSelection:set(Selection:Get(), preferences.panelOpen)
		if not preferences.panelOpen then
			groupMode = false
			groupEdit.clear()
			groupCard.setVisible(false)
		end
		if open then
			render()
		end
	end
	applySelection = function()
		if paths then
			paths.invalidate()
		end
		if cleaned then
			return
		end
		if not preferences.panelOpen then
			return
		end
		if groupEdit.gesture then
			return
		end
		local grouped = groupSelection.result and #groupSelection.result.members > 1
		local wasGroup, wasEditing = groupMode, groupEdit.open
		local roots = groupSelection.roots
		-- The resolver never descends into an explicitly selected emitter. It cannot become a group.
		local singleEmitter = #roots == 1 and roots[1]:IsA("ParticleEmitter")
		-- Attribute writes re-inspect the same roots while retaining their known
		-- roster. Only a new unresolved selection needs the preparing group view;
		-- a transient refresh must not cancel an editor gesture on its own write.
		local unresolved = groupSelection.pending and groupSelection.result == nil
		groupMode = (unresolved and not singleEmitter) or grouped == true
		local selected, nextTarget, verified = explorerSelection.observe(groupMode)
		groupEdit.order.set(selected, verified)
		if groupEdit.open then
			if groupMode and #groupEdit.order.members() > 1 then
				local compareChanged = groupEdit.flushPending
				-- Member or anchor changes are incremental; refresh(true) stays a full rebuild.
				local primary = groupEdit.refresh(false)
				if primary ~= controller.target or (primary and not controller.session) then
					bind(primary)
				elseif compareChanged then
					render()
				else
					renderPending = true
				end
				return
			end
			groupEdit.clear()
		end
		if groupMode then
			if not wasGroup then
				wheel.finish(false)
				input:finish(true)
				for _, field in inspector.fields do
					inspector.cancelDraft(field)
				end
				if spawnEditor then
					spawnEditor.cancelDrafts()
				end
				if colorContext.gradient then
					colorContext.gradient.timeDraft.cancel()
					colorContext.gradient.hexDraft.cancel()
				end
				closeOverlays()
				if textureEditor then
					textureEditor.deactivate()
				end
				graph:cancelGeometry()
				pendingFit, pendingNormalize, pendingRefit = false, false, false
				lifeStrip.setActive(false)
				shortcuts:release()
			end
			-- A successful bind renders the new group from apply. Opening the
			-- panel also renders, even when there was no single session to release.
			local rendered = selectionSessions.releasePreview()
			if grouped and (not widget.Enabled or compact) then
				setOpen(true)
			elseif not rendered then
				render()
			end
			return
		end
		local sameOpened = openedContext ~= nil and #openedContext == #selected
		if openedContext then
			for i, item in selected do
				if openedContext[i] ~= item then
					sameOpened = false
					break
				end
			end
		end
		if not sameOpened or nextTarget then
			openedContext = nil
		end
		if not preferences.panelOpen then
			return
		end
		-- P498 item 1: with Texture open on an emitter, picking a texture-bearing
		-- object in Explorer keeps the emitter and offers that texture in one click.
		local offered = false
		if
			not nextTarget
			and module == "Texture"
			and textureEditor
			and #selected == 1
			and controller.target
			and controller.target:IsDescendantOf(game)
		then
			local source = selected[1]
			local image = TextureDragData.instance(source)
			if image then
				offered = true
				nextTarget = controller.target
				local editor = textureEditor
				editor.controls.offerSource({
					label = source.Name,
					uri = TextureId.uri(image),
					apply = function(): boolean
						return editor.controls.applyId(image)
					end,
				})
			end
		end
		if not offered and textureEditor then
			textureEditor.controls.offerSource(nil)
		end
		local policy = if nextTarget or sameOpened
			then "Full"
			else if #selected == 0 then preferences.emptySelection else preferences.otherSelection
		if not nextTarget and policy == "Hide" then
			local visible = false
			if widget.Enabled ~= visible or not compact then
				setOpen(visible, true)
			end
			return
		end
		if
			not nextTarget
			and (policy == "Full" or policy == "Keep")
			and controller.target
			and controller.target:IsDescendantOf(game)
		then
			nextTarget = controller.target
		end
		if
			wasEditing
			or nextTarget ~= controller.target
			or (nextTarget ~= nil and not controller.session)
		then
			bind(nextTarget)
		end
		if not widget.Enabled or compact then
			setOpen(true)
		end
		if wasGroup then
			render()
		end
	end
	refreshSelection = function(selected: { Instance }?)
		if cleaned then
			return
		end
		spawnPreview:selectionChanged()
		if previewActions then
			previewActions:selectionChanged()
		end
		if not groupSelection:set(selected or Selection:Get(), preferences.panelOpen) then
			applySelection()
		end
	end
	local function refresh()
		wheel.finish(false)
		if groupEdit.open then
			local primary = groupEdit.refresh(true)
			if controller.target ~= primary then
				bind(primary)
			elseif controller.session then
				controller:refresh()
				graph:fit(false)
			end
			return
		end
		input:finish(true)
		if controller.session and controller.session.ending then
			controller.session:settle()
		end
		if
			explorerSelection.target() ~= controller.target
			and (
				explorerSelection.target() ~= nil
				or (
					if #Selection:Get() == 0
						then preferences.emptySelection ~= "Full"
						else preferences.otherSelection ~= "Keep"
				)
			)
		then
			bind(explorerSelection.target())
		elseif controller.session then
			controller:refresh()
			graph:fit(false)
		end
	end
	-- Solo keeps an effect created from New visible; headless creation still mutes.
	local createObjects = EffectCreator.new(nil, nil, isolation.includeCreated, function()
		return preferences.newEffectTexture
	end)
	local function createdEffect(result: EffectCreator.Result)
		-- Scene ownership is complete. Bind now, before any personal-settings
		-- read can yield; a late current-preset result cannot steal selection.
		closeOverlays()
		Selection:Set({ result.selected :: Instance })
		-- Explicit binding also works when Auto Hide is collapsed or Pin held
		-- an older target. Selection notifications can arrive later.
		if result.emitter then
			bind(result.emitter)
			setOpen(true)
		else
			refreshSelection()
		end
	end
	local function presetTarget(): ParticleEmitter?
		local target = controller.target
		if cleaned or not widget.Enabled or compact or not target or not target:IsA("ParticleEmitter") then
			return nil
		end
		local visible = modules[module]
		return if visible and visible.root.Visible then target else nil
	end
	effectPresets = EffectPresets.new(pluginInstance, {
		record = uiHistory.record,
		deleted = function(id)
			if quick then
				quick.model:forgetDeletedEffect(id)
			end
		end,
		target = presetTarget,
		context = function()
			return spawnBinding.epoch
		end,
		settle = function()
			wheel.finish(false)
			input:finish(false)
			return settleCurves() and (not spawnEditor or spawnEditor.settle())
		end,
		selection = function()
			return Selection:Get()
		end,
		insertPoint = function()
			return workspace.InsertPoint
		end,
		texture = function()
			return preferences.newEffectTexture
		end,
		create = createObjects,
		created = createdEffect,
		reader = function(emitter, property)
			return spawnPreview:authoredProperty(emitter, property)
		end,
		stop = function(target)
			if textureEditor then
				local restored, issue = textureEditor.controller.preview.restore({ target }, nil)
				if not restored then
					return false, issue
				end
			end
			if previewActions then
				previewActions:cancelForTarget(target)
			end
			local stopped, blocked = spawnPreview:releaseForApply(target)
			if stopped then
				-- Try on and a native stream mute lease the source's Enabled value.
				-- End them first so the preset plans against the authored state.
				SourceEnabled.finish(target)
			end
			return stopped, blocked
		end,
		allowed = function()
			return not cleaned and not RunService:IsRunning()
		end,
		changed = function()
			if creation then
				creation.refresh()
			end
			if launcherCreation then
				launcherCreation.refresh()
			end
			renderPending = true
		end,
	})
	createEffect = function(kind, id, wire)
		if cleaned then
			return { ok = false, message = "The editor is closed." }
		end
		local result = effectPresets:create(kind, id, wire)
		if not result.ok and not creation.isOpen() and not launcherCreation.isOpen() then
			setOpen(true)
			creation.open(result.message)
		end
		if result.ok and result.selectionSaved == false then
			actionMessage = result.message or "Current preset could not be saved."
			renderPending = true
		end
		return result
	end
	local presetMenuConfig: CreateEffectMenu.Config = {
		appearance = preferences,
		newMenus = function()
			return preferences.newLeftMenu, preferences.newRightMenu
		end,
		model = effectPresets,
		create = createEffect,
		apply = function(id, wire)
			local result = effectPresets:apply(id, wire)
			if result.ok then
				spawnBinding:refresh()
				controller:refresh()
				graph:fit(false)
				renderPending = true
			end
			return result
		end,
	}
	local toolbarCreates: { [string]: PluginToolbarButton } = {}
	for _, entry in
		{
			{ kind = "Full", label = "Full effect", icon = ToolbarIcons.FullEffect },
			{ kind = "PartEmitter", label = "Part + emitter", icon = ToolbarIcons.PartEmitter },
			{
				kind = "AttachmentEmitter",
				label = "Attachment + emitter",
				icon = ToolbarIcons.AttachmentEmitter,
			},
			{ kind = "Emitter", label = "Emitter", icon = ToolbarIcons.Emitter },
		}
	do
		local button = toolbar:CreateButton(
			Identity.idPrefix .. "Create." .. entry.kind,
			"Create " .. entry.label,
			entry.icon,
			entry.label
		)
		button.ClickableWhenViewportHidden = true
		toolbarCreates[entry.kind] = button
		scope:track(button.Click:Connect(function()
			createEffect(entry.kind :: EffectCreator.Kind)
		end))
	end
	local function availableCreation(kind: string): (boolean, string)
		return EffectCreator.availability(kind :: EffectCreator.Kind, Selection:Get())
	end
	local function activateCreation(kind: string)
		createEffect(kind :: EffectCreator.Kind)
	end
	local function getCreationMode(): string
		return preferences.creationMode
	end
	local function setCreationMode(kind: string)
		if preferences.creationMode == kind then
			return
		end
		preferences.creationMode = kind
		savePreferences("Creation mode")
		if creation then
			creation.refresh()
		end
		if launcherCreation then
			launcherCreation.refresh()
		end
	end
	local function beforeCreationOpen()
		input:finish(false)
		closeOverlays()
	end
	local function isolate(name: string): (boolean, string)
		if cleaned then
			return false, "The editor is closed."
		end
		-- Restore is an escape from temporary preview: cancel an unfinished gesture.
		-- Solo commits a deliberate edit first; Restore must also work with invalid drafts.
		input:finish(name == "RestoreEmitters")
		input:blur()
		local session = getSession()
		for _, field in inspector.fields do
			if
				name ~= "RestoreEmitters"
				and field.pending
				and session
				and field.owner == session
				and field.epoch == session.epoch
			then
				return false, "Resolve the current numeric input before changing emitter isolation."
			end
		end
		if session then
			session:settle()
		end
		local wasActive = isolation.active()
		local ok, err
		if name == "RestoreEmitters" then
			ok, err = isolation.restore()
		else
			ok, err = isolation.toggle(transport.groupRoots(), name == "SoloLocal", true)
		end
		if not ok and err == EmitterIsolation.noOtherEmitters then
			return false, err
		end
		local selectPrompt = err == "Select emitters or a world object containing emitters."
		if not ok and session and not selectPrompt then
			session.message = err
			session:emit()
		end
		actionMessage = if ok or selectPrompt then "" else err
		local active = isolation.active()
		bannerRestore.Active = active
		if soloButton then
			local source = if quick and quick.actionPoint() then quick.actionPoint() else soloButton
			if ok and active then
				isolation.summary()
				local muted = isolation.mutedInfo()
				actionNotice.show(
					"Solo on: " .. isolation.playingCount() .. " play, " .. muted .. " muted",
					true,
					source
				)
			elseif ok and wasActive then
				actionNotice.show("Solo off", true, source)
			elseif not ok then
				actionNotice.show(err, false, source)
			end
		end
		renderPending = true
		return ok, err
	end
	-- PluginAction and widget keyboard delivery can describe the same press.
	-- Mouse controls call isolate directly, so deliberate mouse toggles are unaffected.
	local keyboardResults: { [string]: { ok: boolean, message: string } } = {}
	local function keyboardIsolation(name: string): (boolean, string)
		if name ~= "SoloGlobal" and name ~= "RestoreEmitters" then
			return false, "This shortcut is no longer available."
		end
		local previous = keyboardResults[name]
		if previous then
			return previous.ok, previous.message
		end
		keyboardResults[name] = { ok = true, message = "" }
		local ok, message = isolate(name)
		keyboardResults[name] = { ok = ok, message = message }
		return ok, message
	end
	local function exportClean(): Instance?
		-- A persisted marker can arrive on an existing object without DescendantAdded.
		if not isolate("RestoreEmitters") then
			return nil
		end
		local copy, reason = controller:exportClean(function(emitter, property)
			return spawnPreview:authoredProperty(emitter, property)
		end, Selection:Get())
		if not copy then
			actionNotice.show(reason or "Could not make a copy.", false, settings.buttons.Export)
		end
		return copy
	end
	scope:track(bannerRestore.Activated:Connect(function()
		isolate("RestoreEmitters")
	end))
	soloButton = Gui.button(rail, "S", {
		Name = "SoloEmitters",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 8, 1, -78),
		Size = UDim2.fromOffset(28, 28),
		TextSize = 13,
	})
	soloIcon = Icons.mount(soloButton, "Solo", Gui.colors.muted, 16)
	soloIcon.Name, soloIcon.Visible, soloIcon.Position = "CompactIcon", false, UDim2.fromOffset(14, 13)
	soloCaption = Gui.label(soloButton, {
		Name = "CompactCaption",
		Text = "Solo",
		Position = UDim2.fromOffset(28, 0),
		Size = UDim2.new(1, -30, 1, 0),
		TextSize = 10,
		Visible = false,
	})
	Gui.label(rail, {
		Name = "SoloLabel",
		Text = "Solo",
		TextSize = 8,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.new(0, 2, 1, -76),
		Size = UDim2.fromOffset(40, 12),
	})
	Gui.label(rail, {
		Name = "NewLabel",
		Text = "New",
		TextSize = 8,
		TextXAlignment = Enum.TextXAlignment.Center,
		Position = UDim2.new(0, 2, 1, -26),
		Size = UDim2.fromOffset(40, 12),
	})
	local function soloHint(): Help.Model
		return assert(Help.working("Solo", { mouse = preferences.mouse, keys = preferences.shortcuts }))
	end
	soloButton:SetAttribute("HintOnly", true)
	soloButton:SetAttribute("PFXLongHintDelay", true)
	view.hint(soloButton, Help.plain(soloHint()))
	Help.apply(soloButton, soloHint())
	local function pressSolo(event: InputObject): boolean
		if not Input.isPress(event.UserInputType) or input:isBlocked(event, soloButton) then
			return false
		end
		local action = if input:matches("soloRestore", event, "click", soloButton)
			then "RestoreEmitters"
			elseif input:matches("soloLocal", event, "click", soloButton) then "SoloLocal"
			else nil
		if not action or not input:claimPress(event) then
			return false
		end
		input:blockPress(event)
		local ok = isolate(action)
		return ok
	end
	scope:track(soloButton.InputBegan:Connect(pressSolo))
	scope:track(soloButton.Activated:Connect(function(event)
		if not input.active and not input:isBlocked(event, soloButton) then
			isolate("SoloGlobal")
		end
	end))
	creation = CreateEffectMenu.new(
		uiHost,
		rail,
		scope,
		input,
		EffectCreator.options,
		view.hint,
		availableCreation,
		activateCreation,
		beforeCreationOpen,
		getCreationMode,
		setCreationMode,
		nil,
		presetMenuConfig
	)
	do
		local commandSelectionDepth = 0
		local reconciledCommandSelection: { Instance }? = nil
		local function reconcileExplorerSelection(selected: { Instance }?)
			refreshSelection(selected)
			if creation.frame.Visible then
				creation.refresh()
			end
			launcherCreation.refresh()
		end
		function explorerSelection.setCommandSelection(targets: { Instance }): number
			local before = frameMetrics.selectionHandlingMs
			commandSelectionDepth += 1
			local applied, problem = pcall(Selection.Set, Selection, targets)
			commandSelectionDepth -= 1
			if not applied then
				error(problem, 0)
			end
			if commandSelectionDepth == 0 then
				-- Immediate listeners can replace the requested selection while Set
				-- runs. Read the actual selection before committing the card, without
				-- waiting for a Deferred notification after the native Set returns.
				local started = os.clock()
				local selected = Selection:Get()
				reconciledCommandSelection = selected
				reconcileExplorerSelection(selected)
				frameMetrics.selectionHandlingMs += (os.clock() - started) * 1000
			end
			return frameMetrics.selectionHandlingMs - before
		end
		function explorerSelection.selectionChanged()
			local started = os.clock()
			frameMetrics.selectionEvents += 1
			if commandSelectionDepth == 0 then
				local completed = reconciledCommandSelection
				reconciledCommandSelection = nil
				if completed then
					local selected = Selection:Get()
					if not SelectionEmitters.same(completed, selected) then
						reconcileExplorerSelection(selected)
					end
				else
					reconcileExplorerSelection()
				end
			end
			frameMetrics.selectionHandlingMs += (os.clock() - started) * 1000
		end
	end
	selectEmitters = SelectEmitters.new(
		panelRoot,
		rail,
		scope,
		input,
		ExplorerSelect.new(
			game,
			function()
				local selected = Selection:Get()
				local target = explorerSelection.target(selected)
				return if target then { target } else selected
			end,
			explorerSelection.setCommandSelection,
			function()
				return Selection:Get()
			end,
			explorerSelection.recall,
			explorerSelection.recallSingle
		),
		function()
			input:finish(false)
			if not settleCurves() or (spawnEditor and not spawnEditor.settle()) then
				return false
			end
			closeOverlays()
			return true
		end,
		view.hint,
		actionNotice.show,
		function(snapshot, count)
			local releaseRows = groupCard.prepareRows(count)
			local releaseMembers = if snapshot.selection
				then nil
				else groupSelection:prepareMembers(snapshot.members)
			return function()
				if releaseRows then
					releaseRows()
				end
				if releaseMembers then
					releaseMembers()
				end
			end
		end
	)
	creation.button:SetAttribute("PFXLongHintDelay", true)
	selectEmitters.button:SetAttribute("PFXLongHintDelay", true)
	local pathsButton = Gui.button(rail, "", {
		Name = "TogglePaths",
		AnchorPoint = Vector2.new(0, 1),
		Size = UDim2.fromOffset(28, 28),
	})
	local pathsIcon = Icons.mount(pathsButton, "Paths", Gui.colors.muted, 16)
	Gui.label(rail, {
		Name = "PathsLabel",
		Text = "Paths",
		TextSize = 8,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromOffset(40, 12),
	})
	local function togglePaths(): boolean
		local before = paths.on()
		local ok, message = paths.toggle()
		if ok then
			local function restore(enabled: boolean): boolean
				if paths.on() == enabled then
					return true
				end
				local changed = paths.toggle()
				return changed
			end
			uiHistory.record("Toggle particle paths", function()
				return restore(before)
			end, function()
				return restore(not before)
			end)
		else
			local source = if quick and quick.actionPoint()
				then quick.actionPoint()
				else panelUi.anchor(pathsButton)
			actionNotice.show(message, false, source)
		end
		return ok
	end
	pathsButton:SetAttribute("HintOnly", true)
	pathsButton:SetAttribute("PFXLongHintDelay", true)
	view.hint(pathsButton, "Show or hide particle paths. Right-click for settings.")
	ActionLease.bind(pathsButton, scope, input, function()
		return { owner = preferenceOwner, epoch = 0, revision = 0, keyId = "Paths" }
	end, function()
		return 0
	end, function()
		return true
	end, togglePaths)
	do
		local pathFields = { "pathLines", "pathThickness", "pathColor", "pathCustom" }
		local pathAccent = theme.accentColor
		local pathWeights = require(script.Parent.editor.PathModel).thickness
		local pathDraft: PathsPopover.Values? = nil
		local pathPaint: { lines: number, thickness: number, color: string, custom: Color3? } =
			{ lines = preferences.pathLines, thickness = 2, color = "Theme" }
		local lastHex: string? = nil
		paths = PathController.new(scope, {
			targets = function(): { Instance }
				if groupMode then
					if groupSelection.result and not groupSelection.pending then
						return groupSelection.result.members
					end
					return {}
				end
				return if controller.target then { controller.target } else {}
			end,
			visible = function()
				return widget.Enabled and preferences.panelOpen and not compact
			end,
			authored = function(target, property)
				return spawnPreview:authoredProperty(target, property)
			end,
			accent = pathAccent,
			settings = function()
				local state = pathDraft or preferences
				pathPaint.lines, pathPaint.thickness, pathPaint.color =
					state.pathLines, pathWeights[state.pathThickness], state.pathColor
				if state.pathCustom ~= lastHex then
					lastHex = state.pathCustom
					pathPaint.custom = if lastHex then Color3.fromHex(lastHex) else nil
				end
				return pathPaint
			end,
			changed = function()
				renderPending = true
			end,
		})
		pathsPopup = PathsPopover.new(panelRoot, pathsButton, input, scope, {
			anchor = function()
				return panelUi.anchor(pathsButton)
			end,
			read = function()
				return {
					pathLines = preferences.pathLines,
					pathThickness = preferences.pathThickness,
					pathColor = preferences.pathColor,
					pathCustom = preferences.pathCustom,
				}
			end,
			preview = function(value)
				pathDraft = value
				paths.step()
			end,
			commit = function(before, after, title)
				local edits = {}
				local colorChanged = before.pathColor ~= after.pathColor
					or before.pathCustom ~= after.pathCustom
				for _, field in pathFields do
					local from, to = (before :: any)[field], (after :: any)[field]
					if from ~= to or (colorChanged and (field == "pathColor" or field == "pathCustom")) then
						table.insert(edits, { field = field, before = from, after = to })
					end
				end
				local ok, reason = prefHistory.patch(title, edits)
				if not ok and reason then
					actionNotice.show(reason, false, panelUi.anchor(pathsButton))
				end
				return ok
			end,
			count = paths.lineCount,
			particle = paths.particle,
			on = paths.on,
			toggle = togglePaths,
			enable = function()
				if not paths.on() and togglePaths() then
					actionNotice.show("Paths on", true, panelUi.anchor(pathsButton))
				end
			end,
			accent = pathAccent,
			beforeOpen = function()
				input:finish(true)
				closeOverlays()
			end,
			hint = view.hint,
			palette = p499.undoableSavedColors(
				SavedColorStore.new(pluginInstance, preferences, preferenceStore)
			),
			rectangle = pickerRectangle(preferences, savePreferences),
			pathRectangle = {
				read = function()
					return Vector2.new(preferences.pathsWidth, preferences.pathsHeight),
						Vector2.new(preferences.pathsX, preferences.pathsY)
				end,
				write = function(size, position)
					preferences.pathsWidth, preferences.pathsHeight = size.X, size.Y
					preferences.pathsX, preferences.pathsY = position.X, position.Y
					savePreferences("Paths window layout")
				end,
			},
		})
		pathsPopup.themeCard = pathsPopup.card(settings.pathsCard)
	end
	local function railState(): RailLayout.State
		return RailLayout.project(preferences.railOrder, preferences.railHidden)
	end
	local function changeRail(
		before: RailLayout.State,
		after: RailLayout.State,
		title: string,
		message: string,
		beforeTop: number?,
		afterTop: number?
	): boolean
		local function patch(
			expected: RailLayout.State,
			wanted: RailLayout.State,
			expectedTop: number?,
			wantedTop: number?
		): (boolean, string?)
			local ok, problem =
				preferenceStore:patchRail(preferences, expected, wanted, expectedTop, wantedTop)
			if railResize then
				railResize.layout()
			end
			renderPending = true
			return ok, problem
		end
		local ok, problem = patch(before, after, beforeTop, afterTop)
		if not ok then
			if problem then
				actionNotice.show(problem, false, nil)
			end
			return false
		end
		uiHistory.record(title, function()
			return patch(after, before, afterTop, beforeTop)
		end, function()
			return patch(before, after, beforeTop, afterTop)
		end)
		if message ~= "" then
			actionNotice.show(message, true, nil)
		end
		return true
	end
	local function showRail(before: RailLayout.State, name: string, show: boolean): boolean
		local desired, problem = RailLayout.withVisibility(before, name, show)
		if not desired then
			if problem then
				actionNotice.show(problem, false, nil)
			end
			return false
		end
		return changeRail(
			before,
			desired,
			if show then "Show rail icon" else "Hide rail icon",
			if show
				then name .. " is back in the left column"
				else name .. " hidden. Ctrl+Z or right-click empty column space to bring it back."
		)
	end
	local function toggleRail(name: string): boolean
		local before = railState()
		return showRail(before, name, table.find(before.hidden, name) ~= nil)
	end
	local function restoreRail(): boolean
		if cleaned or not widget.Enabled or not rail.Parent then
			return false
		end
		local before = railState()
		return Confirm.get(input).show(
			rail,
			"Restore the default left column?",
			"Show all left-column icons and put them back in their original order.",
			"Restore column",
			function(accepted)
				return not accepted
					or (
						not cleaned
						and widget.Enabled
						and changeRail(
							before,
							RailLayout.project(nil, nil),
							"Restore left column",
							"Left column restored",
							preferences.railTopCount,
							RailLayout.defaultTop
						)
					)
			end
		)
	end
	railResize = require(script.Parent.ui.RailResize).new(
		rail,
		scope,
		input,
		soloButton,
		creation,
		view.hint,
		function()
			return preferences.railWidth
		end,
		function(w)
			if w ~= preferences.railWidth then
				if p499.railResizeStart == nil then
					p499.railResizeStart = preferences.railWidth
				elseif w == p499.railResizeStart then
					p499.railResizeStart = nil
				end
				preferences.railWidth = w
				if panelUi.requestSmall then
					panelUi.requestSmall()
				end
				render()
			end
		end,
		function()
			local before = p499.railResizeStart
			p499.railResizeStart = nil
			if before == nil then
				savePreferences("Rail width")
			else
				p499.recordProportion("Rail width", "railWidth", before, preferences.railWidth)
			end
		end,
		function()
			return preferences.bumpAtLimits
		end,
		selectEmitters,
		function()
			return preferences.railOrder
		end,
		function(before, after, capturedHidden)
			local hidden = capturedHidden or preferences.railHidden
			return changeRail(
				RailLayout.project(before, hidden),
				RailLayout.project(after, hidden),
				"Move rail icon",
				""
			)
		end,
		{
			paths = pathsButton,
			read = railState,
			toggle = toggleRail,
			restore = restoreRail,
			hide = function(before, name)
				return showRail(before, name, false)
			end,
			top = function()
				return preferences.railTopCount
			end,
			setTop = function(count)
				local previous = preferences.railTopCount
				if previous == count then
					return false
				end
				local current = railState()
				return changeRail(current, current, "Move rail icon", "", previous, count)
			end,
			setSplit = function(before, after, capturedHidden, beforeTop, afterTop)
				local hidden = capturedHidden or preferences.railHidden
				return changeRail(
					RailLayout.project(before, hidden),
					RailLayout.project(after, hidden),
					"Move rail icon",
					"",
					beforeTop,
					afterTop
				)
			end,
		}
	)
	input.priorityPress = railResize.press
	launcherCreation = CreateEffectMenu.new(
		uiHost,
		launcherRoot,
		scope,
		launcherInput,
		EffectCreator.options,
		function(button, text)
			view.hint(button, text)
		end,
		availableCreation,
		activateCreation,
		beforeCreationOpen,
		getCreationMode,
		setCreationMode,
		launcherButton,
		presetMenuConfig
	)
	local function setSnap(value: boolean)
		snap.close()
		local previous = preferences.snap
		preferences.snap = value
		if not savePreferences("Snap") then
			preferences.snap = previous
			projectPreferences(nil)
		end
		render()
	end
	local NormalizePolicy = require(script.Parent.editor.NormalizePolicy)
	local normalizeCache: any = nil
	local function normalizeStatus(): NormalizePolicy.State
		local s = controller.session
		if not s then
			return { enabled = false, reason = "Select an emitter first." }
		end
		if not s:isEditable() or s.operation then
			return { enabled = false, reason = "Normalize requires an editable, settled curve." }
		end
		local key = normalizeCache
		if
			key
			and key.source == s.document.source
			and key.definition == s.definition
			and key.revision == s.revision
			and key.keep == s.definition.keepInRange
		then
			return key.state
		end
		local state = NormalizePolicy.read(s.document.source, s.definition)
		normalizeCache = {
			source = s.document.source,
			definition = s.definition,
			revision = s.revision,
			keep = s.definition.keepInRange,
			state = state,
		}
		return state
	end
	local function normalize()
		input:finish(true)
		local s = controller.session
		if not s then
			return
		end
		if s.ending then
			s:settle()
		end
		s:observe()
		local state = normalizeStatus()
		if not state.enabled then
			s.message = state.reason
			s:emit()
			return
		end
		pendingNormalize = perform({ kind = "Normalize", value = state.factor, offset = state.offset })
	end
	local function actionAllowed(name: string): boolean
		if name == "TogglePaths" then
			return not input:modalBlocked()
		end
		if name == "EmitSelection" or name == "PlayEmitter" or name == "StopPreview" then
			return true
		end
		if groupMode and not groupEdit.open then
			return not input:modalBlocked() and (name == "SoloGlobal" or name == "RestoreEmitters")
		end
		if module == "Emitter" then
			return not input:modalBlocked()
				and (name == "PlayEmitter" or name == "SoloGlobal" or name == "RestoreEmitters")
		end
		return not input:modalBlocked()
			and (
				module ~= "Texture"
				or name == "FitAll"
				or name == "FitSelection"
				or name == "SoloGlobal"
				or name == "RestoreEmitters"
			)
	end
	local typing: () -> boolean
	dispatch = function(name: string)
		if name == "OpenQuickMenu" then
			return
		end
		if name == "EmitSelection" or name == "PlayEmitter" or name == "StopPreview" then
			triggerPreview(if name == "PlayEmitter" then "EmitSelection" else name, "Local")
			return
		end
		if not actionAllowed(name) then
			return
		end
		if colorContext.gradient and colorContext.gradient.picker.frame.Visible then
			return
		end
		wheel.finish(false)
		if name == "TogglePaths" then
			togglePaths()
			return
		end
		if name == "SoloGlobal" or name == "RestoreEmitters" then
			keyboardIsolation(name)
			return
		end
		if module == "Emitter" then
			return
		end
		if module == "Texture" then
			if textureEditor and (name == "FitSelection" or name == "FitAll") then
				input:finish(true)
				textureEditor.fit()
			end
			return
		end
		if
			definition.valueEditor == "ColorGradient"
			and (
				name == "Auto"
				or name == "Break"
				or name == "Linear"
				or name == "Constant"
				or name == "Weighted"
			)
		then
			return
		end
		if name == "FitAll" or name == "FitSelection" then
			input:finish(true)
			local viewSession = graph.session
			local before = table.clone(graph.bounds)
			graph:fit(name == "FitSelection")
			local after = table.clone(graph.bounds)
			if
				viewSession
				and (
					before.left ~= after.left
					or before.right ~= after.right
					or before.bottom ~= after.bottom
					or before.top ~= after.top
				)
			then
				local function restore(bounds: typeof(before)): boolean
					graph.bounds = table.clone(bounds)
					graph.gridDirty = true
					graph:render()
					return true
				end
				uiHistory.record(if name == "FitAll" then "Fit all" else "Fit selection", function()
					return restore(before)
				end, function()
					return restore(after)
				end, function()
					return graph.session == viewSession and module == "Curves"
				end)
			end
		elseif name == "Normalize" then
			normalize()
		elseif name == "Weighted" then
			local s = controller.session
			if s and next(s.selection) then
				local ids = table.clone(s.selection)
				local revision = s.revision
				if
					perform({ kind = "Weighted", ids = ids })
					and s.revision ~= revision
					and preferences.modeFeedback
				then
					graph.pendingPulse = { owner = s, documentId = s.document.id, ids = ids }
				end
			end
		else
			local s = controller.session
			if s and next(s.selection) then
				local ids = table.clone(s.selection)
				local revision = s.revision
				if
					perform({ kind = "Mode", mode = if name == "Auto" then "Smooth" else name, ids = ids })
					and s.revision ~= revision
					and preferences.modeFeedback
				then
					graph.pendingPulse = { owner = s, documentId = s.document.id, ids = ids }
				end
			end
		end
	end
	local function applyRange(enabled: boolean, move: boolean?): boolean
		wheel.finish(false)
		input:finish(true)
		local s = controller.session
		if s and s.definition.valueType == "Scalar" and s.definition.id ~= Definitions.Brightness.id then
			local moved = if move then ValueRange.moveKeys(s.document, s.definition) else nil
			if not s:setKeepInRange(enabled, moved) then
				return false
			end
			s:settle()
			if s.operation then
				return false
			end
		end
		preferences.keepInRange = enabled
		savePreferences("Keep in range")
		render()
		return true
	end
	local rangeNotice = Gui.frame(view.noticeHost, {
		Name = "RangeNotice",
		Visible = false,
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		ZIndex = 65,
	})
	Gui.corner(rangeNotice, 5)
	Gui.stroke(rangeNotice, require(script.Parent.ui.DesignTokens).colors.chipOkStroke)
	local rangeText = Gui.label(rangeNotice, {
		Name = "Message",
		Size = UDim2.new(1, -112, 1, 0),
		Text = "",
		TextSize = 11,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = require(script.Parent.ui.DesignTokens).colors.tooltipText,
		ZIndex = 66,
	})
	local rangeMove = Gui.button(rangeNotice, "Move to limit", {
		Name = "MoveToLimit",
		Position = UDim2.new(1, -108, 0, 2),
		Size = UDim2.fromOffset(104, 20),
		TextSize = 11,
		BackgroundColor3 = Gui.tint("selection", require(script.Parent.ui.DesignTokens).colors.chipOkBg),
		TextColor3 = require(script.Parent.ui.DesignTokens).colors.chipOkText,
		ZIndex = 66,
	})
	local function moveRange(): boolean
		local s = controller.session
		return s ~= nil
			and s:isEditable()
			and ValueRange.outsideKeys(s.document, s.definition) > 0
			and applyRange(true, true)
	end
	scope:track(rangeMove.Activated:Connect(moveRange))
	local noticeSource: Types.ValueSource? = nil
	local noticeDefinition: Types.PropertyDefinition? = nil
	local noticeCount = 0
	local function renderRangeNotice()
		local s = controller.session
		if s and s.definition.valueType == "Scalar" and preferences.keepInRange then
			if noticeSource ~= s.document.source or noticeDefinition ~= s.definition then
				noticeSource, noticeDefinition = s.document.source, s.definition
				noticeCount = ValueRange.outsideKeys(s.document, s.definition)
			end
		else
			noticeSource, noticeDefinition, noticeCount = nil, nil, 0
		end
		local visible = noticeCount > 0 and s ~= nil and not s.readonly
		view.root:SetAttribute("CurveRangeNotice", visible)
		local toast = view.noticeHost:FindFirstChild("CurveRowToast") :: Frame?
		rangeNotice.Visible = visible and not (toast and toast.Visible)
		rangeText.Text = tostring(noticeCount)
			.. (if noticeCount == 1 then " key is outside the range." else " keys are outside the range.")
		rangeText:SetAttribute("Hint", rangeText.Text)
	end
	local function setPanelSize(value: number, reset: boolean?): boolean
		local selected = PanelSizes.normalize(value)
		if selected ~= preferences.panelScale then
			preferences.panelScale = selected
			-- The scale slider changes the editor extent during its own gesture.
			-- Only an actual host resize should cancel that gesture.
			if
				input.active
				and input.activeSurface
				and input.activeSurface:GetAttribute("PFXWheelOwner") == "PanelSize"
			then
				input.resizeHost, input.resizeExtent = physicalHost, PanelScale.logicalSize(physicalHost)
			end
			savePreferences("Panel size")
			renderPending = true
			panelNotice.show(selected, panelScale.applied(), reset)
		elseif reset then
			panelNotice.show(selected, panelScale.applied(), true)
		end
		return true
	end
	settingsAction = function(name: string, value: any?): boolean
		if name == "PreviewPanelSize" then
			panelScale.set(PanelSizes.normalize(value))
			return true
		elseif name == "PreviewGrowSpeed" then
			local speed = Preferences.readGrowSpeed(value)
			if not speed then
				return false
			end
			graph.growSpeed = speed
			return true
		end
		if name ~= "LightBrightness" then
			prefHistory.sync()
		end
		local bindingsSaved = false
		if name == "ResetAllSettings" then
			if preferences.showMutedInExplorer and isolation.active() then
				actionMessage = "Restore emitters before resetting Solo settings."
				renderPending = true
				return false
			end
			local ok, reason =
				prefHistory.reset(Preferences.load(nil, originalDefinition.absoluteTolerance, definition.id))
			if not ok then
				actionMessage = reason or "Settings save is unconfirmed; try again."
			end
			return ok
		elseif name == "LogWheelEvents" then
			local diagnostic = input.wheelDiagnostics
			if not diagnostic then
				return false
			end
			diagnostic.set(if type(value) == "boolean" then value else not diagnostic.enabled())
			render()
			return true
		elseif name == "MutedInExplorer" then
			local previous = preferences.showMutedInExplorer
			local enabled = if type(value) == "boolean" then value else not previous
			if enabled == previous then
				return true
			end
			local function apply(): boolean
				if scope.destroyed or preferences.showMutedInExplorer ~= previous then
					return false
				end
				local ok, problem = isolation.setExplorerNames(enabled)
				if not ok then
					actionMessage = problem
					renderPending = true
					return false
				end
				preferences.showMutedInExplorer = enabled
				savePreferences()
				renderPending = true
				return true
			end
			if not enabled then
				return apply()
			end
			return Confirm.get(input).show(
				settings.frame,
				"Turn on Show Solo in Explorer?",
				"While Solo is on, muted emitters get “[muted · PFX]” in their names.",
				"Turn on",
				function(accepted)
					return if accepted then apply() else true
				end,
				settings.buttons.MutedInExplorer,
				"Do not rename, delete or move them and do not publish while Solo is on -\nthe original names may not come back."
			)
		end
		if name == "PanelSize" then
			if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
				return false
			end
			return setPanelSize(value)
		end
		if name == "KeepRange" then
			local enabled = if type(value) == "boolean" then value else not preferences.keepInRange
			local s = controller.session
			local count = if enabled
					and not preferences.keepInRange
					and s
					and s.definition.valueType == "Scalar"
				then ValueRange.outsideKeys(s.document, s.definition)
				else 0
			if count > 0 and s then
				local expected, epoch, revision = s, s.epoch, s.revision
				return Confirm.get(input).show(
					settings.frame,
					"Keep in range",
					tostring(count)
						.. (
							if count == 1
								then " key is outside the range. Move it to the limit?"
								else " keys are outside the range. Move them to the limit?"
						),
					"Move to limit",
					function(accepted)
						if not accepted then
							return true
						end
						if
							controller.session ~= expected
							or expected.closed
							or expected.epoch ~= epoch
							or expected.revision ~= revision
						then
							return false
						end
						return applyRange(true, true)
					end,
					settings.buttons.KeepRange
				)
			end
			return applyRange(enabled)
		end
		local toggles = {
			ShowTooltips = "showTooltips",
			SnapGlow = "snapHeldGlow",
			RefitOnRelease = "refitOnRelease",
			DragValues = "dragValues",
			ModeFeedback = "modeFeedback",
			Bump = "bumpAtLimits",
			Crossing = "crossing",
			NewKeyTangents = "newKeyTangents",
			ShapeBar = "keyShapeBar",
			LifeStrip = "lifeStrip",
			LifeStripTexture = "lifeStripTexture",
			TextureCopyLabel = "textureCopyLabel",
			FlipbookSync = "flipbookSync",
			ShowTimeline = "emitterTimeline",
			EffectTimer = "effectTimer",
		}
		local field = toggles[name]
		if field then
			(preferences :: any)[field] = if type(value) == "boolean"
				then value
				else not (preferences :: any)[field]
		elseif name == "NewKeyShape" then
			if value ~= "Smooth" and value ~= "Broken" then
				return false
			end
			preferences.newKeyShape = value
		elseif name == "NewLeftMenu" or name == "NewRightMenu" then
			local preferenceName = if name == "NewLeftMenu" then "newLeftMenu" else "newRightMenu"
			if
				value ~= "List"
				and value ~= "Ring"
				and not (preferenceName == "newRightMenu" and value == "Off")
			then
				return false
			end
			(preferences :: any)[preferenceName] = value
			if creation then
				creation.refresh()
			end
			if launcherCreation then
				launcherCreation.refresh()
			end
		elseif name == "ExampleSize" then
			if typeof(value) ~= "Vector2" or value.X < 1 or value.Y < 1 then
				return false
			end
			preferences.exampleWidth, preferences.exampleHeight = math.round(value.X), math.round(value.Y)
		elseif name == "SelectionPolicy" then
			if value ~= "Keep" and value ~= "HideEmpty" and value ~= "Hide" then
				return false
			end
			openedContext = nil
			preferences.emptySelection = if value == "Keep" then "Full" else "Hide"
			preferences.otherSelection = if value == "Hide" then "Hide" else "Keep"
		elseif name == "EmptySelection" then
			openedContext = nil
			if value ~= "Full" and value ~= "Hide" then
				return false
			end
			preferences.emptySelection = value
		elseif name == "OtherSelection" then
			openedContext = nil
			if value ~= "Keep" and value ~= "Hide" then
				return false
			end
			preferences.otherSelection = value
		elseif name == "CompactEmpty" then
			preferences.emptySelection = if value == false then "Full" else "Hide"
		elseif name == "AutoHide" then
			preferences.otherSelection = if value == false then "Keep" else "Hide"
		elseif name == "AutoShrink" then
			preferences.autoShrink = not preferences.autoShrink
			preferences.edgeBehavior = if preferences.autoShrink then "Grow" else "Free"
		elseif name == "EdgeBehavior" then
			if value ~= "Grow" and value ~= "Free" and value ~= "Stop" then
				return false
			end
			preferences.edgeBehavior, preferences.autoShrink = value, value == "Grow"
		elseif name == "GrowSpeed" or name == "ResetGrowSpeed" then
			local speed = Preferences.readGrowSpeed(value)
			if not speed or speed ~= value then
				return false
			end
			preferences.growSpeed = speed
			if name == "ResetGrowSpeed" then
				showScriptToast("Reset to 0.1×", false)
			end
		elseif
			name == "MouseGesture"
			or name == "MouseGestureSwap"
			or name == "MouseGestureTurnOff"
			or name == "ResetMouse"
			or name == "PreserveModifier"
		then
			local plan = table.clone(preferences.mouse)
			if name == "ResetMouse" then
				for id, factory in MouseGestures.defaults do
					plan[id] = factory
				end
			else
				local id, choice
				if name == "PreserveModifier" then
					if value ~= "LeftShift" and value ~= "LeftAlt" and value ~= "LeftControl" then
						return false
					end
					id, choice =
						"preserve",
						if value == "LeftControl" then "Ctrl" elseif value == "LeftAlt" then "Alt" else "Shift"
				elseif type(value) == "table" then
					id, choice = value.id, value.value
				end
				if type(id) ~= "string" or type(choice) ~= "string" then
					return false
				end
				local changed: boolean
				if name == "MouseGestureSwap" then
					changed = MouseGestures.swap(plan, id, choice)
				elseif name == "MouseGestureTurnOff" then
					changed = MouseGestures.turnOtherOff(plan, id, choice)
				else
					changed = MouseGestures.change(plan, id, choice)
				end
				if not changed then
					return false
				end
			end
			local ok, problem = preferenceStore:patchMouse(preferences, plan, function()
				return not scope.destroyed
			end)
			if not ok then
				actionMessage = problem or "Binding save is unconfirmed; try again."
				renderPending = true
				return false
			end
			bindingsSaved = true
			if creation then
				creation.refresh()
			end
			if launcherCreation then
				launcherCreation.refresh()
			end
		elseif name == "RailVisibility" then
			return type(value) == "string" and toggleRail(value)
		elseif name == "RailReorder" then
			return type(value) == "table"
				and type(value.before) == "table"
				and RailLayout.valid(value.before.order)
				and type(value.from) == "number"
				and type(value.target) == "number"
				and railResize.move(value.before.order, value.from, value.target, value.before.hidden)
		elseif name == "RailRestore" then
			return restoreRail()
		elseif name == "InspectorHeight" then
			if type(value) ~= "number" or value ~= value then
				return false
			end
			local height = math.clamp(math.round(value), 72, 144)
			if height ~= preferences.inspectorHeight then
				local before = preferences.inspectorHeight
				preferences.inspectorHeight = height
				local ok = p499.recordProportion("Resize inspector", "inspectorHeight", before, height)
				render()
				return ok
			end
			preferences.inspectorHeight = height
		elseif name == "EmitterLayout" then
			if value ~= "Cards" and value ~= "Stack" then
				return false
			end
			if spawnEditor and not spawnEditor.settle() then
				return false
			end
			preferences.emitterLayout = value
		elseif name == "NewEffectTexture" then
			if type(value) ~= "string" or not NewEffects.isTexture(value) then
				return false
			end
			preferences.newEffectTexture = value
			if creation then
				creation.refresh()
			end
		elseif name == "LightBrightness" then
			if type(value) ~= "table" or not LightPalette.validStep(value.value) then
				return false
			end
			preferences.lightBrightness = LightPalette.normalizeStep(value.value)
			if value.commit ~= true then
				projectPreferences(nil)
				return true
			end
		elseif name == "ThemeMode" then
			if value ~= "Dark" and value ~= "Studio" and value ~= "Light" then
				return false
			end
			preferences.themeMode = value
		elseif name == "Accent" then
			if not AccentPalette.valid(value) then
				return false
			end
			preferences.accent = AccentPalette.normalize(value)
		elseif name == "AccentCustom" then
			preferences.accentCustom = AccentPalette.custom(value)
		elseif name == "ThemeTint" then
			preferences.themeTint = NewEffects.tint(value)
		elseif name == "GridStyle" then
			if value ~= "Open" and value ~= "Rulers" and value ~= "Original" then
				return false
			end
			preferences.gridStyle = value
		elseif name == "EnvelopeFill" then
			if value ~= "Default" and value ~= "Filled" and value ~= "Outline" then
				return false
			end
			preferences.envelopeFill = value
		elseif name == "Refresh" then
			refresh()
			settings.close()
			return true
		elseif name == "Export" then
			if not exportClean() then
				return false
			end
			actionNotice.clear()
			settings.close()
			return true
		else
			return false
		end
		if bindingsSaved then
			projectPreferences({ mouse = true })
			prefHistory.record(name)
		else
			savePreferences(name)
		end
		render()
		return true
	end
	local function updateDiagnostics()
		local s = if groupMode and not groupEdit.open then nil else controller.session
		local artifact = if s then s.appliedArtifact or s.compiled else nil
		if settings.frame.Visible then
			settings.details.Text = ("%s %s (Build %s)"):format(Identity.name, Identity.version, buildId)
				.. "\nSettings: "
				.. (if not preferenceStore:canSave()
					then "unavailable; saved choices preserved"
					else if preferenceStore.busy or preferenceStore.pending
						then "saving / confirmation pending"
						else "ready")
				.. "\nGame script: "
				.. runtimeController:status()
				.. "\nPreview: "
				.. spawnPreview.controller.session.state
				.. "\n"
				.. (if s and s.appliedArtifact
					then "Applied native result: "
					else "Compiled author draft (not a native write): ")
				.. (if artifact and artifact.provisional
					then "Live preview / final accuracy pending"
					else if artifact
						then string.format(
							"%s / %d native keys\nError %.5g / tolerance %.5g\nWork %d",
							artifact.status,
							if artifact.points
								then #artifact.points
								else if artifact.colorPoints then #artifact.colorPoints else 0,
							artifact.error,
							artifact.tolerance,
							artifact.work
						)
						else "")
				.. (if artifact and artifact.stepTransitions
					then string.format(
						"\nContinuous error %.5g; step interval <= %.5g",
						artifact.continuousError or artifact.error,
						artifact.transitionWidth or 0
					)
					else "")
				.. "\n"
				.. (if s
					then s.message
					else if groupMode
						then groupSelection:title()
							.. ": "
							.. tostring(groupSelection.previewable)
							.. " previewable"
						else "No target")
				.. "\n"
				.. keyDiagnostics()
				.. "\n"
				.. settings.lastClose()
				.. "\nNumeric cursor: "
				.. (if input.cursor then input.cursor.status() else "Unavailable")
				.. "\nCross keys: "
				.. tostring(graph.crossing)
				.. "\nBackspace: Unsupported (use right-click on a key)"
				.. (
					if graph.geometry and graph.geometry.limited
						then "\nRendering simplified at point budget"
						else ""
				)
		end
	end

	projectPreferences = PreferenceProjection.new(preferences, graph, function(dirty)
		if panelUi.requestSmall and (dirty.railWidth or dirty.keyShapeBar or dirty.lifeStrip) then
			panelUi.requestSmall()
		end
		if dirty.snapStep then
			snap.sync()
		end
		if
			dirty.themeMode
			or dirty.lightBrightness
			or dirty.accent
			or dirty.accentCustom
			or dirty.themeTint
			or dirty.style
			or dirty.envelopeFill
			or dirty.gridStyle
		then
			theme.setMode(preferences.themeMode)
			theme.setLightBrightness(preferences.lightBrightness)
			theme.setAccent(preferences.accent, preferences.accentCustom)
			theme.setTint(preferences.themeTint)
			applyGraphStyle()
		end
		if dirty.panelScale then
			panelScale.set(preferences.panelScale)
		end
		if dirty.popupScale then
			input.root:SetAttribute(require(script.Parent.ui.PopupScale).attribute, preferences.popupScale)
		end
		if dirty.showMutedInExplorer then
			isolation.setExplorerNames(preferences.showMutedInExplorer)
		end
		if dirty.quickMenu and quick then
			quick.model:project(preferences.quickMenu)
			quick.render()
		end
		if dirty.autoGameScript then
			autoScript.set(preferences.autoGameScript)
		end
		if dirty.textureCopyLabel then
			spawnPreview:setLabelVisible(preferences.textureCopyLabel)
			if textureEditor then
				textureEditor.controller.preview.setLabelVisible(preferences.textureCopyLabel)
			end
		end
		if dirty.showTooltips and not preferences.showTooltips then
			view.hints.hide()
		end
		if dirty.keepInRange then
			local enabled = if definition.valueType == "Scalar"
					and definition.id ~= Definitions.Brightness.id
				then preferences.keepInRange
				else nil
			if controller.session then
				controller.session:projectKeepInRange(enabled)
				controller.session:flush()
			end
			definition.keepInRange = enabled
			graph:stopFeedback()
			graph:fit(false)
		end
		if
			(dirty.fitModeRecords or dirty.toleranceRecords or dirty.fitModes or dirty.tolerances)
			and definition.id ~= Definitions.Color.id
			and definition.id ~= Definitions.Brightness.id
		then
			local absolute, relative = FitAccuracy.resolve(
				originalDefinition,
				preferences.fitModes[definition.id] or "Normal",
				preferences.tolerances[definition.id]
			)
			if absolute and relative then
				preferences.tolerance, definition.absoluteTolerance, definition.relativeTolerance =
					absolute, absolute, relative
				if controller.session then
					controller.session:setTolerance(absolute, relative)
				end
			end
		end
		if dirty.inspectorHeight then
			view.root:SetAttribute("InspectorHeight", preferences.inspectorHeight)
		end
		if dirty.emptySelection or dirty.otherSelection then
			refreshSelection()
		end
		if creation then
			creation.refresh()
		end
		if launcherCreation then
			launcherCreation.refresh()
		end
		renderPending = true
	end)

	render = function()
		if cleaned then
			return
		end
		renderPending = false
		if
			(preferences.themeMode == "Light" or preferences.style == "Light")
			and renderedLightBrightness ~= preferences.lightBrightness
		then
			applyGraphStyle()
		end
		rail.Visible = not compact and not panelUi.smallLayout
		if not panelUi.smallLayout then
			railResize.layout()
		end
		local pathsOn = paths.on()
		pathsPopup.refresh()
		Gui.paint(
			pathsButton,
			"BackgroundColor3",
			if pathsOn
				then Gui.tint("selection", require(script.Parent.ui.DesignTokens).colors.selFill)
				else Gui.tint("buttonFill", Gui.colors.button)
		)
		Icons.color(pathsIcon, if pathsOn then Gui.colors.accent else Gui.colors.muted)
		local pathsHelp = Help.working("Paths", { mouse = preferences.mouse, keys = preferences.shortcuts })
		if pathsHelp then
			local detail = paths.hint()
			if detail ~= "" then
				table.insert(pathsHelp.paragraphs, { text = detail, literal = true })
			end
			Help.apply(pathsButton, pathsHelp)
		end
		propertyLabels()
		Help.apply(soloButton, soloHint())
		local selectHelp = Help.working("Select", { mouse = preferences.mouse, keys = preferences.shortcuts })
		if selectHelp then
			Help.apply(selectEmitters.button, selectHelp)
		end
		local tabLeft = if panelUi.smallLayout then 40 else preferences.railWidth
		tabs.BackgroundTransparency = if panelUi.smallLayout then 1 else 0
		tabs.Position, tabs.Size = UDim2.fromOffset(tabLeft, 0), UDim2.new(1, -tabLeft, 0, panelUi.tabHeight)
		narrowPanel.update()
		theme.setTint(preferences.themeTint)
		view.hints.setStyle(graph.style.id)
		updateDiagnostics()
		local isolationStatus = isolation.summary()
		local muted, names = isolation.mutedInfo()
		local issue, targets, restoredSession = isolation.issueInfo()
		local soloActive = muted > 0 or issue ~= "" or restoredSession
		selectSoloIssues.Visible = #targets > 0
		isolationWarning.Size = UDim2.new(1, if #targets > 0 then -132 else -82, 1, -4)
		isolationBanner.Visible = soloActive
		isolationWarning.Text = isolationStatus
		isolationWarning:SetAttribute("Hint", names)
		local railWidth = if panelUi.smallLayout then 0 else preferences.railWidth
		local moduleTop = if panelUi.smallLayout then 32 else 0
		local editingGroup = groupEdit.open and not compact and widget.Enabled
		local groupHeight = if editingGroup then GroupEditView.GROUP_BAR else 0
		local curvesTop = panelUi.tabHeight + groupHeight
		if editingGroup and not panelUi.smallLayout then
			tabs.Position = UDim2.fromOffset(tabLeft, groupHeight)
		end
		local left = if compact then 0 else railWidth
		isolationBanner.Position = UDim2.new(0, left, 1, -36)
		isolationBanner.Size = UDim2.new(1, -left, 0, 36)
		view.root.Position = UDim2.fromOffset(railWidth, curvesTop)
		view.root.Size = UDim2.new(1, -railWidth, 1, -curvesTop)
		-- P109 DR06: reserve only while Restore is visible. Group/root geometry
		-- stays fixed; the curve canvas makes one immediate36px transition.
		local bottomReserve = if isolationBanner.Visible then 36 else 0
		layoutScriptToast()
		view.root:SetAttribute("BottomOverlayReserve", bottomReserve)
		for id, entry in modules do
			if id ~= "Curves" then
				local top = moduleTop + groupHeight
				entry.root.Position = UDim2.fromOffset(railWidth, top)
				entry.root.Size = UDim2.new(1, -railWidth, 1, -top)
				entry.root:SetAttribute("PFXSmallLayout", panelUi.smallLayout)
				entry.root:SetAttribute("BottomOverlayHeight", if soloActive then 36 else 0)
			end
		end
		bannerRestore.Active = isolation.active()
		local soloOwner = controller.target ~= nil and isolation.soloed(controller.target)
		if panelUi.smallModules then
			panelUi.smallModules.layout(
				panelUi.smallLayout and not compact,
				module,
				railState(),
				soloOwner,
				pathsOn
			)
		end
		Gui.paint(soloButton, "TextColor3", if soloOwner then Gui.colors.accent else Gui.colors.text)
		Icons.color(soloIcon, if soloOwner then Gui.colors.accent else Gui.colors.muted)
		groupCard.root.Position = UDim2.fromOffset(railWidth, moduleTop)
		groupCard.root.Size = UDim2.new(1, -railWidth, 1, -moduleTop)
		groupCard.root:SetAttribute("BottomOverlayHeight", if soloActive then 36 else 0)
		local showCard = groupMode and not editingGroup
		view.root:SetAttribute("GroupAuthoring", if editingGroup then true else nil)
		view.root.Visible = not compact and not showCard and module == "Curves"
		tabs.Visible = not compact and not showCard and module == "Curves"
		for id, entry in modules do
			entry.root.Visible = not compact and not showCard and id == module
		end
		if groupEdit.chrome and not editingGroup then
			groupEdit.chrome.hide()
		end
		if showCard then
			lifeStrip.setActive(false)
			graph:cancelGeometry()
			groupCard.setVisible(widget.Enabled and not compact)
			if settings.frame.Visible then
				settings.render()
			end
			theme.reconcile()
			return
		end
		groupCard.setVisible(false, editingGroup)
		frameMetrics.renders += 1
		if module == "Curves" then
			local s = controller.session
			renderRangeNotice()
			view.root:SetAttribute("ShapeBar", preferences.keyShapeBar)
			view.root:SetAttribute("LifeStrip", preferences.lifeStrip)
			view.resize()
			if curveRow then
				curveRow.render()
			end
			graph.bumpAtLimits = preferences.bumpAtLimits
			if not graph.bumpAtLimits then
				graph.bump.stop()
			end
			if not preferences.modeFeedback then
				graph.pendingPulse = nil
				graph.renderer.feedback.stop()
			end
			for i, name in { "FitAll", "FitSelection" } do
				local model = Help.card("Keys", name, preferences.mouse, preferences.shortcuts)
				if model then
					Help.apply(view.tools[i], model)
				end
			end
			Help.apply(view.tools[3], {
				title = "Snap",
				width = 260,
				paragraphs = {
					{ text = if preferences.snap then "Snap is on." else "Snap is off.", literal = true },
				},
				rows = {
					{
						combo = "Click",
						result = if preferences.snap then "Turn Snap off" else "Turn Snap on",
					},
					{ combo = Help.combo("snap", preferences.mouse), result = "Open snap options" },
					{
						combo = "Hold " .. Help.combo("temporarySnap", preferences.mouse),
						result = "Flip Snap for this drag only",
					},
				},
			})
			if view.shapeBar.Visible then
				shapeBar.render(s, PanelScale.logicalSize(view.root).X + railWidth, preferences.shortcuts)
			end
			inspector.render()
			view.empty.Visible = s == nil or s.deleted
			graph.root.Visible = not view.empty.Visible and definition.valueEditor ~= "ColorGradient"
			view.emptyLabel.Text = if s and s.deleted then "Target removed" else "Select an emitter"
			if colorContext.view then
				local brightness = definition.id == Definitions.Brightness.id
				local target = controller.target
				colorContext.view.render(
					brightness or definition.id == Definitions.Color.id,
					brightness,
					if target and target:IsA("ParticleEmitter") then target else nil,
					s,
					controller.colorLighting
				)
			end
			local showLife = view.root.Visible and view.lifeStrip.Visible and widget.Enabled
			lifeStrip.setActive(showLife)
			lifeStrip.setTexture(preferences.lifeStripTexture)
			if showLife then
				lifeStrip.render(
					s,
					graph.style,
					controller.target,
					if definition.valueEditor == "ColorGradient"
						then nil
						else { plot = graph.plot, bounds = graph.bounds },
					if colorContext.view and definition.id == Definitions.Brightness.id
						then colorContext.view.samples()
						else nil
				)
			end
			if menu.frame.Visible then
				menu.update(s)
			end
			local snapLit = if preferences.snapHeldGlow
					and graph.keyDrag
					and input.active
				then graph:snapping()
				else preferences.snap
			Icons.color(
				view.tools[3]:FindFirstChild("SnapIcon") :: Frame,
				if snapLit then theme.accentColor() else Gui.colors.muted
			)
			Gui.paint(
				view.tools[3],
				"BackgroundColor3",
				if snapLit
					then Gui.tint("selection", require(script.Parent.ui.DesignTokens).colors.selFill)
					else Gui.tint("buttonFill", Gui.colors.button)
			)
			local message = if s then s.message else actionMessage
			if s and s.deleted then
				message = "Target removed."
			elseif s and s.readonly then
				message = "Read-only: "
					.. (if message ~= "" then message else "Unsupported curve data; original preserved.")
			elseif
				message == "Saved authoring uses an accepted native approximation"
				or string.find(message, "Native value loaded as a draft.", 1, true) == 1
				or (
					(definition.id == Definitions.Brightness.id or definition.id == Definitions.Color.id)
					and message
						== "Brightness exceeds the native Color key budget at the current tolerance."
				)
			then
				message = ""
			end
			if message == "" and not soloActive then
				message = isolation.feedback()
			end
			view.setStatus(message, s)
		else
			lifeStrip.setActive(false)
		end
		settings.frame:SetAttribute("Module", module)
		settings.frame:SetAttribute("Property", definition.property)
		settings.frame:SetAttribute("EditorKind", definition.valueEditor)
		if settings.frame.Visible then
			settings.render()
			frameMetrics.settingsRenders += 1
		end
		if modules[module] then
			modules[module].render()
		end
		if editingGroup and groupEdit.chrome and groupEdit.roster and groupEdit.models then
			local roster = groupEdit.roster
			local context = {
				module = module,
				tab = definition.id,
				small = panelUi.smallLayout,
				members = groupEdit.order.members(),
				roster = roster,
				reports = groupEdit.models,
				property = definition.property,
			}
			groupEdit.targets = GroupEditTargets.fields(
				module,
				spawnEditor,
				if roster.lead then roster.lead.details or {} else {},
				colorContext.view,
				definition.id == Definitions.Brightness.id,
				textureEditor
			)
			groupEdit.chrome.render(context, railWidth, moduleTop)
			groupEdit.chrome.marks(
				GroupEditTargets.marks(
					context,
					panelRoot,
					rail,
					panelUi.buttons,
					panelUi.icons,
					groupEdit.targets
				)
			)
		end
		if quick and quick.isOpen() then
			quick.render()
		end
		theme.reconcile()
		frameMetrics.graphRenders += 1
	end
	graph.onEnd = function(cancel: boolean?)
		pendingFit = false
		pendingRefit = not cancel and preferences.refitOnRelease
		if not pendingFit and not pendingRefit then
			graph.editBefore, graph.editFocus = nil, nil
		end
	end
	graph.onMenu = function(position, event)
		templateEpoch += 1
		settings.close()
		snap.close()
		pathsPopup.close(false)
		view.hints.hide()
		menu.open(PanelScale.mapPoint(position, graph.plot, view.root), controller.session, event)
	end
	local function settleTemplateDrafts(): boolean
		wheel.finish(false)
		for _, field in inspector.fields do
			if field.box:IsFocused() or field.pending then
				if not inspector.commitDraft(field) then
					return false
				end
				field.cancel = true
				field.box:ReleaseFocus(false)
			end
		end
		return true
	end
	local function applyTemplate(preset: number | string, mirrored: boolean?): boolean
		if not settleTemplateDrafts() then
			return false
		end
		input:finish(true)
		local s = controller.session
		if not s then
			return false
		end
		if s.ending then
			s:settle()
		end
		local preserve = MouseGestures.held("preserve", input.mouseSettings, input.modifiers)
		local source = s:presetSource(preserve)
		local id = if type(preset) == "number" then "builtin:" .. preset else preset
		local doc, problem
		if Presets.describe(id) then
			doc, problem = Presets.makeId(id, definition, source, preserve, mirrored)
		elseif curveRow then
			doc, problem = curveRow.resolve(id, preserve, mirrored)
		end
		if not doc then
			s.message = problem or "Could not prepare curve preset"
			s:emit()
			return false
		end
		local applied = perform({ kind = "Replace", preset = doc })
		if applied then
			s:rememberPreset(source, preserve)
		end
		s:select({}, nil)
		return applied
	end
	curveRow = CurveRow.new(view, overlays, input, scope, {
		record = function(label, before, after)
			local function patch(expected: string, desired: string): boolean
				local ok, message = preferenceStore:patchCurveLibrary(
					preferences,
					expected,
					desired,
					function()
						return not cleaned
					end
				)
				if ok and curveRow then
					curveRow.refresh()
				end
				actionMessage, renderPending = message or "", true
				return ok
			end
			return uiHistory.record(label, function()
				return patch(after, before)
			end, function()
				return patch(before, after)
			end)
		end,
		read = function()
			return preferenceStore:readCurveLibrary(preferences)
		end,
		patch = function(expected, desired, guard)
			return preferenceStore:patchCurveLibrary(preferences, expected, desired, guard)
		end,
		generation = function()
			return templateEpoch
		end,
		getSession = getSession,
		definition = function()
			return definition
		end,
		settle = settleTemplateDrafts,
		apply = function(id, mirrored)
			return applyTemplate(id, mirrored)
		end,
		message = function(message)
			actionMessage, renderPending = message, true
			local s = getSession()
			if s then
				s.message = message
				s:emit()
			end
		end,
		context = function()
			if
				module ~= "Curves"
				or definition.valueEditor == "ColorGradient"
				or settings.frame.Visible
				or snap.frame.Visible
				or menu.frame.Visible
			then
				return nil
			end
			local s = getSession()
			return if s
				then { owner = Draft.owner(s), epoch = s.epoch, revision = s.revision, keyId = s.document.id }
				else { owner = preferenceOwner, epoch = templateEpoch, revision = 0, keyId = "curve-row" }
		end,
		available = function()
			return module == "Curves"
				and definition.valueEditor ~= "ColorGradient"
				and not settings.frame.Visible
				and not snap.frame.Visible
				and not menu.frame.Visible
		end,
	})
	local templateActions = curveRow.actions
	scope:track(view.tools[1].Activated:Connect(function()
		dispatch("FitAll")
	end))
	scope:track(view.tools[2].Activated:Connect(function()
		dispatch("FitSelection")
	end))
	local snapGesture = false
	scope:track(view.tools[3].Activated:Connect(function()
		if snapGesture then
			snapGesture = false
			return
		end
		setSnap(not preferences.snap)
	end))
	scope:track(view.tools[3].InputBegan:Connect(function(event)
		snapGesture = input:matches("snap", event, nil, view.tools[3])
		if snapGesture then
			pathsPopup.close(false)
			settings.close()
			menu.close()
			view.hints.hide()
			if snap.frame.Visible then
				snap.close()
			else
				templateEpoch += 1
				snap.open()
				snap.beginHold(event)
			end
		end
	end))
	local function resetColor()
		if not colorContext.gradient then
			return false
		end
		return colorContext.gradient.reset()
	end
	CommandRegistry.tag(view.colorReset, "Color.Reset")
	scope:track(view.colorReset.Activated:Connect(resetColor))
	scope:track(view.settings.Activated:Connect(function()
		if settings.frame.Visible then
			settings.close()
		else
			openSettings()
		end
	end))
	typing = function(): boolean
		return (modules[module] ~= nil and modules[module].typing())
			or settings.typing()
			or pathsPopup.picker.typing()
			or (colorContext.gradient ~= nil and colorContext.gradient.typing())
			or (colorContext.view ~= nil and colorContext.view.typing())
			or (creation ~= nil and creation.typing())
			or (launcherCreation ~= nil and launcherCreation.typing())
			or (quick ~= nil and quick.typing())
			or game:GetService("UserInputService"):GetFocusedTextBox() ~= nil
	end
	previewActions = PreviewActions.new({
		selection = function()
			return Selection:Get()
		end,
		guard = function()
			if cleaned then
				return false, "The editor is closed."
			end
			if RunService:IsRunning() then
				return false, "Stop Play before previewing the selection."
			end
			local scriptOk, activeScript = pcall(function()
				return game:GetService("StudioService").ActiveScript
			end)
			local focusOk, focused = pcall(function()
				return game:GetService("UserInputService"):GetFocusedTextBox()
			end)
			if not scriptOk or not focusOk then
				return false, "Studio focus information is unavailable."
			end
			if activeScript then
				return false, "Finish editing the script before previewing."
			end
			if focused or typing() or input.active or input.state == "Wheel" then
				return false, "Finish the current input before using a preview shortcut."
			end
			if input:modalBlocked() then
				return false, "Close the open menu before using a preview shortcut."
			end
			return true, nil
		end,
		settle = function()
			if not widget.Enabled or compact or (groupMode and not groupEdit.open) then
				return true
			end
			return settlement.all(module == "Emitter", "Commit")
		end,
		emit = function(roots)
			spawnPreview:setEditFocused(true)
			updatePreview(0)
			return spawnPreview:emitExplicit(roots, "StudioAction", "Selection")
		end,
		stop = function()
			stopPreview()
		end,
	})
	triggerPreview = function(name, source)
		local accepted = previewActions:trigger(name, source)
		if not accepted and previewActions.message ~= "" then
			actionMessage = previewActions.message
			spawnBinding.message = previewActions.message
			if widget.Enabled then
				renderPending = true
			end
		end
		return accepted
	end
	view.setHintFilter(function(button)
		return not input:modalBlocked(button)
			and (not menu.frame.Visible or button:IsDescendantOf(menu.frame))
			and (preferences.showTooltips or button:IsDescendantOf(settings.frame))
	end)
	panelUi.sizeInput = PanelSizeInput.new(
		panelRoot,
		input,
		scope,
		function()
			return preferences.panelScale
		end,
		setPanelSize,
		function()
			return not typing()
				and not settings.frame.Visible
				and not menu.frame.Visible
				and not snap.frame.Visible
				and not creation.frame.Visible
		end
	)
	scope:track(view.root.InputBegan:Connect(function(event: InputObject)
		if not Input.isPress(event.UserInputType) or input:isBlocked(event, view.root) then
			return
		end
		local plain = not input:modified(event)
		task.defer(function()
			local s = controller.session
			if not plain or not s or next(s.selection) == nil or not input:claimPress(event) then
				return
			end
			if s.ending then
				s:settle()
			end
			s:select({}, nil)
		end)
	end))
	panelUi.inspectorResize = require(script.Parent.ui.InspectorResize).bind(
		view.root,
		view.fields[1].box.Parent :: GuiObject,
		input,
		scope,
		function(height)
			return settingsAction("InspectorHeight", height)
		end
	)
	panelUi.smallModules = require(script.Parent.ui.SmallModules).new(
		panelRoot,
		overlays,
		input,
		scope,
		function(name, event)
			if name == "Paths" then
				return if event then pathsPopup.toggle() else togglePaths()
			elseif name == "Solo" then
				return if event then pressSolo(event) else isolate("SoloGlobal")
			elseif name == "Select" then
				return selectEmitters.request(if event then "Recall" else "Parent")
			elseif name == "New" then
				if event then
					creation.press(
						event,
						PanelScale.logicalPosition(panelUi.smallModules.button, panelRoot)
							+ Vector2.new(17, 13)
					)
				else
					creation.open(
						nil,
						PanelScale.logicalPosition(panelUi.smallModules.button, panelRoot)
							+ Vector2.new(17, 26)
					)
				end
				return creation.isOpen()
			end
			return not event and switchModule(name, true)
		end
	)
	panelUi.bodyScroll = require(script.Parent.ui.BodyScroll).bind(
		view.body,
		graph.canvas,
		input,
		scope,
		function()
			view.overflow.close()
			menu.close()
			if snap.frame.Visible then
				snap.close(false)
			end
		end
	)
	do
		local Small = require(script.Parent.ui.SmallLayout)
		local applied = ""
		local pending, deferred = false, false
		local function evaluate()
			pending = false
			if cleaned then
				return
			end
			-- A geometry read can deliver a pending Immediate resize callback.
			-- Preserve an interaction that was live on entry through this pass.
			local busyBeforeMeasure = input.active or input:pressIsLive() or typing()
			local size = PanelScale.logicalSize(panelRoot)
			local width, height = size.X, size.Y
			local reserve = (if preferences.lifeStrip then 46 else 0)
				+ (if preferences.keyShapeBar then require(script.Parent.ui.PanelLayout).shapeHeight else 0)
			local count = #view.templates
			local fingerprint =
				string.format("%.4f %.4f %d %d %d", width, height, preferences.railWidth, count, reserve)
			if fingerprint == applied then
				deferred = false
				return
			end
			local margin = if panelUi.smallLayout then 8 else 0
			local active = not Small.normalWorks(
				width - margin,
				height - margin,
				preferences.railWidth,
				count,
				preferences.inspectorHeight,
				reserve
			)
			if
				active ~= panelUi.smallLayout
				and (busyBeforeMeasure or input.active or input:pressIsLive() or typing())
			then
				deferred = true
				return
			end
			deferred, applied = false, fingerprint
			if active == panelUi.smallLayout then
				return
			end
			closeOverlays(nil, nil, "Preserve")
			wheel.clearHover()
			panelUi.smallLayout = active
			panelRoot:SetAttribute("PFXSmallLayout", active)
			view.root:SetAttribute("PFXSmallLayout", active)
			render()
		end
		panelUi.evaluateSmall = evaluate
		panelUi.requestSmall = function()
			if not pending then
				pending = true
				task.defer(evaluate)
			end
		end
		scope:track(panelRoot:GetPropertyChangedSignal("AbsoluteSize"):Connect(panelUi.requestSmall))
		scope:track(view.root:GetAttributeChangedSignal("ShapeBar"):Connect(panelUi.requestSmall))
		scope:track(view.root:GetAttributeChangedSignal("LifeStrip"):Connect(panelUi.requestSmall))
		scope:track(view.root:GetAttributeChangedSignal("PFXTemplateCount"):Connect(panelUi.requestSmall))
		scope:track(RunService.Heartbeat:Connect(function()
			if deferred and not input.active then
				panelUi.requestSmall()
			end
		end))
		panelUi.requestSmall()
	end
	do
		local marker = Gui.frame(overlays, {
			Name = "PropertyTabDropLine",
			BackgroundColor3 = Gui.tint("selectedStroke", Gui.colors.accent),
			Visible = false,
			Interactable = false,
			ZIndex = 54,
		})
		for _, button in panelUi.buttons do
			scope:track(button.InputBegan:Connect(function(event)
				if
					not Input.isButton(event, "Left")
					or not input:snapshot(event, nil, button).ctrl
					or input:isBlocked(event, button)
					or input.active
					or not input:claimPress(event)
				then
					return
				end
				local from, to = button.LayoutOrder, button.LayoutOrder
				input:blockPress(event)
				input:begin(event, tabs, function()
					to, marker.Visible = from, false
					for _, target in panelUi.buttons do
						if input:inside(target) and target ~= button then
							to = target.LayoutOrder
							local p = PanelScale.logicalPosition(target, overlays)
							local size = PanelScale.logicalSize(target)
							marker.Position = UDim2.fromOffset(p.X + (if to > from then size.X else -1), p.Y)
							marker.Size = UDim2.fromOffset(2, size.Y)
							marker.Visible = true
							break
						end
					end
				end, function(cancel)
					marker.Visible = false
					if not cancel and to ~= from then
						local order = table.clone(preferences.propertyOrder)
						local moved = table.remove(order, from)
						if moved then
							table.insert(order, to, moved)
							preferences.propertyOrder = order
							savePreferences("Reorder property tabs")
							propertyLabels()
						end
					end
				end, true, nil, nil, tabs)
			end))
		end
	end
	quick = (function()
		local names = require(script.Parent.editor.ShortcutNames)
		local function addAction(
			id: string,
			title: string,
			group: string,
			icon: string?,
			button: GuiButton?,
			run: () -> ...any,
			available: (() -> (boolean, string?))?
		)
			commands:register({
				id = id,
				title = title,
				group = group,
				icon = icon,
				kind = "action",
				shortcut = if preferences.shortcuts[id] ~= nil then id else nil,
				poll = function()
					if widget.Enabled and available then
						return available()
					end
					return widget.Enabled and (not button or button.Active), nil
				end,
				run = function()
					return run() ~= false
				end,
			})
			if button then
				commands:bind(button, id)
			end
		end
		local propertyOptions: { CommandRegistry.Option } = {}
		local propertyTargets = {}
		local propertyControls = {}
		local function selectionIsCurrent(): boolean
			return SelectionEmitters.same(groupSelection.roots, Selection:Get())
		end
		local function quickCurveContext(): (boolean, string?)
			if not widget.Enabled or cleaned then
				return false, "The editor is closed."
			elseif module ~= "Curves" or (groupMode and not groupEdit.open) then
				return false, "Open the Curves tab"
			elseif settings.frame.Visible then
				return false, "Close Settings first"
			elseif not selectionIsCurrent() then
				return false, "The selection changed. Try again."
			end
			return true, nil
		end
		local function favoriteTargets(bulk: boolean): ({ ParticleEmitter }?, string?)
			if not widget.Enabled or cleaned then
				return nil, "The editor is closed."
			end
			if RunService:IsRunning() then
				return nil, "This action is unavailable while the game runs."
			end
			if input.active or typing() or ChangeHistoryService:IsRecordingInProgress() then
				return nil, "Finish the current edit first."
			end
			-- The native selection can change before its deferred callback rebinds
			-- the panel. Hold writes until the editor knows the current selection.
			if not selectionIsCurrent() then
				return nil, "The selection changed. Try again."
			end
			local result = groupSelection.result
			local targets: { ParticleEmitter }
			local curveRoster = if not bulk
					and groupEdit.open
					and module == "Curves"
				then groupEdit.roster
				else nil
			if curveRoster and curveRoster.primary then
				targets = { curveRoster.primary }
				for _, row in curveRoster.eligible do
					if row.emitter ~= curveRoster.primary then
						table.insert(targets, row.emitter)
					end
				end
			elseif groupMode or (result and #result.members > 1) then
				if not bulk then
					return nil, "Select one emitter to apply this favorite."
				end
				if
					groupSelection.pending
					or not result
					or not SelectionEmitters.same(result.roots, Selection:Get())
				then
					return nil, "The selection changed. Try again."
				end
				local picked = groupCard.list.selection()
				targets = if #picked > 0 then picked else result.members
			else
				local target = controller.target
				if not target or not target:IsA("ParticleEmitter") then
					return nil, "Select an emitter"
				end
				targets = { target }
			end
			local eligible: { ParticleEmitter } = {}
			local firstProblem: string? = nil
			for _, target in targets do
				local problem = GroupAuthoring.blocked(target)
				if not target:IsDescendantOf(game) or TemporaryPreview.is(target) then
					problem = "The emitter moved or is temporary."
				end
				if problem then
					firstProblem = firstProblem or problem
				else
					table.insert(eligible, target)
				end
			end
			if #eligible == 0 or (curveRoster ~= nil and firstProblem ~= nil) then
				return nil, firstProblem
			end
			return eligible,
				if firstProblem then ("%d skipped (%s)"):format(#targets - #eligible, firstProblem) else nil
		end
		local function favoriteGuard(
			targets: { ParticleEmitter },
			wholeCurve: boolean?
		): (() -> boolean, () -> boolean)
			local epoch, expectedTarget, roots = groupSelection.epoch, controller.target, Selection:Get()
			local result = groupSelection.result
			local grouped = groupMode or groupEdit.open
			local curveDefinition = if wholeCurve and groupEdit.open then definition else nil
			local picked = if grouped then groupCard.list.selection() else {}
			local parents: { [ParticleEmitter]: Instance? } = {}
			for _, target in targets do
				parents[target] = target.Parent
			end
			local function contextCurrent(): boolean
				return not cleaned
					and widget.Enabled
					and not RunService:IsRunning()
					and controller.target == expectedTarget
					and groupSelection.epoch == epoch
					and SelectionEmitters.same(roots, Selection:Get())
					and (not groupEdit.open or groupEdit.current())
					and (
						not grouped
						or (
							groupSelection.result == result
							and SelectionEmitters.same(picked, groupCard.list.selection())
						)
					)
			end
			return function()
				if not contextCurrent() then
					return false
				end
				for _, target in targets do
					if
						target.Parent ~= parents[target]
						or not target:IsDescendantOf(game)
						or TemporaryPreview.is(target)
						or GroupAuthoring.blocked(target) ~= nil
					then
						return false
					end
				end
				if curveDefinition then
					if module ~= "Curves" or definition ~= curveDefinition or not groupEdit.open then
						return false
					end
					local current = GroupAuthoring.describe(
						groupEdit.order.members(),
						groupEdit.order.first(),
						curveDefinition
					)
					if #current.eligible ~= #targets then
						return false
					end
					for _, row in current.eligible do
						if parents[row.emitter] == nil then
							return false
						end
					end
				end
				return true
			end,
				contextCurrent
		end
		local favorites = FavoriteActions.new({
			plugin = pluginInstance,
			preferences = preferences,
			curves = function()
				return preferenceStore:readCurveLibrary(preferences)
			end,
			definition = function(property)
				return if property == Definitions.Brightness.property
					then Definitions.Brightness
					else propertyTargets[property]
			end,
			session = getSession,
			targets = favoriteTargets,
			guard = favoriteGuard,
			groupAuthoring = function()
				return groupEdit.open
			end,
			groupSelection = function()
				return groupMode or groupEdit.open
			end,
			textureApplied = function(id, targets)
				for _, target in targets do
					acknowledgeTextureRecent(target, id)
				end
				local saved = textureRecent.edit(function(values)
					return TextureId.push(values, id)
				end)
				if saved and not cleaned and textureEditor then
					textureEditor.refreshRecent()
				end
			end,
		})
		local quickCodec = require(script.Parent.editor.QuickFavoriteCodec)
		commands.resolve = function(id)
			if id:match("^Texture%.Flipbook") then
				ensureEditor("Texture")
				return commands.commands[id]
			end
			local target = quickCodec.target(id)
			if not target or target.kind ~= "EffectPreset" then
				return favorites.resolve(id, target)
			end
			local library = effectPresets.view
			local record = library and library.records[target.presetId]
			local classic = target.presetId == "classic"
			local removed = not classic
				and effectPresets.available
				and library ~= nil
				and not library.readonly
				and not record
			local texture, tint = effectPresets:picture(target.presetId)
			local title = if classic then "Classic" elseif record then record.name else "Effect preset"
			return {
				id = id,
				title = title,
				icon = "PresetCustom",
				thumbnail = if texture ~= "" then texture else nil,
				thumbnailTint = tint,
				kind = "action",
				group = "New",
				removed = removed,
				poll = function()
					if
						not effectPresets.available
						or (not classic and (not record or record.readonly or not record.payload))
					then
						return false, "Effect preset is unavailable."
					end
					local mode = getCreationMode()
					if record and record.payload and record.payload.group and mode == "Emitter" then
						return false, "Group presets create a Part or an Attachment."
					end
					return availableCreation(mode)
				end,
				run = function()
					local result =
						effectPresets:create(getCreationMode() :: EffectCreator.Kind, target.presetId)
					return if result.ok
						then FavoriteActions.changed("Created " .. title)
						else FavoriteActions.failure(result.message)
				end,
			}
		end
		FavoriteActions.registerEmitter(commands, spawnBinding, favoriteTargets, favoriteGuard)
		local function plainTarget(): ({ ParticleEmitter }?, string?)
			local targets, reason = favoriteTargets(false)
			if not targets or #targets ~= 1 or spawnBinding.target ~= targets[1] then
				return nil, reason or "Select one emitter."
			end
			if not spawnBinding.controlled or spawnBinding.readOnly then
				return nil, "The emitter has no editable PFX schedule."
			end
			return targets
		end
		commands:register({
			id = "Emitter.BackToPlain",
			title = "Back to plain Roblox emitter",
			group = "Emitter",
			kind = "action",
			icon = "Reset",
			poll = function()
				local targets, reason = plainTarget()
				return targets ~= nil, reason
			end,
			run = function()
				local targets, reason = plainTarget()
				if not targets then
					return FavoriteActions.failure(reason)
				end
				local current = favoriteGuard(targets)
				local epoch, revision = spawnBinding.epoch, spawnBinding.revision
				local opened = Confirm.get(input).show(
					panelRoot,
					"Back to plain Roblox emitter?",
					"Removes delay, bursts and repeats. Ctrl+Z restores them.",
					"Use plain emitter",
					function(accepted)
						if not accepted then
							return true
						end
						if
							not current()
							or spawnBinding.epoch ~= epoch
							or spawnBinding.revision ~= revision
						then
							actionNotice.show("The emitter changed. Try again.", false, nil)
							return false
						end
						local ok = spawnBinding:backToPlain()
						renderPending = true
						return ok
					end,
					"Pointer"
				)
				return if opened then { status = "Opened" } else FavoriteActions.failure()
			end,
		})
		commands:register({
			id = "Color.Reset",
			title = "Reset to white",
			group = "Color",
			kind = "action",
			icon = "Reset",
			poll = function()
				local targets, reason = favoriteTargets(true)
				return targets ~= nil, reason
			end,
			run = function()
				return favorites.resetColor()
			end,
		})
		local function colorCommandReady(): (boolean, string?)
			local ok, reason = quickCurveContext()
			if not ok then
				return false, reason
			end
			if
				not controller.colorLighting
				or (definition.id ~= Definitions.Color.id and definition.id ~= Definitions.Brightness.id)
			then
				return false, "Open Color on a selected emitter."
			end
			return true, nil
		end
		commands:register({
			id = "Color.Mode",
			title = "Color mode",
			group = "Color",
			kind = "choice",
			options = {
				{ value = "Gradient", title = "Gradient", icon = "ColorTab" },
				{ value = "Brightness", title = "Brightness curve", icon = "CurveTab" },
			},
			poll = colorCommandReady,
			value = function()
				return if definition.id == Definitions.Brightness.id then "Brightness" else "Gradient"
			end,
			run = function(_, value)
				return (value == "Gradient" or value == "Brightness") and colorContext.choose(value)
			end,
		})
		for _, property in { "LightInfluence", "LightEmission" } do
			commands:register({
				id = "Color." .. property,
				title = if property == "LightInfluence" then "Light influence" else "Light emission",
				group = "Color",
				kind = "choice",
				options = { { value = 0, title = "0" }, { value = 1, title = "1" } },
				poll = function()
					if definition.id ~= Definitions.Brightness.id then
						return false, "Open Brightness curve first."
					end
					return colorCommandReady()
				end,
				value = function()
					local model = controller.colorLighting
					local actual = model and model.readLighting()
					if not actual then
						return nil
					end
					return if property == "LightInfluence" then actual.influence else actual.emission
				end,
				run = function(_, value)
					return (value == 0 or value == 1) and colorContext.change(property, value)
				end,
			})
		end
		commands:register({
			id = "Color.Shelf.Restore",
			title = "Reset shelf",
			group = "Color",
			kind = "action",
			icon = "ShelfReset",
			poll = function()
				if not widget.Enabled or compact then
					return false, "Open Prometheus FX"
				end
				ensureColor()
				return colorContext.gradient ~= nil and colorContext.gradient.shelf.canRestore(),
					"The shelf is already at its defaults."
			end,
			run = function()
				return colorContext.gradient ~= nil and colorContext.gradient.shelf.restoreBuiltins(true)
			end,
		})

		for _, def in Definitions.product do
			table.insert(
				propertyOptions,
				{ value = def.property, title = def.property, icon = panelUi.iconNames[def.property] }
			)
			propertyControls[def.property] = panelUi.buttons[def.id]
			propertyTargets[def.property] = def
		end
		CommandRegistry.options(
			panelRoot,
			"Curve.Property",
			"Curve",
			"Curve",
			propertyControls,
			propertyOptions,
			function(value)
				switchProperty(propertyTargets[value])
				return (
					definition.property == value
					or (definition.id == Definitions.Brightness.id and value == "Color")
				) and module == "Curves"
			end,
			function()
				return if definition.id == Definitions.Brightness.id then "Color" else definition.property
			end,
			function()
				return widget.Enabled
			end
		)
		for _, name in { "Curves", "Emitter", "Texture" } do
			addAction(
				"Panel." .. name,
				name,
				"Panel",
				name,
				rail:FindFirstChild(name) :: GuiButton,
				function()
					return switchModule(name, true)
				end
			)
		end
		for name, button in shapeBar.buttons do
			addAction(name, names.labels[name], "Curve", name, button, function()
				dispatch(name)
			end, function()
				local available, reason = quickCurveContext()
				if not available then
					return false, reason
				end
				if definition.valueEditor == "ColorGradient" then
					return false, "Not for colors"
				end
				local state = ShapeSelection.read(controller.session)
				if state.total == 0 then
					return false, "No keys selected"
				end
				return ShapeSelection.enabled(state, name), state.reason
			end)
		end
		commands:register({
			id = "Emitter.TogglePaths",
			title = "Paths",
			group = "Panel",
			kind = "toggle",
			icon = "Paths",
			shortcut = "TogglePaths",
			value = paths.on,
			poll = function()
				if paths.on() then
					return true
				end
				local available, reason = paths.canShow()
				if not available then
					return false, reason
				end
				if not controller.target and not groupMode then
					return false, "Select an emitter to see its paths."
				end
				return true
			end,
			run = togglePaths,
		})
		commands:bind(pathsButton, "Emitter.TogglePaths")
		addAction("NewEffect", "New effect", "Panel", "New", creation.button, function()
			creation.open()
		end)
		addAction(
			"SelectEmitters",
			"Select emitters",
			"Panel",
			"SelectEmitters",
			selectEmitters.button,
			function()
				return selectEmitters.request("Parent")
			end
		)
		for i, id in { "FitAll", "FitSelection" } do
			addAction(id, names.labels[id], "Curve", id, view.tools[i], function()
				if not actionAllowed(id) then
					return false
				end
				dispatch(id)
				return true
			end, function()
				local available, reason = quickCurveContext()
				if not available then
					return false, reason
				end
				if not controller.session or controller.session.deleted then
					return false, "Select an emitter"
				end
				return view.tools[i].Active, nil
			end)
		end
		commands:register({
			id = "New.Classic",
			title = "New · Classic",
			group = "Panel",
			kind = "action",
			icon = "New",
			poll = function()
				return availableCreation(getCreationMode())
			end,
			run = function()
				return createEffect(getCreationMode() :: EffectCreator.Kind, "classic").ok
			end,
		})
		commands:register({
			id = "DeleteKeys",
			title = "Delete selected keys",
			group = "Curve",
			kind = "action",
			poll = function()
				local available, reason = quickCurveContext()
				if not available then
					return false, reason
				end
				local s = controller.session
				if not s or not next(s.selection) then
					return false, "No keys selected"
				end
				local source = s.document.source
				local curve = source.channels[if source.kind == "ColorGradient" then "r" else "value"]
				if not curve then
					return false, "No keys selected"
				end
				local count = 0
				for _, key in curve.keys do
					if s.selection[key.id] then
						count += 1
					end
				end
				if count == 0 then
					return false, "No keys selected"
				end
				if count == #curve.keys then
					return false,
						if source.kind == "ColorGradient"
							then "The last color stop cannot be deleted"
							else "The last key cannot be deleted"
				end
				return s:isEditable(), s.message
			end,
			run = function()
				local s = controller.session
				return s ~= nil and perform({ kind = "Delete", ids = s.selection })
			end,
		})
		addAction("OpenSettings", "Settings", "Panel", "Settings", view.settings, openSettings)
		addAction("SoloGlobal", names.labels.SoloGlobal, "Panel", "Solo", soloButton, function()
			return isolate("SoloGlobal")
		end)
		addAction("EmitSelection", names.labels.EmitSelection, "Emitter", "Emit", nil, function()
			return triggerPreview("EmitSelection", "Local")
		end)
		commands:register({
			id = "Emitter.Transport.emit",
			title = "Emit",
			group = "Emitter",
			kind = "action",
			icon = "Emit",
			poll = function()
				local targets, reason = favoriteTargets(true)
				if not targets then
					return false, reason
				end
				local ready, why = canPreview()
				return ready, if ready then nil else why or "This stream uses Roblox Enabled and Rate."
			end,
			run = function()
				local targets = favoriteTargets(true)
				if not targets or not canPreview() then
					return false
				end
				if not settleCurves() or (spawnEditor and not spawnEditor.settle()) then
					return false
				end
				spawnPreview:setEditFocused(true)
				updatePreview(0)
				return if groupMode
					then spawnPreview:emitExplicit(targets, "Panel", "Selection")
					else spawnPreview:playExplicit(false)
			end,
		})
		commands:register({
			id = "Emitter.Transport.stop",
			title = "Stop",
			group = "Emitter",
			kind = "action",
			icon = "Stop",
			poll = function()
				return spawnPreview:canStop(), "No preview to stop."
			end,
			run = function()
				stopPreview()
				return true
			end,
		})
		-- With no Explorer selection Quick Favorites can still turn off the
		-- running Loop. The editor header always belongs to its bound layer.
		local function quickLoop(): boolean
			return (#groupSelection.roots == 0 and spawnPreview.live) or transport.currentLoop()
		end
		local function canLoop(): (boolean, string?)
			if quickLoop() then
				return true, nil
			end
			local targets, reason = favoriteTargets(true)
			if not targets then
				return false, reason
			end
			local ready, why = canPreview()
			return ready, if ready then nil else why or "This stream uses Roblox Enabled and Rate."
		end
		commands:register({
			id = "Emitter.Transport.replay",
			title = "Loop",
			group = "Emitter",
			kind = "toggle",
			icon = "Repeat",
			value = quickLoop,
			poll = canLoop,
			run = function()
				if not canLoop() or not settleCurves() or (spawnEditor and not spawnEditor.settle()) then
					return false
				end
				updatePreview(0)
				if #groupSelection.roots == 0 and spawnPreview.live then
					return spawnPreview:replayExplicit(false)
				end
				return transport.setCurrentLoop(not transport.currentLoop())
			end,
		})
		commands:register({
			id = "Emitter.Game.code",
			title = "Game code",
			group = "Emitter",
			kind = "action",
			icon = "GameCode",
			poll = function()
				if not widget.Enabled or cleaned then
					return false, "The editor is closed."
				elseif input.active or typing() then
					return false, "Finish the current edit first."
				elseif not selectionIsCurrent() then
					return false, "The selection changed. Try again."
				elseif groupMode or (groupSelection.result and #groupSelection.result.members > 1) then
					return false, "Select one emitter to see its game code."
				elseif not controller.target or not controller.target.Parent then
					return false, "Select a ParticleEmitter."
				end
				return true, nil
			end,
			run = function()
				if settings.frame.Visible then
					settings.close()
				end
				if module ~= "Emitter" then
					switchModule("Emitter")
				end
				if module ~= "Emitter" or not spawnEditor then
					return false
				end
				if spawnEditor.popover.frame.Visible then
					return { status = "Unchanged" }
				end
				if not spawnEditor.openGameCode() then
					return false
				end
				return { status = "Opened", undo = false }
			end,
		})
		commands:register({
			id = "Texture.OpenFromDisk",
			title = "Open from disk",
			group = "Texture",
			kind = "action",
			poll = function()
				return widget.Enabled and not RunService:IsRunning() and not typing(),
					"Finish the current edit first."
			end,
			run = function()
				return switchModule("Texture")
					and module == "Texture"
					and textureEditor ~= nil
					and textureEditor.controller.importFiles()
			end,
		})
		commands:register({
			id = "Snap",
			title = "Snap",
			group = "Curve",
			icon = "Snap",
			kind = "toggle",
			poll = function()
				return view.tools[3].Active, nil
			end,
			value = function()
				return preferences.snap
			end,
			run = function()
				setSnap(not preferences.snap)
				return true
			end,
		})
		commands:bind(view.tools[3], "Snap")
		local railCommands: { [string]: string } = {
			Curves = "Panel.Curves",
			Emitter = "Panel.Emitter",
			Texture = "Panel.Texture",
			Paths = "Emitter.TogglePaths",
			Solo = "SoloGlobal",
			Select = "SelectEmitters",
			New = "NewEffect",
		}
		for name, id in railCommands do
			local label = rail:FindFirstChild(name .. "Label")
			if label and label:IsA("TextLabel") then
				commands:bind(label, id)
				label:SetAttribute("PFXRailSlot", name)
			end
		end
		local model = require(script.Parent.editor.QuickMenu).new(commands, {
			read = function()
				return preferenceStore:readQuickMenu(preferences)
			end,
			patch = function(before, after)
				return preferenceStore:patchQuickMenu(preferences, before, after)
			end,
			record = uiHistory.record,
		})
		return require(script.Parent.ui.QuickMenuView).new(panelRoot, scope, input, model, {
			hint = view.hint,
			turnOnQuickAdd = function(): boolean
				return settingsAction(
					"MouseGesture",
					{ id = "quickAdd", value = MouseGestures.defaults.quickAdd }
				)
			end,
			scopeLabel = function(): string?
				local result = groupSelection.result
				if not result or #result.members < 2 then
					return nil
				end
				local picked = #groupCard.list.selection()
				return if picked > 0
					then ("%d of %d selected"):format(picked, #result.members)
					else ("%d emitters"):format(#result.members)
			end,
			snapshot = function()
				favorites.refresh()
				for _, item in model.data.items do
					if
						type(item) == "table"
						and type(item.id) == "string"
						and item.id:match("^New%.Preset:.+")
					then
						effectPresets:refresh()
						break
					end
				end
			end,
			contextAllowed = function(object: GuiObject, binding: CommandRegistry.Binding): boolean
				if Confirm.get(input).frame.Visible or snap.frame.Visible or settings.recordingKey() then
					return false
				end
				local inGame = spawnEditor and spawnEditor.popover
				local flipbook = if module == "Texture" and textureEditor then textureEditor.flipbook else nil
				if flipbook and flipbook.canQuick() and object:IsDescendantOf(flipbook.menu) then
					return binding.eligible
				end
				if
					binding.id == "Emitter.BackToPlain"
					and inGame
					and inGame.frame.Visible
					and inGame.plain.Visible
				then
					return object == inGame.plain or object:IsDescendantOf(inGame.plain)
				end
				local target = quickCodec.target(binding.id)
				if creation.isOpen() and target and target.kind == "EffectPreset" then
					local row = creation.presetRows[target.presetId]
					return row ~= nil
						and row.button.Visible
						and row.button.Active
						and (object == row.button or object:IsDescendantOf(row.button))
						and object ~= row.more
						and not object:IsDescendantOf(row.more)
				end
				return false
			end,
			modal = function()
				local flipbook = if module == "Texture" and textureEditor then textureEditor.flipbook else nil
				return Confirm.get(input).frame.Visible
					or creation.frame.Visible
					or snap.frame.Visible
					or settings.recordingKey()
					or (
						input:modalBlocked(settings.frame)
						and not (quick and quick.isOpen())
						and not (flipbook and flipbook.canQuick())
					)
			end,
			typing = typing,
			before = function()
				return widget.Enabled and input:inside(panelRoot)
			end,
			bindings = function()
				return preferences.shortcuts
			end,
			pick = function()
				return inputRouter and inputRouter.pick()
			end,
			notice = actionNotice.show,
			epoch = function()
				local s = controller.session
				return tostring(module)
					.. ":"
					.. tostring(groupSelection.epoch)
					.. ":"
					.. tostring(definition.id)
					.. ":"
					.. tostring(effectPresets.readSerial)
					.. ":"
					.. tostring(s and s.revision)
					.. ":"
					.. tostring(paths.on())
					.. ":"
					.. tostring(transport.currentLoop())
					.. ":"
					.. tostring(settings.frame.Visible)
			end,
			shortcut = function(command)
				if command.shortcut and openSettings() and settings.setPage("Keys") then
					settings.beginBinding(command.shortcut)
				end
			end,
			contextOptions = function(binding: CommandRegistry.Binding, picked: Instance?)
				local entries = {}
				local node = picked
				while node and node ~= rail do
					local name = node:GetAttribute("PFXRailSlot")
					if type(name) == "string" then
						local expected = railState()
						table.insert(entries, {
							title = "Hide from left column",
							plain = true,
							run = function()
								showRail(expected, name, false)
							end,
						})
						break
					end
					node = node.Parent
				end
				local name = binding.id:match("^Settings%.[^.]+%.(.+)$")
				if settings.frame.Visible and name and settings.examples.available(name) then
					table.insert(entries, {
						title = "Show example",
						plain = true,
						run = function()
							settings.examples.open(name)
						end,
					})
				end
				return entries
			end,
		})
	end)()
	input.priorityPress = function(event, hit)
		if Input.isPress(event.UserInputType) and quick.press(event, hit) then
			return true
		end
		return panelUi.inspectorResize.press(event)
			or railResize.press(event)
			or (not input:modalBlocked() and panelUi.sizeInput.press(event))
	end
	inputRouter = InputRouter.new(
		view.root,
		input,
		scope,
		shortcuts,
		typing,
		dispatch,
		{
			quickKey = function(key, shift, control, alt)
				local handled = not settings.recordingKey() and quick.key(key, shift, control, alt)
				if handled and quick.isOpen() and pathsPopup.frame.Visible then
					pathsPopup.close(false)
				end
				return handled
			end,
			historyKey = function(key, shift, control, alt)
				if not control or alt or (key ~= "Z" and key ~= "Y") or Confirm.get(input).frame.Visible then
					return false
				end
				wheel.finish(false)
				input:finish(false)
				if colorContext.gradient and not colorContext.gradient.settlePickerHistory() then
					return true
				end
				if not settleCurves() or (spawnEditor and not spawnEditor.settle()) then
					return true
				end
				if key == "Y" or shift then
					uiHistory.redo()
				else
					uiHistory.undo()
				end
				if colorContext.gradient and colorContext.gradient.picker.frame.Visible then
					local session = controller.session
					if session then
						session:historyChanged()
					end
					colorContext.gradient.syncPickerHistory()
				end
				renderPending = true
				return true
			end,
			railMove = function(event)
				local railEdge = railResize.hover(event)
				local rampEdge = colorContext.gradient and colorContext.gradient.controls.resize.hover(event)
				local fieldsEdge = panelUi.inspectorResize.hover(input:snapshot(event, "move").ctrl)
				panelUi.bodyScroll.refresh()
				return railEdge or rampEdge == true or fieldsEdge
			end,
			activity = function(event)
				if groupMode then
					local preserve = Input.isPress(event.UserInputType)
						and (
							input:inside(rail)
							or input:inside(view.settings)
							or (settings.frame.Visible and input:inside(settings.frame))
							or (pathsPopup.frame.Visible and input:inside(pathsPopup.frame))
						)
					groupCard.activity(event, preserve)
				end
				if curveRow then
					curveRow.activity(event)
				end
			end,
			creation = creation,
			moduleWheel = function(surface, sign)
				return colorContext.gradient ~= nil
					and colorContext.gradient.root.Visible
					and colorContext.gradient.scrollStops(surface, sign)
			end,
			smallWheel = function(event, _surface, sign)
				if not panelUi.smallLayout then
					return false
				end
				panelUi.bodyScroll.refresh()
				if Input.eventModifiers(event) then
					wheel.finish(false)
					return panelUi.sizeInput.route(event, panelRoot)
				end
				if module ~= "Curves" or colorContext.gradient and colorContext.gradient.root.Visible then
					return false
				end
				local kind, target = panelUi.bodyScroll.surface()
				if kind == "Graph" then
					return graph:zoomAt(sign, input:position(graph.plot))
				elseif kind == "Number" then
					return target ~= nil and wheel.route(event, target)
				end
				return false
			end,
			snap = snap.frame,
			snapAnchor = view.tools[3],
			closeSnap = snap.close,
			snapKey = snap.key,
			paths = {
				frame = pathsPopup.frame :: GuiObject,
				anchor = pathsButton :: GuiObject,
				close = pathsPopup.close,
				key = pathsPopup.key,
			},
			settings = settings.frame,
			settingsContains = settings.contains,
			settingsScaleInput = settings.scaleControls.route,
			panelScaleInput = panelUi.sizeInput.route,
			settingsExamplePress = function(event, receiver)
				return pathsPopup.picker.press(event)
					or pathsPopup.outside(event)
					or settings.examples.outside(event, receiver)
					or settings.mouseView.route(event)
			end,
			settingsControl = function(held)
				settings.scaleControls.control(held)
				panelUi.inspectorResize.hover(held)
				panelUi.bodyScroll.refresh()
			end,
			settingsAnchor = view.settings,
			settingsTyping = function()
				local box = game:GetService("UserInputService"):GetFocusedTextBox()
				return settings.typing() or (box ~= nil and box:IsDescendantOf(settings.frame))
			end,
			settingsKey = settings.key,
			settingsSearchKey = settings.searchKey,
			closeSettings = settings.acceptClose,
			menu = menu.frame,
			closeMenu = function()
				if not menu.justOpened() then
					menu.close()
				end
			end,
			closeAll = closeOverlays,
			topEscape = function()
				if textureEditor and textureEditor.closeChannelMenu() then
					return true
				end
				return groupEdit.chrome ~= nil and groupEdit.chrome.popup.close()
			end,
			modulePress = function(event)
				if groupEdit.chrome then
					groupEdit.chrome.popup.outside(widget:GetRelativeMousePosition())
				end
				if curveRow and curveRow.outside(event) then
					return true
				end
				return module == "Curves"
					and colorContext.gradient ~= nil
					and (
						colorContext.gradient.shelf.outside(event)
						or colorContext.gradient.picker.press(event)
					)
			end,
			moduleKey = function(key, event)
				if key == "Escape" and panelUi.smallModules.close() then
					return true
				end
				if
					module == "Texture"
					and textureEditor
					and textureEditor.flipbook
					and textureEditor.flipbook.key(key)
				then
					return true
				end
				if
					module == "Curves"
					and colorContext.gradient
					and colorContext.gradient.shelf.nameKey(event)
				then
					return true
				end
				if
					module == "Curves"
					and colorContext.gradient
					and colorContext.gradient.picker.key(event)
				then
					return true
				end
				if curveRow and curveRow.key(key) then
					return true
				end
				return spawnEditor ~= nil and spawnEditor.key(key)
			end,
		},
		function()
			renderPending = true
		end,
		if type(widget) == "table" then (widget :: any).container else widget,
		function()
			return frameMetrics.frames
		end
	)
	keyDiagnostics = inputRouter.describe
	local function togglePanel()
		setOpen(not preferences.panelOpen)
		if preferences.panelOpen then
			refreshSelection()
		end
	end
	scope:track(toggle.Click:Connect(togglePanel))
	widget:BindToClose(function()
		setOpen(false)
	end)
	local function reconcileWidget()
		if not cleaned and widget.Parent and widget.Enabled ~= expectedEnabled then
			if widget.Enabled then
				openEditor()
			else
				setOpen(false)
			end
		end
	end
	scope:track(widget:GetPropertyChangedSignal("Enabled"):Connect(function()
		if cleaned or widget.Enabled == expectedEnabled or reconcileQueued then
			return
		end
		reconcileQueued = true
		task.defer(function()
			reconcileQueued = false
			reconcileWidget()
		end)
	end))
	scope:track(Selection.SelectionChanged:Connect(explorerSelection.selectionChanged))
	local soloSettingsRefreshQueued = false
	local function historyChanged()
		-- Native Undo subscribers need not run in connection order. Reconcile
		-- after isolation has restored its own recorded state, once per delivery.
		if not soloSettingsRefreshQueued then
			soloSettingsRefreshQueued = true
			task.defer(function()
				soloSettingsRefreshQueued = false
				if not cleaned and preferences.showMutedInExplorer ~= isolation.explorerNames() then
					preferences.showMutedInExplorer = isolation.explorerNames()
					savePreferences()
					renderPending = true
				end
			end)
		end
		spawnBinding:refresh()
		graph:stopFeedback()
		local s = controller.session
		if s then
			input:finish(true)
		end
		if s and s:historyChanged() then
			pendingFit, pendingRefit = false, false
			pendingNormalize = false
			graph.editBefore = nil
			graph.editFocus = nil
		end
	end
	scope:track(ChangeHistoryService.OnUndo:Connect(historyChanged))
	scope:track(ChangeHistoryService.OnRedo:Connect(historyChanged))
	panelScale.onChange(function()
		if cleaned then
			return
		end
		Icons.refresh(panelRoot)
		panelUi.requestSmall()
		graph.gridDirty = true
		renderPending = true
	end)
	scope:track(RunService.Heartbeat:Connect(function(dt)
		local callbackStart = os.clock()
		if paths.on() then
			paths.sync()
		end
		local previewProblem = previewActions.message
		previewActions:tick()
		if previewActions.message ~= previewProblem and previewActions.message ~= "" then
			actionMessage, spawnBinding.message = previewActions.message, previewActions.message
			if widget.Enabled then
				renderPending = true
			end
		end
		updatePreview(dt, true)
		groupSelection:tick()
		table.clear(keyboardResults)
		preferenceStore:tick()
		if not widget.Enabled then
			graph:cancelGeometry()
			wheel.tick()
			return
		end
		if
			module == "Emitter"
			and (not groupMode or groupEdit.open)
			and (preferences.effectTimer or preferences.emitterTimeline)
			and spawnEditor
		then
			spawnEditor.tickTimer(dt)
		end
		local frameStart = os.clock()
		local s = controller.session
		if s then
			s:flush()
			if selectionSessions.releaseDeleted() then
				refreshSelection()
				s = controller.session
			end
		end
		if pendingRefit and not input.active and (not s or not s.operation) then
			pendingRefit = false
			if not pendingFit and not pendingNormalize then
				graph:refitEdges()
			end
		end
		if (pendingFit or pendingNormalize) and not input.active and (not s or not s.operation) then
			local explicit = pendingNormalize
			pendingFit = false
			pendingNormalize = false
			if
				not s
				or not s.compiled
				or (s.compiled.status ~= "Rejected" and s.compiled.status ~= "Unsupported")
			then
				graph:fit(false, not explicit)
			else
				graph.editBefore = nil
				graph.editFocus = nil
			end
		end
		if
			renderPending
			or (module == "Curves" and graph.geometryWork ~= nil and graph.geometryWork.worker:pending())
		then
			render()
		end
		wheel.tick()
		frameMetrics.frames += 1
		frameMetrics.lastMs = (os.clock() - frameStart) * 1000
		local sample = (frameMetrics.frames - 1) % 256 + 1
		frameMetrics.times[sample] = frameMetrics.lastMs
		frameMetrics.callbackTimes[sample] = (os.clock() - callbackStart) * 1000
	end))
	local previewStudioActions: { [string]: PluginAction } = {}
	for _, name in
		{
			"DeleteKeys",
			"FitAll",
			"FitSelection",
			"ToggleSnap",
			"Refresh",
			"Normalize",
			"Auto",
			"Break",
			"Linear",
			"Constant",
			"Weighted",
			"PlayEmitter",
		}
	do
		local action = pluginInstance:CreatePluginAction(
			Identity.idPrefix .. definition.id .. "." .. name,
			Identity.displayPrefix .. (if name == "PlayEmitter" then "Emit selection" else name),
			if name == "PlayEmitter"
				then "Assign / in Customize Shortcuts to preview the Explorer selection."
				else "Assign a shortcut in Studio",
			"",
			true
		)
		scope:own(action)
		if name == "PlayEmitter" then
			previewStudioActions.EmitSelection = action
		end
		scope:track(action.Triggered:Connect(function()
			if name == "PlayEmitter" then
				triggerPreview("EmitSelection", "Studio")
				return
			end
			if
				not widget.Enabled
				or not actionAllowed(name)
				or typing()
				or not shortcuts.focused
				or not (shortcuts.hovered or shortcuts.owned)
			then
				return
			end
			if name == "DeleteKeys" and controller.session then
				perform({ kind = "Delete", ids = controller.session.selection })
			elseif name == "ToggleSnap" then
				setSnap(not preferences.snap)
			elseif name == "Refresh" then
				refresh()
			else
				dispatch(name)
			end
		end))
	end
	previewStudioActions.StopPreview = pluginInstance:CreatePluginAction(
		Identity.idPrefix .. "StopPreview",
		Identity.displayPrefix .. "Stop preview",
		"Stop the active PFX preview and cancel Replay.",
		"",
		true
	)
	scope:own(previewStudioActions.StopPreview)
	scope:track(previewStudioActions.StopPreview.Triggered:Connect(function()
		triggerPreview("StopPreview", "Studio")
	end))
	local quickStudioAction = pluginInstance:CreatePluginAction(
		Identity.idPrefix .. "OpenQuickMenu",
		Identity.displayPrefix .. "Open Quick Favorites",
		"Assign a Studio shortcut to open Quick Favorites over the editor without clicking first.",
		"",
		true
	)
	scope:own(quickStudioAction)
	scope:track(quickStudioAction.Triggered:Connect(function()
		-- The widget's own keyboard route is authoritative while it has focus.
		if not shortcuts.focused and not cleaned and not compact and not quick.isOpen() then
			if quick.open() and pathsPopup.frame.Visible then
				pathsPopup.close(false)
			end
		end
	end))
	local isolationActions = {}
	for _, entry in
		{
			{ "SoloGlobal", "Solo selected emitters", "Ctrl+Alt+S" },
			{ "RestoreEmitters", "Unmute all emitters", "Ctrl+Alt+Shift+S" },
		}
	do
		local name = entry[1]
		local action = pluginInstance:CreatePluginAction(
			Identity.idPrefix .. name,
			Identity.displayPrefix .. entry[2],
			"Assign " .. entry[3] .. " in Customize Shortcuts for Explorer use",
			"",
			true
		)
		isolationActions[name] = action
		scope:own(action)
		scope:track(action.Triggered:Connect(function()
			if cleaned or typing() or input:modalBlocked() then
				return
			end
			keyboardIsolation(name)
		end))
	end
	local function dispose()
		cleaned, preferenceOwner.closed = true, true
		local problem: string? = nil
		for _, release in
			{
				function()
					Draft.finishNumbers(physicalHost)
					closeOverlays(nil, true)
					input:finish(true)
				end,
				function()
					previewActions:close()
				end,
				function()
					if spawnPreview then
						spawnPreview:close()
					end
				end,
				function()
					if textureEditor then
						textureEditor.close()
					end
				end,
				function()
					spawnBinding:close(true)
				end,
				groupEdit.clear,
				function()
					copies.finish()
				end,
				function()
					runtimeController:close(true)
				end,
				function()
					isolation.close(true)
				end,
				function()
					badgeService.destroy()
				end,
				function()
					groupSelection:close()
				end,
				function()
					controller:close()
					controller.target, graph.session = nil, nil
				end,
				function()
					effectPresets:close()
				end,
				function()
					preferenceStore:close()
				end,
				function()
					inputRouter.destroy()
				end,
				function()
					input:clearFence()
					launcherInput:finish(true)
					launcherInput:clearFence()
					graph:stopFeedback()
				end,
				function()
					scope:destroy()
				end,
			}
		do
			local released, issue = pcall(release :: () -> any)
			if not released then
				problem = problem or ErrorText.clean(issue)
			end
		end
		return {
			connections = scope:connectedCount(),
			destroyed = widget.Parent == nil and toolbar.Parent == nil,
			error = problem,
		}
	end
	local function cleanup()
		if cleaned then
			return {
				connections = scope:connectedCount(),
				destroyed = widget.Parent == nil and toolbar.Parent == nil,
			}
		end
		local function refused(problem: string)
			actionMessage = problem
			renderPending = true
			return { connections = scope:connectedCount(), destroyed = false, error = problem }
		end
		Draft.finishNumbers(physicalHost)
		input:finish(true)
		if not spawnBinding:finish(true) then
			return refused(spawnBinding.message)
		end
		local copied, copyError = copies.finish()
		if not copied then
			return refused(copyError or "Could not finish Place Copy history.")
		end
		if not runtimeController:finish() then
			return refused(runtimeController.message)
		end
		local isolated, isolationError = isolation.close()
		if not isolated then
			return refused(isolationError)
		end
		return dispose()
	end
	unload = function()
		local ok, result = pcall(cleanup)
		local failure = if ok then result.error else ErrorText.clean(result)
		if not ok or not result.destroyed then
			failure = dispose().error or failure
		end
		if failure then
			warn(Identity.name .. ": " .. failure)
		end
	end
	if firstOpenForBuild then
		savePreferences(nil, { lastOpenedBuild = true })
		if cleaned then
			return
		end
	end
	reconcileWidget()
	if widget.Enabled then
		refreshSelection()
	else
		setOpen(false, true)
	end
	render()
	return {
		service = service,
		uiHistory = uiHistory,
		quickMenu = quick,
		quickStudioAction = quickStudioAction,
		paths = paths,
		pathsPopup = pathsPopup,
		pathsCard = pathsPopup.themeCard,
		changeRailVisibility = toggleRail,
		restoreRail = restoreRail,
		commandRegistry = commands,
		isolation = isolation,
		isolate = isolate,
		keyboardIsolation = keyboardIsolation,
		isolationActions = isolationActions,
		perform = perform,
		actionAllowed = actionAllowed,
		createEffect = createEffect,
		creationMenu = creation,
		effectPresets = effectPresets,
		launcherCreationMenu = launcherCreation,
		switchProperty = switchProperty,
		setColorMode = colorContext.choose,
		setColorLighting = colorContext.change,
		getBrightnessView = function()
			return colorContext.view
		end,
		switchModule = switchModule,
		getColorEditor = function()
			return colorContext.gradient
		end,
		getTextureEditor = function()
			return textureEditor
		end,
		getSpawnEditor = function()
			return spawnEditor
		end,
		getEmitterLayout = function()
			return preferences.emitterLayout
		end,
		spawnBinding = spawnBinding,
		previewActions = previewActions,
		triggerPreview = triggerPreview,
		previewStudioActions = previewStudioActions,
		groupSelection = groupSelection,
		groupCard = groupCard,
		groupAuthoring = function()
			return groupEdit.roster, groupEdit.chrome, groupEdit.metrics, groupEdit.gesture
		end,
		isGroup = function()
			return groupMode
		end,
		theme = theme,
		spawnPreview = spawnPreview,
		selectEmitters = selectEmitters,
		mutedBadges = badgeService,
		runtimeInstaller = runtimeController,
		autoGameScript = autoScript,
		widget = widget,
		panelRoot = panelRoot,
		panelScale = panelScale,
		panelSizeInput = panelUi.sizeInput,
		smallLayout = panelUi,
		panelNotice = panelNotice,
		setPanelSize = setPanelSize,
		launcher = launcherRoot,
		root = view.root,
		graph = graph,
		fields = inspector.fields,
		inspector = inspector,
		scope = scope,
		controls = {
			togglePanel = toggle,
			restoreEmitters = bannerRestore,
			toolbarCreates = toolbarCreates,
			soloEmitters = soloButton,
			pressSolo = pressSolo,
			fitAll = view.tools[1],
			fitSelection = view.tools[2],
			snap = view.tools[3],
			settings = view.settings,
			shapeBar = shapeBar,
			lifeStrip = lifeStrip,
			templates = view.templates,
			applyTemplate = applyTemplate,
			templateActions = templateActions,
			curveRow = curveRow,
		},
		getSession = getSession,
		frameMetrics = frameMetrics,
		wheel = wheel,
		getTarget = function()
			return controller.target
		end,
		bind = bind,
		refresh = refresh,
		-- Compatibility for native harness callers that explicitly bind a fixture target.
		setPinned = function(value: boolean)
			if not value then
				refreshSelection()
			end
		end,
		setSnap = setSnap,
		setOpen = setOpen,
		openEditor = openEditor,
		togglePanel = togglePanel,
		cleanup = cleanup,
		exportClean = exportClean,
		snapPopover = snap,
		keyMenu = menu,
		settingsView = settings,
		rangeNotice = { frame = rangeNotice, text = rangeText, button = rangeMove, move = moveRange },
		narrowPanel = narrowPanel,
		editorView = view,
		openSettings = openSettings,
		preferences = preferences,
		preferenceKey = PreferenceStore.key,
		shortcutController = shortcuts,
		inputRouter = inputRouter,
		railResize = railResize,
		hints = view.hints,
		dispatch = dispatch,
		normalizeStatus = normalizeStatus,
		refreshSelection = refreshSelection,
		render = render,
	}
end
return App
