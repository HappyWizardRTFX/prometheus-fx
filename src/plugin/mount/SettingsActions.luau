--!strict
-- Carries out what the user chooses in the Settings window.
--
-- Every action has a handler, found by name. A handler that only changed a
-- preference returns nothing: the preference is then saved and the panel is drawn
-- again. A handler that finished the work itself, or refused, returns true or false.
local AccentPalette = require(script.Parent.Parent.ui.AccentPalette)
local Confirm = require(script.Parent.Parent.ui.ConfirmDialog)
local Context = require(script.Parent.Context)
local LightPalette = require(script.Parent.Parent.ui.LightPalette)
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local NewEffects = require(script.Parent.Parent.editor.NewEffectDefaults)
local PanelScale = require(script.Parent.Parent.ui.PanelScale)
local PanelSizes = require(script.Parent.Parent.editor.PanelSizes)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local RailLayout = require(script.Parent.Parent.editor.RailLayout)
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)

local SettingsActions = {}

type Handler = (value: any, name: string) -> boolean?
type Handlers = { [string]: Handler }

-- Actions that only switch one preference on or off.
local TOGGLES: { [string]: string } = {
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

-- Actions that store one of a few allowed values.
local CHOICES: { [string]: { field: string, allowed: { string } } } = {
	NewKeyShape = { field = "newKeyShape", allowed = { "Smooth", "Broken" } },
	ThemeMode = { field = "themeMode", allowed = { "Dark", "Studio", "Light" } },
	GridStyle = { field = "gridStyle", allowed = { "Open", "Rulers", "Original" } },
	EnvelopeFill = { field = "envelopeFill", allowed = { "Default", "Filled", "Outline" } },
}

local MODIFIER_NAMES = { LeftShift = "Shift", LeftAlt = "Alt", LeftControl = "Ctrl" }

local function refreshCreationMenus(app: Context.Context)
	if app.creation then
		app.creation.refresh()
	end

	if app.launcherCreation then
		app.launcherCreation.refresh()
	end
end

local function addSimpleActions(app: Context.Context, handlers: Handlers)
	local preferences = app.preferences :: any

	for name, field in TOGGLES do
		handlers[name] = function(value)
			preferences[field] = if type(value) == "boolean" then value else not preferences[field]
			return nil
		end
	end

	for name, choice in CHOICES do
		handlers[name] = function(value)
			if not table.find(choice.allowed, value) then
				return false
			end

			preferences[choice.field] = value
			return nil
		end
	end
end

local function addWindowActions(app: Context.Context, handlers: Handlers)
	local preferences = app.preferences
	local settings = app.settings
	local prefHistory = app.prefHistory
	local isolation = app.isolation

	function handlers.ResetAllSettings()
		if preferences.showMutedInExplorer and isolation.active() then
			app.actionMessage = "Restore emitters before resetting Solo settings."
			app.renderPending = true
			return false
		end

		local factory = Preferences.load(nil, app.originalDefinition.absoluteTolerance, app.definition.id)
		local ok, reason = prefHistory.reset(factory)
		if not ok then
			app.actionMessage = reason or "Settings save is unconfirmed; try again."
		end

		return ok
	end

	function handlers.LogWheelEvents(value)
		local diagnostic = app.input.wheelDiagnostics
		if not diagnostic then
			return false
		end

		diagnostic.set(if type(value) == "boolean" then value else not diagnostic.enabled())
		app.render()
		return true
	end

	function handlers.Refresh()
		app.refresh()
		settings.close()
		return true
	end

	function handlers.Export()
		if not app.exportClean() then
			return false
		end

		app.actionNotice.clear()
		settings.close()
		return true
	end

	function handlers.ExampleSize(value)
		if typeof(value) ~= "Vector2" or value.X < 1 or value.Y < 1 then
			return false
		end

		preferences.exampleWidth, preferences.exampleHeight = math.round(value.X), math.round(value.Y)
		return nil
	end
end

local function addSoloActions(app: Context.Context, handlers: Handlers)
	local preferences = app.preferences
	local settings = app.settings

	function handlers.MutedInExplorer(value)
		local previous = preferences.showMutedInExplorer
		local enabled = if type(value) == "boolean" then value else not previous
		if enabled == previous then
			return true
		end

		local function apply(): boolean
			if app.scope.destroyed or preferences.showMutedInExplorer ~= previous then
				return false
			end

			local ok, problem = app.isolation.setExplorerNames(enabled)
			if not ok then
				app.actionMessage = problem
				app.renderPending = true
				return false
			end

			preferences.showMutedInExplorer = enabled
			app.savePreferences()
			app.renderPending = true

			return true
		end

		if not enabled then
			return apply()
		end

		return Confirm.get(app.input).show(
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
end

local function addPanelActions(app: Context.Context, handlers: Handlers)
	local preferences = app.preferences

	function handlers.PanelSize(value)
		if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
			return false
		end

		return app.setPanelSize(value)
	end

	function handlers.InspectorHeight(value)
		if type(value) ~= "number" or value ~= value then
			return false
		end

		local before = preferences.inspectorHeight
		local height = math.clamp(math.round(value), 72, 144)
		preferences.inspectorHeight = height

		if height == before then
			return nil
		end

		local ok = app.recordProportion("Resize inspector", "inspectorHeight", before, height)
		app.render()
		return ok
	end

	function handlers.EmitterLayout(value)
		if value ~= "Cards" and value ~= "Stack" then
			return false
		end

		if app.spawnEditor and not app.spawnEditor.settle() then
			return false
		end

		preferences.emitterLayout = value
		return nil
	end

	function handlers.RailVisibility(value)
		return type(value) == "string" and app.toggleRail(value)
	end

	function handlers.RailReorder(value)
		return type(value) == "table"
			and type(value.before) == "table"
			and RailLayout.valid(value.before.order)
			and type(value.from) == "number"
			and type(value.target) == "number"
			and app.railResize.move(value.before.order, value.from, value.target, value.before.hidden)
	end

	function handlers.RailRestore()
		return app.restoreRail()
	end
end

-- What the panel shows when nothing, or something else, is selected.
local function addSelectionActions(app: Context.Context, handlers: Handlers)
	local preferences = app.preferences

	function handlers.SelectionPolicy(value)
		if value ~= "Keep" and value ~= "HideEmpty" and value ~= "Hide" then
			return false
		end

		app.openedContext = nil
		preferences.emptySelection = if value == "Keep" then "Full" else "Hide"
		preferences.otherSelection = if value == "Hide" then "Hide" else "Keep"
		return nil
	end

	function handlers.EmptySelection(value)
		app.openedContext = nil

		if value ~= "Full" and value ~= "Hide" then
			return false
		end

		preferences.emptySelection = value
		return nil
	end

	function handlers.OtherSelection(value)
		app.openedContext = nil

		if value ~= "Keep" and value ~= "Hide" then
			return false
		end

		preferences.otherSelection = value
		return nil
	end

	function handlers.CompactEmpty(value)
		preferences.emptySelection = if value == false then "Full" else "Hide"
		return nil
	end

	function handlers.AutoHide(value)
		preferences.otherSelection = if value == false then "Keep" else "Hide"
		return nil
	end
end

local function addCurveActions(app: Context.Context, handlers: Handlers)
	local preferences = app.preferences
	local controller = app.controller
	local applyRange = app.applyRange
	local settings = app.settings

	function handlers.KeepRange(value)
		local enabled = if type(value) == "boolean" then value else not preferences.keepInRange
		local session = controller.session
		local count = 0

		if
			enabled
			and not preferences.keepInRange
			and session
			and session.definition.valueType == "Scalar"
		then
			count = ValueRange.outsideKeys(session.document, session.definition)
		end

		if count == 0 or not session then
			return applyRange(enabled)
		end

		local expected, epoch, revision = session, session.epoch, session.revision

		return Confirm.get(app.input).show(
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

				-- The curve may have changed while the question was open.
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

	function handlers.AutoShrink()
		preferences.autoShrink = not preferences.autoShrink
		preferences.edgeBehavior = if preferences.autoShrink then "Grow" else "Free"
		return nil
	end

	function handlers.EdgeBehavior(value)
		if value ~= "Grow" and value ~= "Free" and value ~= "Stop" then
			return false
		end

		preferences.edgeBehavior, preferences.autoShrink = value, value == "Grow"
		return nil
	end

	function handlers.GrowSpeed(value, name)
		local speed = Preferences.readGrowSpeed(value)
		if not speed or speed ~= value then
			return false
		end

		preferences.growSpeed = speed

		if name == "ResetGrowSpeed" then
			app.showScriptToast("Reset to 0.1×", false)
		end

		return nil
	end

	handlers.ResetGrowSpeed = handlers.GrowSpeed
end

local function addAppearanceActions(app: Context.Context, handlers: Handlers)
	local preferences = app.preferences

	function handlers.LightBrightness(value)
		if type(value) ~= "table" or not LightPalette.validStep(value.value) then
			return false
		end

		preferences.lightBrightness = LightPalette.normalizeStep(value.value)

		-- While the slider moves, only show the result. Save it on release.
		if value.commit ~= true then
			app.projectPreferences(nil)
			return true
		end

		return nil
	end

	function handlers.Accent(value)
		if not AccentPalette.valid(value) then
			return false
		end

		preferences.accent = AccentPalette.normalize(value)
		return nil
	end

	function handlers.AccentCustom(value)
		preferences.accentCustom = AccentPalette.custom(value)
		return nil
	end

	function handlers.ThemeTint(value)
		preferences.themeTint = NewEffects.tint(value)
		return nil
	end
end

local function addCreationActions(app: Context.Context, handlers: Handlers)
	local preferences = app.preferences

	function handlers.NewLeftMenu(value)
		if value ~= "List" and value ~= "Ring" then
			return false
		end

		preferences.newLeftMenu = value
		refreshCreationMenus(app)
		return nil
	end

	function handlers.NewRightMenu(value)
		if value ~= "List" and value ~= "Ring" and value ~= "Off" then
			return false
		end

		preferences.newRightMenu = value
		refreshCreationMenus(app)
		return nil
	end

	function handlers.NewEffectTexture(value)
		if type(value) ~= "string" or not NewEffects.isTexture(value) then
			return false
		end

		preferences.newEffectTexture = value

		if app.creation then
			app.creation.refresh()
		end

		return nil
	end
end

local function addMouseActions(app: Context.Context, handlers: Handlers)
	local preferences = app.preferences

	-- Mouse bindings are saved on their own, so that a failed save changes nothing.
	local function save(name: string, plan: any): boolean
		local ok, problem = app.preferenceStore:patchMouse(preferences, plan, function()
			return not app.scope.destroyed
		end)
		if not ok then
			app.actionMessage = problem or "Binding save is unconfirmed; try again."
			app.renderPending = true
			return false
		end

		refreshCreationMenus(app)
		app.projectPreferences({ mouse = true })
		app.prefHistory.record(name)
		app.render()
		return true
	end

	local function change(name: string, id: any, choice: any, edit: (any, string, string) -> boolean): boolean
		if type(id) ~= "string" or type(choice) ~= "string" then
			return false
		end

		local plan = table.clone(preferences.mouse)
		return edit(plan, id, choice) and save(name, plan)
	end

	local function addGesture(name: string, edit: (any, string, string) -> boolean)
		handlers[name] = function(value)
			if type(value) ~= "table" then
				return false
			end

			return change(name, value.id, value.value, edit)
		end
	end

	addGesture("MouseGesture", MouseGestures.change)
	addGesture("MouseGestureSwap", MouseGestures.swap)
	addGesture("MouseGestureTurnOff", MouseGestures.turnOtherOff)

	function handlers.PreserveModifier(value, name)
		return change(name, "preserve", MODIFIER_NAMES[value], MouseGestures.change)
	end

	function handlers.ResetMouse(_, name)
		local plan = table.clone(preferences.mouse)
		for id, factory in MouseGestures.defaults do
			plan[id] = factory
		end

		return save(name, plan)
	end
end

local function createPanelSize(app: Context.Context)
	local preferences = app.preferences
	local physicalHost = app.physicalHost
	local input = app.input

	return function(value: number, reset: boolean?): boolean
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

			app.savePreferences("Panel size")
			app.renderPending = true
			app.panelNotice.show(selected, app.panelScale.applied(), reset)
		elseif reset then
			app.panelNotice.show(selected, app.panelScale.applied(), true)
		end

		return true
	end
end

function SettingsActions.create(app: Context.Context)
	app.setPanelSize = createPanelSize(app)

	-- Sliders show their value while they move. Nothing is saved until release.
	local previews: Handlers = {
		PreviewPanelSize = function(value)
			app.panelScale.set(PanelSizes.normalize(value))
			return true
		end,

		PreviewGrowSpeed = function(value)
			local speed = Preferences.readGrowSpeed(value)
			if not speed then
				return false
			end

			app.graph.growSpeed = speed
			return true
		end,
	}

	local handlers: Handlers = {}
	addSimpleActions(app, handlers)
	addWindowActions(app, handlers)
	addSoloActions(app, handlers)
	addPanelActions(app, handlers)
	addSelectionActions(app, handlers)
	addCurveActions(app, handlers)
	addAppearanceActions(app, handlers)
	addCreationActions(app, handlers)
	addMouseActions(app, handlers)

	app.settingsAction = function(name: string, value: any?): boolean
		local preview = previews[name]
		if preview then
			return preview(value, name) == true
		end

		-- Brightness is dragged, and its history entry is made on release.
		if name ~= "LightBrightness" then
			app.prefHistory.sync()
		end

		local handler = handlers[name]
		if not handler then
			return false
		end

		local finished = handler(value, name)
		if finished ~= nil then
			return finished
		end

		app.savePreferences(name)
		app.render()
		return true
	end
end

return SettingsActions
