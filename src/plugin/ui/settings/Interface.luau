--!strict
-- What Settings.new returns.

local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(window: Context.Context)
	local runtimePort = window.runtimePort
	local panelSize = window.panelSize
	local invoke = window.invoke
	local tolerance = window.tolerance
	local growValue = window.growValue

	return {
		onLayoutRequested = function(callback: () -> ())
			window.cancelLayout()
			window.layoutRequested = callback
		end,

		frame = window.frame,
		shield = window.shield,
		sizing = window.sizing,
		dismiss = window.dismiss,
		contains = window.contains,
		closeButton = window.closeButton,
		runtimeCard = {
			frame = window.runtimeCard,
			summary = window.scriptSummary,
			status = window.runtimeLabel,
			description = window.description,
			primary = window.runtimeAction,
			details = window.detailToggle,
			remove = window.removeScript,
			automatic = window.autoSwitch,
			automaticSwitch = window.autoControl,

			setExpanded = function(value: boolean)
				window.expanded = value
				window.render()
			end,

			toggleAuto = function()
				if runtimePort and runtimePort.toggleAuto then
					runtimePort.toggleAuto()
					window.render()
					return true
				end

				return false
			end,
		},
		selectionChoices = window.policyChoices.buttons,
		appearance = window.appearance,
		brightness = window.brightness,
		panelSize = panelSize,
		pathsCard = window.pathsCard,
		leftColumn = { rows = window.columnRows, press = window.columnPress, reset = window.columnReset },
		scaleControls = window.scaleControls,
		search = window.searchView,

		searchKey = function(keyName: string, control: boolean): boolean
			return window.searchView ~= nil and window.searchView.key(keyName, control)
		end,

		examples = window.examples,
		open = window.open,
		close = window.close,

		lastClose = function()
			return window.lastClose
		end,

		acceptClose = window.acceptClose,
		key = window.key,
		render = window.render,
		details = window.details,
		tolerance = tolerance,

		typing = function()
			return tolerance:IsFocused() or panelSize.percent:IsFocused() or growValue:IsFocused()
		end,

		toleranceDraft = window.toleranceDraft,
		toleranceControl = window.toleranceControl,
		resetTolerance = window.resetTolerance,
		resetButton = window.reset,
		chooseAccuracy = window.chooseAccuracy,
		accuracyButtons = window.modes.buttons,
		accuracyStats = window.accuracyStats,
		tint = window.tint,
		newEffectButtons = window.textureButtons,
		limitStatus = window.numericHelp,
		toleranceLabel = window.toleranceLabel,
		buttons = window.buttons,
		tabs = window.tabButtons,
		pages = window.pages,
		setPage = window.setPage,
		toggleDiagnostics = window.toggleDiagnostics,
		chooseSetting = invoke,
		accent = window.accent,
		envelopeChoices = window.envelopeChoices.buttons,
		mouseView = window.mouseView,
		edgeButtons = window.edgeChoices.buttons,
		grow = {
			card = window.growCard,
			hit = window.growHit,
			track = window.growTrack,
			fill = window.growFill,
			knob = window.growKnob,
			value = growValue,
			valuePress = window.growValuePress,
			press = window.growPress,
			valueAt = window.growValueAt,
		},
		heightButtons = window.heights.buttons,
		layoutButtons = window.layouts.buttons,
		beginBinding = window.beginBinding,

		recordingKey = function()
			return window.editAction ~= nil
		end,

		resolveKeyConflict = window.resolveKeyConflict,
		keyConflictCounter = window.keyConflictCounter,
		removeActions = window.removeActions,
		removeBinding = window.removeBinding,
		removeKeys = window.removeKeys,
		bindings = window.bindings,
		bindingActions = window.bindingActions,
		resetKeys = window.resetKeys,
		resetActions = window.resetActions,
		resetBinding = window.resetBinding,
		resetAllShortcuts = window.resetShortcuts,
		keyHelp = window.help,

		setInspectorHeight = function(n: number, _persist: boolean?)
			invoke("InspectorHeight", n)
		end,

		getPage = function()
			return if window.page == "Editor" then window.context().label else window.page
		end,
	}
end

return Interface
