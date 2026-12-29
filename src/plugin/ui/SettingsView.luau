--!strict
local Scope = require(script.Parent.Scope)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Input = require(script.Parent.InputAdapter)
local Draft = require(script.Parent.TextDraft)
local Names = require(script.Parent.Parent.editor.ShortcutNames)
local SettingsExamples = require(script.Parent.SettingsExamples)
local Context = require(script.Parent.settings.Context)
local WindowFrame = require(script.Parent.settings.WindowFrame)
local CardList = require(script.Parent.settings.CardList)
local LeftColumnCard = require(script.Parent.settings.LeftColumnCard)
local CurvePage = require(script.Parent.settings.CurvePage)
local ThemePage = require(script.Parent.settings.ThemePage)
local GrowSpeedCard = require(script.Parent.settings.GrowSpeedCard)
local PanelPage = require(script.Parent.settings.PanelPage)
local ShortcutRows = require(script.Parent.settings.ShortcutRows)
local ShortcutEditing = require(script.Parent.settings.ShortcutEditing)
local TypingTricksCard = require(script.Parent.settings.TypingTricksCard)
local EmitterPage = require(script.Parent.settings.EmitterPage)
local GameScriptCard = require(script.Parent.settings.GameScriptCard)
local DiagnosticsPage = require(script.Parent.settings.DiagnosticsPage)
local PageLayout = require(script.Parent.settings.PageLayout)
local Rendering = require(script.Parent.settings.Rendering)
local WindowActions = require(script.Parent.settings.WindowActions)
local SearchBox = require(script.Parent.settings.SearchBox)
local Commands = require(script.Parent.settings.Commands)
local AccuracyField = require(script.Parent.settings.AccuracyField)
local Interface = require(script.Parent.settings.Interface)

local Settings = {}
Settings.display = Names.display

export type AccuracyPort = Context.AccuracyPort

export type ShortcutPort = Context.ShortcutPort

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
	local window = Context.new({
		root = root,
		scope = scope,
		prefs = prefs,
		action = action,
		toleranceChanged = toleranceChanged,
		save = save,
		input = input,
		defaultTolerance = defaultTolerance,
		numericContext = numericContext,
		accuracy = accuracy,
		shortcutPort = shortcutPort,
		runtimePort = runtimePort,
		exampleHistory = exampleHistory,
	})

	-- The window and its pages
	WindowFrame.create(window)
	CardList.create(window)

	-- The cards on the pages
	LeftColumnCard.create(window)
	CardList.createToggles(window)
	CurvePage.createAccuracy(window)
	CurvePage.createRules(window)
	ThemePage.create(window)
	CurvePage.createEdge(window)
	GrowSpeedCard.create(window)
	GrowSpeedCard.connect(window)
	CurvePage.createNewKeys(window)
	ThemePage.createNewEffects(window)
	PanelPage.createSelection(window)
	ShortcutRows.create(window)
	ShortcutRows.createHints(window)
	ShortcutEditing.create(window)
	ShortcutRows.createRows(window)
	ShortcutEditing.createReset(window)
	TypingTricksCard.create(window)
	EmitterPage.create(window)
	PanelPage.createSupport(window)
	GameScriptCard.create(window)
	GameScriptCard.connect(window)
	GameScriptCard.createLayout(window)
	DiagnosticsPage.create(window)

	-- Placing and drawing them
	PageLayout.create(window)
	Rendering.create(window)

	-- Opening, search and commands
	WindowActions.createNavigation(window)
	WindowActions.create(window)
	PageLayout.connect(window)
	SearchBox.create(window)
	Commands.create(window)
	Commands.createKeys(window)
	AccuracyField.create(window)
	WindowActions.connect(window)
	return Interface.create(window)
end

return Settings
