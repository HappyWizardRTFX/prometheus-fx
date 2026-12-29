--!strict
-- Everything the parts of the New effect menu share. Menu.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change while the menu is open, and a
-- copy kept in a local variable would go stale.
local Confirm = require(script.Parent.Parent.ConfirmDialog)
local Creator = require(script.Parent.Parent.Parent.studio.EffectCreator)
local Input = require(script.Parent.Parent.InputAdapter)
local Layout = require(script.Parent.Parent.EffectPresetLayout)
local LifeTexture = require(script.Parent.Parent.LifeTexture)
local Model = require(script.Parent.Parent.Parent.studio.EffectPresets)
local Pictures = require(script.Parent.Parent.PresetPictures)
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Scope = require(script.Parent.Parent.Scope)

local Context = {}

export type Option = { kind: string, label: string }

export type Config = {
	model: Model.Controller,
	create: (Creator.Kind, string?, string?) -> Model.Result,
	apply: (string, string?) -> Model.Result,
	picturePort: LifeTexture.Port?,
	newMenus: (() -> (string, string))?,
	appearance: Preferences.Settings?,
}

export type Item = {
	id: string,
	name: string,
	wire: string?,
	readonly: boolean,
	problem: string?,
	group: number?,
}

export type Row = {
	id: string,
	item: Item,
	scope: Scope.Scope,
	button: TextButton,
	name: TextLabel,
	picture: ImageLabel,
	missing: Frame,
	more: TextButton,
	hover: boolean,
	stroke: UIStroke,
	dot: Frame,
}

export type Intent = {
	action: string,
	id: string?,
	wire: string?,
	kind: Creator.Kind,
	epoch: number,
	context: any,
	target: Instance?,
	selection: { Instance },
}

-- What Menu.new received.
export type Ports = {
	widget: DockWidgetPluginGui,
	rail: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	options: { Option },
	hint: (TextButton, string) -> (),
	available: (string) -> (boolean, string),
	beforeOpen: () -> (),
	getMode: () -> string,
	setMode: (string) -> (),
	anchor: TextButton?,
	config: Config,
}

export type Context = Ports & {
	-- The frames, buttons and labels of the menu.
	model: Model.Controller,
	host: GuiBase2d,
	button: TextButton,
	glyphs: { [string]: Frame },
	shield: TextButton,
	overlay: Frame,
	frame: Frame,
	frameStroke: UIStroke,
	body: ScrollingFrame,
	header: Frame,
	title: Frame,
	search: TextBox,
	plus: TextButton,
	plusVisual: Frame,
	plusIcon: Frame,
	list: ScrollingFrame,
	empty: TextLabel,
	firstHint: TextLabel,
	notice: TextLabel,
	divider: Frame,
	caption: TextLabel,
	captionPrefix: TextLabel,

	-- The fields for the name of a new preset.
	editor: Frame,
	editorMissing: Frame,
	editorPicture: ImageLabel,
	name: TextBox,
	editHint: TextLabel,
	save: TextButton,
	cancel: TextButton,
	saveVisual: Frame,
	cancelVisual: Frame,

	-- The small menu of one preset: Apply, Rename and Delete.
	submenu: ScrollingFrame,
	subStroke: UIStroke,
	singleAction: boolean,
	applyHover: UIStroke?,
	subButtons: { [string]: TextButton },

	-- What the menu remembers while it is open.
	rows: { [string]: TextButton },
	rowIcons: { [string]: Frame },
	modeDots: { [string]: Frame },
	dialog: typeof(Confirm.get(nil :: any)),
	presetRows: { [string]: Row },
	shown: { Item },
	opened: boolean,
	destroyed: boolean,
	epoch: number,
	generation: number,
	selectedId: string,
	subId: string?,
	subWire: string?,
	deleteId: string?,
	deleteWire: string?,
	query: string,
	message: string,
	layout: Layout.Result?,
	renderedDraft: Model.Draft?,
	suppressText: boolean,
	suppressBlur: boolean,
	suspendBlur: boolean,
	busy: boolean,
	jobKind: string?,
	queued: Intent?,
	freeze: boolean,
	refreshPending: boolean,
	pressEnd: RBXScriptConnection?,
	held: RBXScriptConnection?,
	openPoint: Vector2?,
	quickBusy: boolean,
	dismissal: RBXScriptConnection?,
	jobs: { [thread]: boolean },
	picturePass: boolean,
	renamed: { id: string, before: string, after: string, epoch: number }?,
	refresh: () -> (),
	close: () -> (),
	perform: (Intent) -> Model.Result,
	submit: (Intent) -> boolean,
	selectMode: (string) -> boolean,
	owner: any,
	presentation: string,
	holdMode: boolean,
	holdBinder: (() -> boolean)?,
	ringScope: Scope.Scope?,
	ring: any,
	ringPage: number,
	ringHover: number,
	ringLocateCurrent: boolean,
	ringFit: number,
	ringQuarter: number,
	ringInnerHover: number,
	ringFrame: number,
	ringItems: { Item },
	ringBase: Intent?,
	renderRing: () -> (),
	ringPoint: (Vector2) -> boolean,
	releaseAt: (Vector2, boolean) -> boolean,
	wheel: (InputObject) -> boolean,
	refreshRingPictures: () -> (),
	launcherKeyboard: ((InputObject) -> ())?,
	classicWarmImage: ImageLabel?,
	classicPreload: thread?,

	-- Loads the pictures of presets.
	primeClassic: () -> (),
	showId: (id: string) -> (),
	updatePictures: () -> (),
	requestPictures: () -> (),

	-- Remembers what the user pressed, so a late answer cannot change another menu.
	pictures: typeof(Pictures.new(nil :: any, nil :: any, nil :: any)),
	current: (intent: Intent) -> boolean,
	capture: (action: string, id: string?, wire: string?) -> Intent,
	itemFor: (id: string) -> Item?,
	canCreate: (item: Item?, kind: string) -> boolean,
	focusName: () -> (),

	-- Connects a button to what it does.
	unfreeze: () -> (),
	bindAction: (
		control: TextButton,
		ownScope: Scope.Scope,
		action: string,
		id: (() -> (string?, string?))?,
		accept: (() -> boolean)?
	) -> (),

	-- One row for every preset.
	paintRow: (row: Row) -> (),
	pointPreset: (id: string) -> boolean,
	canCreateAt: (row: Row, point: Vector2) -> boolean,
	removeRows: () -> (),
	makeRow: (item: Item) -> Row,

	-- Places the small menu next to its row.
	placeSubmenu: () -> (),

	-- Opens and closes the menu.
	open: (
		errorMessage: string?,
		at: Vector2?,
		variant: string?,
		holding: boolean?,
		bindHold: (() -> boolean)?
	) -> (),

	-- Finds what is under the mouse.
	atPoint: (point: Vector2) -> string?,
	presetAt: (point: Vector2) -> Row?,
	ringAt: (point: Vector2) -> (string?, number?),

	-- The ring of presets that opens while the button is held.
	createLast: () -> boolean,

	-- The button that opens the menu.
	newLease: any,
	press: (event: InputObject, anchorPoint: Vector2?) -> (),

	-- Keys while the menu is open.
	key: (keyName: string, modified: boolean) -> boolean,
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Menu.new calls them.
	return table.clone(ports) :: any
end

return Context
