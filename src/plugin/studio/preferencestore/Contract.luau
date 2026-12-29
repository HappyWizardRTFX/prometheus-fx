--!strict
-- What the saved settings of the user holds and can do.
local RailLayout = require(script.Parent.Parent.Parent.editor.RailLayout)
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Layout = require(script.Parent.Parent.Parent.editor.PresetLayout)

export type Fields = { [string]: boolean }

export type SaveScope = { fields: Fields, tolerances: Fields, fitModes: Fields }

export type SaveReceipt = {
	before: Preferences.Settings,
	after: Preferences.Settings,
	scope: SaveScope,
	observed: boolean?,
	confirmed: boolean?,
}

export type Window = {
	model: Preferences.Settings,
	baseline: Preferences.Settings,
	pendingBaseline: Preferences.Settings?,
	scope: SaveScope?,
	receipts: { SaveReceipt },
}

export type Store = {
	pluginInstance: Plugin,
	loaded: boolean,
	closed: boolean,
	rebase: { model: Preferences.Settings, before: Preferences.Settings }?,
	pending: Preferences.Settings?,
	appearanceIntent: { [string]: boolean }?,
	appearanceModel: Preferences.Settings?,
	window: Window?,
	projected: ((Fields) -> ())?,
	attempts: number,
	retireBindings: boolean?,
	busy: boolean,
	nextAt: number,
	onError: (string) -> (),

	-- What it can do.
	canSave: (self: Store) -> boolean,
	tick: (self: Store) -> boolean,
	save: (
		self: Store,
		prefs: Preferences.Settings,
		appearanceIntent: Fields?,
		explicit: boolean?
	) -> (boolean, Preferences.Settings?, Preferences.Settings?, SaveReceipt?),
	readLayout: (self: Store, model: Preferences.Settings) -> (Layout.Layout?, string?),
	patchLayout: (
		self: Store,
		model: Preferences.Settings,
		before: Layout.Layout,
		after: Layout.Layout
	) -> (boolean, string?),
	patchSavedColors: (
		self: Store,
		model: Preferences.Settings,
		edit: ({ string }) -> boolean
	) -> (boolean, string?),
	getHidden: (self: Store, model: Preferences.Settings, id: string) -> (boolean?, string?),
	patchHidden: (
		self: Store,
		model: Preferences.Settings,
		id: string,
		hidden: boolean
	) -> (boolean, string?),
	confirm: (self: Store) -> boolean,
	readQuickMenu: (self: Store, model: Preferences.Settings) -> (any, string?),
	patchUserSettings: (
		self: Store,
		model: Preferences.Settings,
		edits: { any },
		backwards: boolean
	) -> (boolean, string?),
	patchQuickMenu: (
		self: Store,
		model: Preferences.Settings,
		expected: any,
		desired: any,
		guard: (() -> boolean)?
	) -> (boolean, string?),
	patchRail: (
		self: Store,
		model: Preferences.Settings,
		expected: RailLayout.State,
		desired: RailLayout.State,
		expectedTop: number?,
		desiredTop: number?
	) -> (boolean, string?),
	patchRailOrder: (
		self: Store,
		model: Preferences.Settings,
		expected: { string },
		desired: { string }
	) -> (boolean, string?),
	readCurveLibrary: (self: Store, model: Preferences.Settings) -> (string?, string?),
	patchCurveLibrary: (
		self: Store,
		model: Preferences.Settings,
		expected: string,
		desired: string,
		guard: (() -> boolean)?
	) -> (boolean, string?),
	readShortcuts: (self: Store, model: Preferences.Settings) -> (boolean, string?),
	patchShortcut: (
		self: Store,
		model: Preferences.Settings,
		name: string,
		expected: string,
		desired: string,
		guard: (() -> boolean)?
	) -> (boolean, string?),
	patchBindings: (
		self: Store,
		model: Preferences.Settings,
		kind: string,
		expected: { [string]: string },
		desired: { [string]: string },
		guard: (() -> boolean)?
	) -> (boolean, string?),
	patchMouse: (
		self: Store,
		model: Preferences.Settings,
		desired: { [string]: string },
		guard: (() -> boolean)?
	) -> (boolean, string?),
	close: (self: Store) -> (),
}

return nil
