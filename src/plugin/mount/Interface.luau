--!strict
-- What App.mount returns to the plugin and to tests.
local PreferenceStore = require(script.Parent.Parent.studio.PreferenceStore)
local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(app: Context.Context)
	local preferences = app.preferences
	local view = app.view
	local panelUi = app.panelUi
	local colorContext = app.colorContext
	local groupEdit = app.groupEdit
	local inspector = app.inspector

	return {
		service = app.service,
		uiHistory = app.uiHistory,
		quickMenu = app.quick,
		quickStudioAction = app.quickStudioAction,
		paths = app.paths,
		pathsPopup = app.pathsPopup,
		pathsCard = app.pathsPopup.themeCard,
		changeRailVisibility = app.toggleRail,
		restoreRail = app.restoreRail,
		commandRegistry = app.commands,
		isolation = app.isolation,
		isolate = app.isolate,
		keyboardIsolation = app.keyboardIsolation,
		isolationActions = app.isolationActions,
		perform = app.perform,
		actionAllowed = app.actionAllowed,
		createEffect = app.createEffect,
		creationMenu = app.creation,
		effectPresets = app.effectPresets,
		launcherCreationMenu = app.launcherCreation,
		switchProperty = app.switchProperty,
		setColorMode = colorContext.choose,
		setColorLighting = colorContext.change,

		getBrightnessView = function()
			return colorContext.view
		end,

		switchModule = app.switchModule,

		getColorEditor = function()
			return colorContext.gradient
		end,

		getTextureEditor = function()
			return app.textureEditor
		end,

		getSpawnEditor = function()
			return app.spawnEditor
		end,

		getEmitterLayout = function()
			return preferences.emitterLayout
		end,

		spawnBinding = app.spawnBinding,
		previewActions = app.previewActions,
		triggerPreview = app.triggerPreview,
		previewStudioActions = app.previewStudioActions,
		groupSelection = app.groupSelection,
		groupCard = app.groupCard,

		groupAuthoring = function()
			return groupEdit.roster, groupEdit.chrome, groupEdit.metrics, groupEdit.gesture
		end,

		isGroup = function()
			return app.groupMode
		end,

		theme = app.theme,
		spawnPreview = app.spawnPreview,
		selectEmitters = app.selectEmitters,
		mutedBadges = app.badgeService,
		runtimeInstaller = app.runtimeController,
		autoGameScript = app.autoScript,
		widget = app.widget,
		panelRoot = app.panelRoot,
		panelScale = app.panelScale,
		panelSizeInput = panelUi.sizeInput,
		smallLayout = panelUi,
		panelNotice = app.panelNotice,
		setPanelSize = app.setPanelSize,
		launcher = app.launcherRoot,
		root = view.root,
		graph = app.graph,
		fields = inspector.fields,
		inspector = inspector,
		scope = app.scope,
		controls = {
			togglePanel = app.toggle,
			restoreEmitters = app.bannerRestore,
			toolbarCreates = app.toolbarCreates,
			soloEmitters = app.soloButton,
			pressSolo = app.pressSolo,
			fitAll = view.tools[1],
			fitSelection = view.tools[2],
			snap = view.tools[3],
			settings = view.settings,
			shapeBar = app.shapeBar,
			lifeStrip = app.lifeStrip,
			templates = view.templates,
			applyTemplate = app.applyTemplate,
			templateActions = app.templateActions,
			curveRow = app.curveRow,
		},
		getSession = app.getSession,
		frameMetrics = app.frameMetrics,
		wheel = app.wheel,

		getTarget = function()
			return app.controller.target
		end,

		bind = app.bind,
		refresh = app.refresh,

		-- Compatibility for native harness callers that explicitly bind a fixture target.
		setPinned = function(value: boolean)
			if not value then
				app.refreshSelection()
			end
		end,

		setSnap = app.setSnap,
		setOpen = app.setOpen,
		openEditor = app.openEditor,
		togglePanel = app.togglePanel,
		cleanup = app.cleanup,
		exportClean = app.exportClean,
		snapPopover = app.snap,
		keyMenu = app.menu,
		settingsView = app.settings,
		rangeNotice = {
			frame = app.rangeNotice,
			text = app.rangeText,
			button = app.rangeMove,
			move = app.moveRange,
		},
		narrowPanel = app.narrowPanel,
		editorView = view,
		openSettings = app.openSettings,
		preferences = preferences,
		preferenceKey = PreferenceStore.key,
		shortcutController = app.shortcuts,
		inputRouter = app.inputRouter,
		railResize = app.railResize,
		hints = view.hints,
		dispatch = app.dispatch,
		normalizeStatus = app.normalizeStatus,
		refreshSelection = app.refreshSelection,
		render = app.render,
	}
end

return Interface
