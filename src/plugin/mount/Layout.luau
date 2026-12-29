--!strict
-- The empty panel: theme, button column, tabs and the state every page starts from.
local FitAccuracy = require(script.Parent.Parent.editor.FitAccuracy)
local Gui = require(script.Parent.Parent.ui.Gui)
local ThemeRegistry = require(script.Parent.Parent.ui.ThemeRegistry)
local EditorView = require(script.Parent.Parent.ui.EditorView)
local PanelSizeNotice = require(script.Parent.Parent.ui.PanelSizeNotice)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local TextureId = require(script.Parent.Parent.studio.TextureId)
local GroupAuthoring = require(script.Parent.Parent.studio.GroupAuthoring)
local ActionNotice = require(script.Parent.Parent.ui.ActionNotice)
local Context = require(script.Parent.Context)

local Layout = {}

-- Applies the theme and builds the empty panel, the button column and the tab bar.
function Layout.create(app: Context.Context)
	local scope = app.scope
	local preferences = app.preferences
	local widget = app.widget
	local panelRoot = app.panelRoot
	local uiHost = app.uiHost

	local theme = ThemeRegistry.new(
		if type(widget) == "table" then (widget :: any).container else widget,
		preferences.themeTint,
		nil,
		true
	)
	app.theme = theme
	theme.setAccent(preferences.accent, preferences.accentCustom)
	theme.setLightBrightness(preferences.lightBrightness)
	theme.setMode(preferences.themeMode)

	scope:addCleanup(theme.close)

	-- At 200% an odd physical width can leave a 1px rounding seam between the left
	-- column and the page. Paint the scaled root after ThemeRegistry mounts so both
	-- the seam and SmallTopBar follow Dark custom tints, Light and Studio themes.
	Gui.paint(panelRoot, "BackgroundColor3", Gui.tint("panel", Gui.colors.panel))
	app.panelNotice = PanelSizeNotice.new(panelRoot, scope)

	local function resolveAccuracy()
		if
			app.originalDefinition.id == Definitions.Color.id
			or app.originalDefinition.id == Definitions.Brightness.id
		then
			preferences.tolerance = app.originalDefinition.absoluteTolerance
			return
		end

		local absolute, relative = FitAccuracy.resolve(
			app.originalDefinition,
			preferences.fitModes[app.definition.id] or "Normal",
			preferences.tolerances[app.definition.id]
		)

		app.definition.absoluteTolerance, app.definition.relativeTolerance =
			absolute or app.originalDefinition.absoluteTolerance,
			relative or app.originalDefinition.relativeTolerance
		preferences.tolerance = app.definition.absoluteTolerance
	end
	app.resolveAccuracy = resolveAccuracy

	resolveAccuracy()
	local view = EditorView.new(uiHost, app.definition.property, scope)
	app.view = view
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
	app.overlays = overlays
	overlays:SetAttribute("PFXWheelPassThrough", true)
	overlays:SetAttribute("PFXPressPassThrough", true)

	app.actionNotice = ActionNotice.new(overlays, scope)
	view.root:SetAttribute("InspectorHeight", preferences.inspectorHeight)
	view.root.Position = UDim2.fromOffset(preferences.railWidth, 32)
	view.root.Size = UDim2.new(1, -preferences.railWidth, 1, -32)

	app.rail = Gui.frame(uiHost, {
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
	app.tabs = tabs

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

	app.panelUi = panelUi

	panelUi.grid.SortOrder = Enum.SortOrder.LayoutOrder
	panelUi.grid.CellPadding = UDim2.fromOffset(2, 0)
	panelUi.grid.FillDirectionMaxCells = #Definitions.product
	panelUi.grid.Parent = tabs
	panelUi.padding.Parent = tabs
end

-- Sets the starting state. The parts created later fill in the empty fields.
function Layout.reset(app: Context.Context)
	app.module = "Curves"
	app.actionMessage = ""
	app.compact = false
	app.templateEpoch = 0
	app.curveRow = nil
	app.colorContext = {}
	app.textureEditor = nil

	local textureRecent = TextureId.store(app.pluginInstance)
	app.textureRecent = textureRecent
	app.bindTextureRecent, app.acknowledgeTextureRecent = require(
		script.Parent.Parent.studio.TextureRecentObserver
	).new(app.scope, textureRecent, function()
		return app.widget.Enabled and not app.compact
	end, function()
		if app.textureEditor then
			app.textureEditor.refreshRecent()
		end
	end)

	app.spawnEditor = nil
	app.spawnPreview = nil
	app.groupSelection = nil
	app.paths = nil
	app.pathsPopup = nil
	app.groupCard = nil
	app.groupMode = false

	app.groupEdit = {
		order = GroupAuthoring.order(),
		open = false,
		gesture = false,
		metrics = { reads = {}, elapsedMs = 0, updates = 0 },
	}

	app.spawnCommitted = nil
	app.previewActions = nil
	app.runtimeController = nil
	app.inputRouter = nil
	app.railResize = nil

	app.modules = {}

	app.creation = nil
	app.launcherCreation = nil
	app.selectEmitters = nil
	app.cachedTarget = nil
	app.cachedViews = {}
end

return Layout
