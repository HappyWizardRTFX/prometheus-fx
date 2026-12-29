--!strict
-- Everything the parts of the search in Settings share. Search.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.
local Scope = require(script.Parent.Parent.Scope)

local Context = {}

export type SettingInfo = { label: string?, page: string, icon: string?, fitAccuracy: boolean? }

export type Port = {
	frame: Frame,
	tabs: Frame,
	tabButtons: { [string]: TextButton },
	windowTitle: TextLabel,
	controls: any,
	scope: Scope.Scope,
	input: any?,
	prefs: any,
	examples: any,
	mouseView: any,
	invoke: (string, any?) -> boolean,
	chooseAccuracy: (string) -> boolean,
	accuracyMode: () -> string,
	toggleValue: (string) -> boolean,
	context: () -> SettingInfo,
	currentPage: () -> string,
	prepare: () -> boolean,
	busy: () -> boolean,
	render: () -> (),
	reveal: (string, string?, (() -> ())?) -> boolean,
	beginBinding: (string) -> boolean,
	removeBinding: ((string) -> boolean)?,
	recordingAction: (() -> string?)?,
	keySaving: (() -> boolean)?,
	resetAllSettings: ((TextButton?) -> boolean)?,
	resetAllShortcuts: ((TextButton?) -> boolean)?,
	canResetShortcuts: (() -> boolean)?,
	resetMouse: ((TextButton?) -> boolean)?,
	runtimePort: any?,
}

export type Option = { value: string, label: string }

export type Entry = {
	id: string,
	page: string,
	kind: string,
	title: string,
	hint: string,
	words: string?,
	icon: string?,
	keyName: string?,
	example: string?,
	options: { Option }?,
	button: string?,
	order: number,
	folded: string,
	get: (() -> any)?,
	set: ((any?, TextButton?) -> any)?,
	enabled: (() -> boolean)?,
	blocked: (() -> (string?, string?, (() -> any)?))?,
	dynamicHint: (() -> string)?,
	dynamicButton: (() -> string)?,
}

export type MarkPool = {
	holder: Frame,
	plates: { Frame },
}

export type Row = {
	entry: Entry,
	root: Frame,
	hit: TextButton,
	icon: Frame?,
	title: TextLabel,
	marks: MarkPool,
	hint: TextLabel,
	switch: any?,
	choiceBox: Frame?,
	choices: { [string]: TextButton },
	strokes: { [string]: UIStroke },
	button: TextButton?,
	remove: TextButton?,
	removeIcon: Frame?,
	fix: TextButton?,
	example: TextButton?,
	left: number,
}

export type SectionView = {
	root: Frame,
	icon: Frame,
	label: TextLabel,
	marks: MarkPool,
	chip: Frame,
	chipText: TextLabel,
}

-- What Search.new received.
export type Ports = {
	port: Port,
}

export type Context = Ports & {
	-- What is searched now.
	frame: typeof(((nil :: any) :: Port).frame),
	scope: typeof(((nil :: any) :: Port).scope),
	prefs: typeof(((nil :: any) :: Port).prefs),
	entries: { Entry },
	active: boolean,
	headerHovered: boolean,
	escapeStamp: number,
	pageY: number,
	pageHeight: number,
	lightPage: boolean,

	-- The search field.
	header: Frame,
	box: TextBox,
	syncHeaderOutline: () -> (),
	count: TextLabel,
	clear: TextButton,

	-- The list of results.
	overlay: Frame,
	dots: { [string]: Frame },
	subBar: Frame,
	results: ScrollingFrame,
	message: Frame,
	messageTitle: TextLabel,
	messageHint: TextLabel,
	footnote: TextLabel,

	-- The headings between results.
	headers: { [string]: SectionView },
	sectionHeader: (page: string) -> SectionView,
	paintSectionHeader: (page: string, mode: string, text: string, tokens: { string }) -> (),

	-- One row for every setting that matches.
	rows: { [string]: Row },
	makeRow: (entry: Entry) -> Row,

	-- Fills a row with the setting and the found words.
	paintRow: (row: Row, tokens: { string }) -> (),

	-- Finds the settings that match.
	lastCounts: { [string]: number },
	placeDots: (counts: { [string]: number }) -> (),
	refresh: () -> (),

	-- Opens, places and closes the search.
	place: (y: number, height: number, light: boolean) -> (),
	activate: () -> boolean,
	deactivate: () -> boolean,
	close: () -> boolean,

	-- Reacts to typing, clicks and keys.
	key: (name: string, control: boolean) -> boolean,
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Search.new calls them.
	return table.clone(ports) :: any
end

return Context
