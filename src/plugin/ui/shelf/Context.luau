--!strict
-- Everything the parts of the gradient shelf share. Shelf.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change while the shelf is open, and a
-- copy kept in a local variable would go stale.
local Confirm = require(script.Parent.Parent.ConfirmDialog)
local GradientHistory = require(script.Parent.Parent.Parent.studio.GradientHistory)
local Input = require(script.Parent.Parent.InputAdapter)
local Library = require(script.Parent.Parent.Parent.studio.ColorPresetStore)
local PresetLayout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local Pulse = require(script.Parent.Parent.CurvePulse)
local Scope = require(script.Parent.Parent.Scope)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Types = require(script.Parent.Parent.Parent.Shared.Types)

local Context = {}

Context.EXPANDED_KEY = "PFX_ColorShelfExpanded_v1"

-- What Shelf.new received.
export type Ports = {
	parent: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	pluginInstance: Plugin,
	getSession: () -> Session.Session?,
	apply: ({ Types.ColorPoint }) -> boolean,
	settle: () -> boolean,
	message: TextLabel,
	hint: ((TextButton, string, Scope.Scope?) -> ())?,
	layoutPort: PresetLayout.Port?,
}

export type Context = Ports & {
	-- The frames, buttons and labels of the shelf.
	root: Frame,
	expanded: boolean,
	toggleButton: TextButton,
	tabs: Frame,
	list: ScrollingFrame,
	footer: Frame,
	trashButton: TextButton,
	restoreButton: TextButton,
	restoreIcon: Frame,
	dialog: typeof(Confirm.get(nil :: any)),
	resetState: any,
	closeReset: () -> (),

	-- The saved gradients and the open tab.
	records: { Library.Preset },
	libraryError: string?,
	totalCount: number,

	-- True until a full read confirms what the first quick read returned.
	unsureRecords: boolean,
	unsureExpanded: boolean,

	-- The saved gradients of the open tab when its tiles were last drawn.
	drawnSaved: { Library.Preset },
	category: string,
	categoryIndex: (key: string) -> number?,
	categoryKey: (value: number | string) -> string?,
	busy: boolean,
	generation: number,
	selectedId: string?,
	rows: { [string]: TextButton },
	variants: { TextButton },
	categories: { [string]: TextButton },
	rowScope: Scope.Scope,
	rowActions: { TextButton },
	actions: { [TextButton]: any },
	layoutPrefs: PresetLayout.Layout,
	tileIds: { [TextButton]: string },
	cancelDrag: () -> (),
	revealing: boolean,

	-- The row above the gradients: hidden ones, their number and Save.
	header: Frame,
	mineCount: TextLabel,
	showHidden: TextButton,
	hiddenCountText: TextLabel,
	saveButton: TextButton,
	saveIcon: Frame,

	-- The short message with an Undo button.
	mineEmpty: TextLabel,
	undoButton: TextButton,
	toastId: string?,
	undoOffer: any,
	toastGeneration: number,
	pulse: typeof(Pulse.new(nil :: any)),
	rename: any,
	consumedKeys: any,
	settleName: () -> boolean,
	cancelName: () -> (),
	cancelRenameTask: () -> (),
	cancelTabs: () -> (),
	clearToast: () -> (),
	dismissToast: () -> (),
	showToast: (id: string, text: string?, offer: any?) -> (),

	-- Connects a button to its left and right click.
	ghost: Frame,
	bindButton: (
		button: TextButton,
		run: () -> boolean?,
		right: (() -> boolean?)?,
		owner: Scope.Scope?,
		documentAction: boolean?,
		keyboardOnly: boolean?
	) -> (),

	-- Messages about saving, and the list of open gradients.
	rebuild: (boolean?) -> (),
	selectCategory: (number | string) -> boolean,
	lastSource: Types.ValueSource?,
	lastEditable: boolean?,
	alive: () -> boolean,
	shown: () -> boolean,
	find: (id: string) -> Library.Preset?,
	refresh: () -> boolean,
	status: (ok: boolean, problem: string?) -> (),
	applyBuiltin: (index: number, variant: number?) -> boolean,
	close: () -> (),
	key: (string) -> boolean,
	nameKey: (InputObject) -> boolean,
	journal: typeof(GradientHistory.new(nil :: any, nil :: any, nil :: any)),

	-- Places the tabs and the list.
	styleTabs: () -> (),
	layoutTabs: () -> (),
	layout: () -> (),

	-- Which gradients a tab shows, and in what order.
	allItems: () -> { any },
	itemTab: (item: any, prefs: PresetLayout.Layout) -> string,
	catalog: () -> { any },
	saveLayout: (
		after: PresetLayout.Layout,
		before: PresetLayout.Layout?,
		tabsOnly: boolean?,
		nativeLabel: string?,
		ranks: { [string]: boolean }?
	) -> (boolean, any?, string?),
	moveToTab: (id: string, target: string, baseline: PresetLayout.Layout?) -> boolean,

	-- Hides, deletes and restores gradients.
	visibility: (id: string, hidden: boolean) -> boolean,
	hide: (id: string) -> boolean,
	undoHidden: () -> boolean,
	currentLayout: () -> PresetLayout.Layout?,
	restorable: (prefs: PresetLayout.Layout) -> { [string]: boolean },
	footerState: () -> (),
	undoShelf: () -> boolean,
	removeGradient: (id: string, baseline: PresetLayout.Layout?, expected: any?) -> boolean,
	confirmReset: (yes: boolean) -> boolean,
	restoreBuiltins: (fromQuick: boolean?) -> boolean,
	registry: any,
	toggleHidden: () -> boolean,
	restoreHidden: () -> boolean,

	-- Dragging a gradient to another place, tab or the trash.
	reorder: (from: string, onto: string) -> boolean,
	drag: any,
	updateSelection: () -> (),
	ghostPreview: GuiObject?,
	tabAtPointer: () -> TextButton?,
	markDrop: (button: TextButton?) -> (),
	clearGhost: () -> (),
	dragPress: (button: TextButton, event: InputObject) -> (),

	-- Saves the open gradient to the shelf.
	saveState: () -> (),
	saveCurrent: () -> (boolean, string?),

	-- One tile for every gradient.
	tile: (name: string, points: { Types.ColorPoint }) -> TextButton,
	flashRow: (id: string) -> (),

	-- Switches and drags tabs.
	tabMarker: Frame,
	outside: (event: InputObject) -> boolean,
	tabRight: (button: TextButton) -> boolean,
	tabPress: (button: TextButton, event: InputObject) -> (),
	toggleExpanded: () -> boolean,

	-- Renames a tab.
	tabDrag: any,
	sameContext: (state: any) -> boolean,
	beginTabRename: (tabKey: string) -> boolean,
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Shelf.new calls them.
	return table.clone(ports) :: any
end

return Context
