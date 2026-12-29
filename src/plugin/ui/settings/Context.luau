--!strict
-- Everything the parts of the Settings window share. Settings.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change while the window is open, and
-- a copy kept in a local variable would go stale.
local AccentCard = require(script.Parent.Parent.AccentCard)
local Cards = require(script.Parent.Parent.SettingsCards)
local Draft = require(script.Parent.Parent.TextDraft)
local Input = require(script.Parent.Parent.InputAdapter)
local LightBrightness = require(script.Parent.Parent.LightBrightness)
local NewButtonSettings = require(script.Parent.Parent.NewButtonSettings)
local PanelSizeCard = require(script.Parent.Parent.PanelSizeCard)
local PopupResize = require(script.Parent.Parent.PopupResize)
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Scope = require(script.Parent.Parent.Scope)
local SettingsExamples = require(script.Parent.Parent.SettingsExamples)
local SettingsScaleControls = require(script.Parent.Parent.SettingsScaleControls)
local ThemeChoices = require(script.Parent.Parent.ThemeChoices)
local TintCard = require(script.Parent.Parent.TintCard)
local Types = require(script.Parent.Parent.Parent.Shared.Types)

local Context = {}

-- How the window reads and changes the accuracy of the open curve.
export type AccuracyPort = {
	mode: () -> string,
	choose: (string) -> boolean,
	artifact: () -> Types.CompiledArtifact?,
	definition: (() -> Types.PropertyDefinition)?,
	counts: (() -> { [string]: number }?)?,
}

-- How the window saves keyboard shortcuts.
export type ShortcutPort = {
	read: () -> (boolean, string?),
	write: (string, string, string, () -> boolean) -> (boolean, string?),
	transaction: (({ [string]: string }, { [string]: string }, () -> boolean) -> (boolean, string?))?,
}

-- How the window adds and removes the script that plays effects in the game.
export type RuntimePort = {
	read: () -> (string, string, string, boolean, boolean?, any?),
	activate: () -> (),
	remove: (() -> boolean)?,
	auto: (() -> (boolean, string))?,
	toggleAuto: (() -> ())?,
}

-- What Settings.new received.
export type Ports = {
	root: Frame,
	scope: Scope.Scope,
	prefs: Preferences.Settings,
	action: (string, any?) -> boolean?,
	toleranceChanged: (number, boolean?) -> boolean?,
	save: () -> (),
	input: Input.Input?,
	defaultTolerance: (number | (() -> number))?,
	numericContext: (() -> Draft.Context?)?,
	accuracy: AccuracyPort?,
	shortcutPort: ShortcutPort?,
	runtimePort: RuntimePort?,
	exampleHistory: SettingsExamples.History?,
}

export type Card = { object: GuiObject, height: number, graphOnly: boolean }
export type Choices = typeof(Cards.choices(nil :: any, nil :: any, "", {}, 0, nil :: any))

