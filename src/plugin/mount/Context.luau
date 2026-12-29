--!strict
-- Everything the parts of the mounted panel share. App.mount creates one Context
-- and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Many fields change while the panel is open, and
-- a copy kept in a local variable would go stale.
local AccuracySession = require(script.Parent.Parent.editor.EditorSession)
local ActionHistory = require(script.Parent.Parent.studio.ActionHistory)
local ActionNotice = require(script.Parent.Parent.ui.ActionNotice)
local CommandRegistry = require(script.Parent.Parent.editor.CommandRegistry)
local Commands = require(script.Parent.Parent.editor.Commands)
local CreateEffectMenu = require(script.Parent.Parent.ui.CreateEffectMenu)
local EditorService = require(script.Parent.Parent.editor.EditorService)
local EditorView = require(script.Parent.Parent.ui.EditorView)
local EffectCreator = require(script.Parent.Parent.studio.EffectCreator)
local EffectPresets = require(script.Parent.Parent.studio.EffectPresets)
local EmitterIsolation = require(script.Parent.Parent.studio.EmitterIsolation)
local Graph = require(script.Parent.Parent.ui.GraphView)
local Help = require(script.Parent.Parent.ui.HelpContent)
local Input = require(script.Parent.Parent.ui.InputAdapter)
local LightPalette = require(script.Parent.Parent.ui.LightPalette)
local MutedBadges = require(script.Parent.Parent.studio.MutedBadges)
local NormalizePolicy = require(script.Parent.Parent.editor.NormalizePolicy)
local PanelScale = require(script.Parent.Parent.ui.PanelScale)
local PreferenceProjection = require(script.Parent.Parent.studio.PreferenceProjectionController)
local PreferenceStore = require(script.Parent.Parent.studio.PreferenceStore)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local RailLayout = require(script.Parent.Parent.editor.RailLayout)
local Scope = require(script.Parent.Parent.ui.Scope)
local Shortcuts = require(script.Parent.Parent.editor.ShortcutController)
local SpawnBinding = require(script.Parent.Parent.studio.SpawnBinding)
local SpawnCopies = require(script.Parent.Parent.studio.SpawnCopies)
local Target = require(script.Parent.Parent.studio.TargetController)
local TextureId = require(script.Parent.Parent.studio.TextureId)
local ThemeRegistry = require(script.Parent.Parent.ui.ThemeRegistry)
local Types = require(script.Parent.Parent.Shared.Types)

local Context = {}

-- The Curves, Emitter and Texture pages.
export type Page = {
	root: GuiObject,
	render: () -> (),
	typing: () -> boolean,
	fit: (() -> ())?,
}

export type FrameMetrics = {
	selectionEvents: number,
	selectionHandlingMs: number,
	frames: number,
	lastMs: number,
	renders: number,
	settingsRenders: number,
	graphRenders: number,
	times: { number },
	callbackTimes: { number },
}

-- The property tabs and the compact layout of a small panel.
export type PanelLayout = {
	buttons: { [string]: TextButton },
	icons: { [string]: Frame },
	iconNames: { [string]: string },
	labelWidth: number,
	tabHeight: number,
	grid: UIGridLayout,
	padding: UIPadding,
	inspectorResize: any,
	sizeInput: any,
	smallLayout: boolean,
	smallModules: any,
	bodyScroll: any,
	evaluateSmall: any,
	requestSmall: any,
	anchor: (GuiObject) -> GuiObject,
}

