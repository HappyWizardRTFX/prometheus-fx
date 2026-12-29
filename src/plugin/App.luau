--!strict
local Types = require(script.Parent.Shared.Types)
local Context = require(script.Parent.mount.Context)
local Window = require(script.Parent.mount.Window)
local Layout = require(script.Parent.mount.Layout)
local Navigation = require(script.Parent.mount.Navigation)
local SoloControls = require(script.Parent.mount.SoloControls)
local Saving = require(script.Parent.mount.Saving)
local ExplorerBridge = require(script.Parent.mount.ExplorerBridge)
local Editing = require(script.Parent.mount.Editing)
local Runtime = require(script.Parent.mount.Runtime)
local Preview = require(script.Parent.mount.Preview)
local SettingsWindow = require(script.Parent.mount.SettingsWindow)
local Popups = require(script.Parent.mount.Popups)
local GroupEditing = require(script.Parent.mount.GroupEditing)
local TextureEditor = require(script.Parent.mount.TextureEditor)
local EmitterEditor = require(script.Parent.mount.EmitterEditor)
local Editors = require(script.Parent.mount.Editors)
local ColorEditing = require(script.Parent.mount.ColorEditing)
local PanelVisibility = require(script.Parent.mount.PanelVisibility)
local SelectionFlow = require(script.Parent.mount.SelectionFlow)
local Creation = require(script.Parent.mount.Creation)
local PathControls = require(script.Parent.mount.PathControls)
local Rail = require(script.Parent.mount.Rail)
local CurveActions = require(script.Parent.mount.CurveActions)
local SettingsActions = require(script.Parent.mount.SettingsActions)
local Diagnostics = require(script.Parent.mount.Diagnostics)
local Projection = require(script.Parent.mount.Projection)
local PanelRendering = require(script.Parent.mount.PanelRendering)
local CurveRendering = require(script.Parent.mount.CurveRendering)
local Rendering = require(script.Parent.mount.Rendering)
local CurveControls = require(script.Parent.mount.CurveControls)
local PreviewCommands = require(script.Parent.mount.PreviewCommands)
local SmallPanel = require(script.Parent.mount.SmallPanel)
local CommandHelpers = require(script.Parent.mount.CommandHelpers)
local FavoriteCommands = require(script.Parent.mount.FavoriteCommands)
local ColorCommands = require(script.Parent.mount.ColorCommands)
local PanelCommands = require(script.Parent.mount.PanelCommands)

local QuickMenu = require(script.Parent.mount.QuickMenu)
local KeyRouting = require(script.Parent.mount.KeyRouting)
local Lifecycle = require(script.Parent.mount.Lifecycle)
local StudioActions = require(script.Parent.mount.StudioActions)
local Interface = require(script.Parent.mount.Interface)

local App = {}

function App.mount(
	pluginInstance: Plugin,
	originalDefinition: Types.PropertyDefinition,
	buildId: string,
	widgetInfo: DockWidgetPluginGuiInfo?
)
	local app = Context.new(pluginInstance, originalDefinition, buildId, widgetInfo)

	-- The window and its parts
	Window.create(app)

	if app.scope.destroyed then
		return
	end

	Layout.create(app)
	Layout.reset(app)
	Navigation.create(app)
	Navigation.createGraph(app)
	SoloControls.createBanner(app)

	-- Preferences and Undo
	Saving.create(app)
	Saving.connectHistory(app)
	Saving.connectPalettes(app)

	-- Studio: Explorer, the emitter, the runtime and the preview
	ExplorerBridge.create(app)
	Editing.create(app)
	Runtime.create(app)
	Preview.create(app)
	Preview.createGroupCard(app)

	-- Settings and other small windows
	SettingsWindow.prepare(app)
	SettingsWindow.create(app)
	Navigation.fitLabels(app)
	Popups.create(app)
	Popups.connect(app)

	-- Editors
	GroupEditing.create(app)
	GroupEditing.connect(app)
	TextureEditor.create(app)
	EmitterEditor.create(app)
	Editors.create(app)
	Editors.switchModule(app)
	ColorEditing.create(app)

	-- Opening the panel and following the selection
	Navigation.connect(app)
	PanelVisibility.create(app)
	SelectionFlow.create(app)
	SelectionFlow.connect(app)

	-- Buttons around the editor
	Creation.create(app)
	Creation.createToolbar(app)
	SoloControls.create(app)
	SoloControls.createButton(app)
	Creation.createMenu(app)
	PathControls.create(app)
	Rail.create(app)
	Rail.connect(app)

	-- What the buttons and keys do
	CurveActions.create(app)
	CurveActions.createDispatch(app)
	CurveActions.createRangeNotice(app)
	SettingsActions.create(app)
	Diagnostics.create(app)

	-- Drawing
	Projection.create(app)
	PanelRendering.create(app)
	CurveRendering.create(app)
	Rendering.create(app)

	-- Curve controls and the small panel
	CurveControls.create(app)
	CurveControls.connect(app)
	PreviewCommands.create(app)
	SmallPanel.create(app)
	SmallPanel.connect(app)

	-- Commands for Quick Menu, the keyboard and Studio
	CommandHelpers.create(app)
	FavoriteCommands.create(app)
	FavoriteCommands.connect(app)
	ColorCommands.register(app)
	PanelCommands.register(app)
	PanelCommands.registerCurveTools(app)
	PreviewCommands.register(app)
	PanelCommands.registerRail(app)
	QuickMenu.create(app)
	KeyRouting.create(app)

	-- Updates in every frame, and closing
	Lifecycle.create(app)
	Lifecycle.connectFrame(app)
	StudioActions.create(app)
	Lifecycle.connectClose(app)

	if app.cleaned then
		return
	end

	return Interface.create(app)
end

return App