export type Context = Ports & {
	defaultValue: () -> number,

	-- Window
	frame: Frame,
	shield: TextButton,
	sizing: typeof(PopupResize.new(nil :: any, nil :: any, nil :: any, nil :: any, nil :: any, nil :: any)),
	scaleOwner: Frame,
	scaleControls: typeof(SettingsScaleControls.new(
		nil :: any,
		nil :: any,
		nil,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any
	)),
	windowTitle: TextLabel,
	closeButton: TextButton,
	examples: any,
	keyHint: (button: GuiObject, text: string) -> (),
	lastClose: string,
	open: any,
	close: any,
	acceptClose: any,
	contains: () -> boolean,
	dismiss: (event: InputObject) -> (),
	ownsCapture: () -> boolean,

	-- Pages
	tabs: Frame,
	tabButtons: { [string]: TextButton },
	tabHints: { [string]: string },
	pages: { [string]: ScrollingFrame },
	page: string,
	diagnosticsReturn: string,
	editorIcon: string?,
	context: any,
	content: { [string]: { Card } },
	add: (name: string, object: GuiObject, height: number, graphOnly: boolean?) -> (),
	card: (name: string, id: string, height: number, graphOnly: boolean?) -> Frame,
	setPage: (string) -> boolean,
	reveal: (string, string?, (() -> ())?) -> boolean,
	searchView: any,
	searching: () -> boolean,

	-- Drawing
	render: () -> (),
	layout: () -> (),
	layoutPending: RBXScriptConnection?,
	layoutRevision: number,
	layoutRequested: (() -> ())?,
	cancelLayout: any,
	settle: () -> boolean,

	-- Buttons and switches by the name of their action
	buttons: { [string]: TextButton },
	toggles: { [string]: any },
	toggle: any,
	toggleState: () -> { [string]: boolean },
	invoke: (name: string, value: any?) -> boolean,

	-- Curves page
	fit: Frame,
	fitHint: TextLabel,
	modes: Choices,
	tolerance: TextBox,
	toleranceLabel: TextLabel,
	toleranceDraft: any,
	toleranceControl: any,
	reset: TextButton,
	resetTolerance: any,
	chooseAccuracy: (string) -> boolean,
	numericHelp: TextLabel,
	dragHelp: () -> string,
	accuracyStats: TextLabel,
	ruleRows: UIListLayout,
	edge: Frame,
	edgeHeight: number,
	edgeChoices: Choices,
	keyCard: Frame,
	keyShapes: Choices,
	keyTangents: Choices,
	keyChoices: { TextButton },
	keyGlyphs: any,
	keyCaptions: any,
	keyCheck: Frame,
	bottom: Frame,
	heights: Choices,

	-- Speed of the growing graph
	growCard: Frame,
	growTitle: TextLabel,
	growHelp: TextLabel,
	growValue: TextBox,
	growTrack: Frame,
	growFill: Frame,
	growKnob: Frame,
	growHit: TextButton,
	growText: (value: number) -> string,
	growBefore: number?,
	growShown: number?,
	growDraft: any,
	growValuePress: any,
	growValueAt: (x: number) -> number,
	growPress: any,
	renderGrow: () -> (),

	-- Theme page
	modeCard: Frame,
	appearance: typeof(ThemeChoices.modes(nil :: any, nil :: any, nil :: any, nil :: any)),
	brightness: typeof(LightBrightness.new(nil :: any, nil :: any, nil :: any, nil :: any, nil :: any)),
	envelopeChoices: Choices,
	gridChoices: Choices,
	tint: typeof(TintCard.new(nil :: any, nil :: any, nil :: any, nil :: any, nil :: any)),
	accent: typeof(AccentCard.new(
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any
	)),
	newEffects: Frame,
	newHelp: TextLabel,
	textureButtons: { [string]: TextButton },
	textureStrokes: { [string]: UIStroke },
	textureLabels: { TextLabel },
	pathsCard: Frame,

	-- Panel page
	panelSize: typeof(PanelSizeCard.new(
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any
	)),
	newButton: typeof(NewButtonSettings.new(nil :: any, nil :: any, nil :: any)),
	policyChoices: Choices,
	columnRows: { [string]: TextButton },
	columnLabels: { [string]: TextLabel },
	columnPress: { [string]: (InputObject) -> boolean },
	columnReset: TextButton,
	copyHint: TextLabel,
	copyButton: TextButton,
	resetPreferences: TextButton,
	requestReset: any,

	-- Keyboard shortcuts
	help: TextLabel,
	actionLabels: { [string]: string },
	keyRows: { [string]: Frame },
	bindings: { [string]: TextButton },
	bindingValues: { [string]: TextLabel },
	bindingActions: { [string]: any },
	bindingReveal: RBXScriptConnection?,
	resetKeys: { [string]: TextButton },
	resetActions: { [string]: any },
	removeKeys: { [string]: TextButton },
	removeIcons: { [string]: Frame },
	removeActions: { [string]: any },
	editAction: string?,
	keyEpoch: number,
	keyOwner: { closed: boolean, message: string, emit: () -> () },
	keySaving: boolean,
	pendingKey: any,
	keyConflicts: { [string]: any },
	keyConflictCounter: TextLabel,
	clearKeyConflicts: () -> (),
	presentKeyConflict: (name: string, chord: string, message: string) -> (),
	resolveKeyConflict: (string) -> boolean,
	beginBinding: (name: string) -> boolean,
	writeBinding: (name: string, chord: string, resolution: string?) -> boolean,
	resetBinding: (name: string) -> boolean,
	removeBinding: (name: string) -> boolean,
	resetAll: TextButton,
	resetShortcuts: any,
	showTricks: (on: boolean) -> (),
	key: (keyName: string, leftShift: boolean, control: boolean, alt: boolean) -> boolean,
	mouseView: any,

	-- Emitter page
	layouts: Choices,
	layoutPictures: any,

	-- Game script
	runtimeCard: Frame,
	runtimeCardLayout: any,
	scriptSummary: Frame,
	runtimeLabel: TextLabel,
	description: TextLabel,
	expanded: boolean,
	bordered: any,
	detailToggle: TextButton,
	detailRight: any,
	detailDown: Frame,
	runtimeAction: TextButton,
	runtimeDetails: TextBox,
	removeScript: TextButton,
	autoDivider: Frame,
	autoSwitch: TextButton,
	autoControl: any,
	autoHint: TextLabel,
	autoReason: TextLabel,
	TextService: TextService,

	-- Diagnostics page
	diagnostics: Frame,
	details: TextLabel,
	reload: TextButton,
	footer: TextButton,
	back: TextButton,
	toggleDiagnostics: () -> boolean,
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Settings.new calls them.
	return table.clone(ports) :: any
end

return Context