export type Context = {
	-- What App.mount received.
	pluginInstance: Plugin,
	originalDefinition: Types.PropertyDefinition,
	buildId: string,
	widgetInfo: DockWidgetPluginGuiInfo?,

	-- Window
	scope: Scope.Scope,
	toolbar: PluginToolbar,
	toggle: PluginToolbarButton,
	widget: DockWidgetPluginGui,
	physicalHost: GuiBase2d,
	uiHost: DockWidgetPluginGui,
	panelRoot: Frame,
	panelScale: typeof(PanelScale.attach(nil :: any, nil :: any)),
	panelNotice: any,
	theme: ThemeRegistry.Controller,
	view: typeof(EditorView.new(nil :: any, nil :: any, nil :: any)),
	overlays: Frame,
	actionNotice: typeof(ActionNotice.new(nil :: any, nil :: any)),
	rail: Frame,
	tabs: Frame,
	panelUi: PanelLayout,
	narrowPanel: any,
	launcherRoot: Frame,
	launcherButton: TextButton,
	launcherCard: Frame,

	-- Preferences
	stored: any,
	settingsAvailable: boolean,
	preferences: Preferences.Settings,
	preferenceStore: PreferenceStore.Store,
	preferenceOwner: { closed: boolean, message: string, emit: () -> () },
	prefHistory: any,
	uiHistory: typeof(ActionHistory.new(nil :: any)),
	firstOpenForBuild: boolean,
	renderedLightBrightness: LightPalette.Step,
	projectPreferences: (PreferenceProjection.Fields?) -> (),
	savePreferences: (actionName: string?, explicitFields: { [string]: boolean }?) -> boolean,
	recordProportion: (label: string, field: string, before: any, after: any) -> (boolean, string?),
	nativeBridge: (recording: string, folder: string, subject: string) -> any,
	undoableSavedColors: (port: any) -> any,
	settingsAction: (string, any?) -> boolean,

	-- What the panel edits right now.
	definition: Types.PropertyDefinition,
	module: string,
	modules: { [string]: Page },
	controller: Target.Controller,
	getSession: () -> AccuracySession.Session?,
	service: typeof(EditorService.new(nil :: any)),
	perform: (command: Commands.Command) -> boolean,
	selectionSessions: any,
	bind: any,
	cachedTarget: Instance?,
	cachedViews: { [string]: any },
	openedContext: { Instance }?,
	groupMode: boolean,
	groupSelection: any,
	groupEdit: any,
	groupCard: any,
	explorerSelection: any,

	-- Curves
	graph: Graph.Graph,
	inspector: any,
	settlement: any,
	settleCurves: any,
	curveRow: any,
	lifeStrip: any,
	shapeBar: any,
	snap: any,
	templateActions: any,
	templateEpoch: number,
	pendingFit: boolean,
	pendingNormalize: boolean,
	pendingRefit: boolean,
	applyGraphStyle: () -> (),
	resolveAccuracy: () -> (),
	applyTemplate: (preset: number | string, mirrored: boolean?) -> boolean,
	applyRange: (enabled: boolean, move: boolean?) -> boolean,
	setSnap: (value: boolean) -> (),
	normalizeStatus: () -> NormalizePolicy.State,
	normalize: () -> (),
	setAccuracy: (mode: string, custom: number?, reset: boolean?) -> boolean,
	exportClean: () -> Instance?,
	rangeNotice: Frame,
	rangeText: TextLabel,
	rangeMove: TextButton,
	moveRange: () -> boolean,
	renderRangeNotice: () -> (),

	-- Color, Texture and Emitter pages
	colorContext: any,
	textureEditor: any,
	textureRecent: TextureId.Recent,
	bindTextureRecent: any,
	acknowledgeTextureRecent: any,
	spawnEditor: any,
	spawnBinding: SpawnBinding.Binding,
	spawnCommitted: ((ParticleEmitter?) -> ())?,
	copies: typeof(SpawnCopies.new()),

	-- Preview
	spawnPreview: any,
	previewActions: any,
	triggerPreview: (string, string) -> boolean,
	transport: any,
	updatePreview: any,
	stopPreview: any,
	canPreview: () -> (boolean, string?),

	-- Solo
	isolation: typeof(EmitterIsolation.new(nil :: any)),
	badgeService: MutedBadges.Controller,
	isolationBanner: Frame,
	isolationWarning: TextLabel,
	bannerRestore: TextButton,
	selectSoloIssues: TextButton,
	soloButton: TextButton,
	soloIcon: Frame,
	soloCaption: TextLabel,
	soloHint: () -> Help.Model,
	pressSolo: (event: InputObject) -> boolean,
	isolate: (name: string) -> (boolean, string),
	keyboardIsolation: (name: string) -> (boolean, string),
	keyboardResults: { [string]: { ok: boolean, message: string } },

	-- Game script
	runtimeController: any,
	autoScript: any,
	layoutScriptToast: () -> (),
	clearScriptToast: () -> (),
	showScriptToast: (message: string, undo: boolean) -> (),

	-- New effects
	creation: any,
	launcherCreation: any,
	selectEmitters: any,
	effectPresets: EffectPresets.Controller,
	createEffect: (EffectCreator.Kind, string?, string?) -> EffectPresets.Result,
	presetMenuConfig: CreateEffectMenu.Config,
	toolbarCreates: { [string]: PluginToolbarButton },
	availableCreation: (kind: string) -> (boolean, string),
	activateCreation: (kind: string) -> (),
	getCreationMode: () -> string,
	setCreationMode: (kind: string) -> (),
	beforeCreationOpen: () -> (),

	-- Paths and the button column
	paths: any,
	pathsPopup: any,
	pathsButton: TextButton,
	pathsIcon: Frame,
	togglePaths: () -> boolean,
	railResize: any,
	railState: () -> RailLayout.State,
	changeRail: any,
	showRail: (before: RailLayout.State, name: string, show: boolean) -> boolean,
	toggleRail: (name: string) -> boolean,
	restoreRail: () -> boolean,

	-- Settings, popups and the quick menu
	settings: any,
	menu: any,
	quick: any,
	commands: CommandRegistry.Registry,
	openSettings: () -> boolean,
	closeOverlays: any,
	setPanelSize: (value: number, reset: boolean?) -> boolean,

	-- Quick menu commands. Filled in before the menu itself is created.
	names: any,
	addAction: any,
	propertyOptions: { CommandRegistry.Option },
	propertyTargets: { [string]: any },
	propertyControls: { [string]: any },
	selectionIsCurrent: () -> boolean,
	quickCurveContext: () -> (boolean, string?),
	favoriteTargets: (bulk: boolean) -> ({ ParticleEmitter }?, string?),
	favoriteGuard: any,
	favorites: any,
	quickCodec: any,

	-- Input
	input: Input.Input,
	launcherInput: Input.Input,
	inputRouter: any,
	wheel: any,
	shortcuts: Shortcuts.Controller,
	typing: () -> boolean,
	keyDiagnostics: () -> string,
	actionAllowed: (name: string) -> boolean,
	dispatch: (string) -> (),
	previewStudioActions: { [string]: PluginAction },
	quickStudioAction: PluginAction,
	isolationActions: { [string]: PluginAction },

	-- Opening, drawing and closing the panel
	compact: boolean,
	actionMessage: string,
	renderPending: boolean,
	expectedEnabled: boolean,
	reconcileQueued: boolean,
	cleaned: boolean,
	frameMetrics: FrameMetrics,
	propertyLabels: () -> (),
	setOpen: (boolean, boolean?) -> (),
	openEditor: () -> (),
	togglePanel: () -> (),
	saveView: () -> (),
	attachSession: (picking: boolean?) -> (),
	ensureEditor: (name: string) -> (),
	createTextureEditor: () -> (),
	createEmitterEditor: () -> (),
	ensureColor: () -> (),
	switchProperty: (Types.PropertyDefinition, boolean?, boolean?) -> (),
	switchModule: (string, boolean?, boolean?, ParticleEmitter?) -> boolean,
	refreshSelection: ({ Instance }?) -> (),
	applySelection: () -> (),
	refresh: () -> (),
	render: () -> (),
	renderHeader: (pathsOn: boolean) -> (),
	renderSoloBanner: () -> boolean,
	renderSoloButton: (pathsOn: boolean) -> (),
	renderCurves: (soloActive: boolean, railWidth: number) -> (),
	placePages: (soloActive: boolean, editingGroup: boolean, railWidth: number, moduleTop: number) -> (),
	updateDiagnostics: () -> (),
	reconcileWidget: () -> (),
	cleanup: () -> any,
	unload: () -> (),
}

function Context.new(
	pluginInstance: Plugin,
	originalDefinition: Types.PropertyDefinition,
	buildId: string,
	widgetInfo: DockWidgetPluginGuiInfo?
): Context
	-- The parts fill in the other fields in the order App.mount calls them.
	return {
		pluginInstance = pluginInstance,
		originalDefinition = originalDefinition,
		buildId = buildId,
		widgetInfo = widgetInfo,
	} :: any
end

return Context
