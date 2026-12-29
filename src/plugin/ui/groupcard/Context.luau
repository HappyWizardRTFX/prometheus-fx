--!strict
-- Everything the parts of the card of a selected group share. Card.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.
local Draft = require(script.Parent.Parent.TextDraft)
local Input = require(script.Parent.Parent.InputAdapter)
local Playing = require(script.Parent.Parent.PreviewPlaying)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Scope = require(script.Parent.Parent.Scope)

local Context = {}

Context.MAX_ROWS = 48
Context.ROW_PITCH = 36

export type Skipped = { name: string, reason: string }

export type State = {
	title: string,
	count: number,
	previewable: number,
	preparing: boolean,
	stoppable: boolean,
	replay: boolean,
	playing: boolean?,
	timer: boolean,
	elapsed: number,
	phase: string,
	skipped: { Skipped },
	message: string,
}

export type Ports = {
	light: (() -> boolean)?,
	context: () -> Draft.Context?,
	generation: () -> number,
	settle: () -> boolean,
	emit: () -> boolean,
	stop: () -> (),
	replay: (boolean) -> boolean,
	state: () -> State,
	hint: (GuiObject, string, Scope.Scope?) -> (),
	members: (() -> { any })?,
	committed: ((any) -> ())?,
	select: ((any) -> ())?,
	primary: ((any) -> boolean)?,
	primarySpacing: (() -> boolean)?,
	parentLabel: ((any) -> string?)?,
	usePrimary: ((any) -> boolean)?,
	openEmitter: ((Instance) -> boolean)?,
	canUsePrimary: ((any) -> boolean)?,
	-- "solo" | "hidden" | "normal" | "outside" | "blocked"
	soloState: ((any) -> string)?,
	solo: ((any, { any }?) -> (boolean, string))?,
	soloAll: (({ any }, boolean) -> (boolean, string))?,
	soloActive: (() -> boolean)?,
	clearSolo: (() -> (boolean, string))?,
}

export type Chip = { frame: Frame, label: TextLabel }

export type RowView = {
	frame: TextButton,
	eye: TextButton,
	eyeStroke: UIStroke,
	selectionStroke: UIStroke,
	eyeOn: Frame,
	eyeOff: Frame,
	name: TextLabel,
	primaryMark: Frame?,
	chips: Frame,
	roblox: Frame,
	stream: Chip,
	burst: Chip,
	right: Frame,
	down: Frame,
}

export type RowData = {
	emitter: any,
	config: Schema.ConfigV2?,
	name: string,
	controlled: boolean,
	parentLabel: string?,
}

-- What Card.new received.
export type Received = {
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	ports: Ports,
}

export type Context = Received & {
	-- The frames, buttons and labels of the card.
	root: Frame,
	viewport: ScrollingFrame,
	playing: typeof(Playing.new(nil :: any)),
	title: TextLabel,
	secondary: any,
	count: TextLabel,
	buttons: { [string]: TextButton },
	emitFeedback: any,
	stopIcon: Frame,
	loopIcon: Frame,
	loopStroke: UIStroke,
	soloAllIcon: Frame,
	soloAllStroke: UIStroke,
	timer: TextLabel,
	problem: TextButton,
	message: TextLabel,
	list: Frame,
	more: TextLabel,

	-- What the card remembers: opened rows, chosen rows and the last press.
	primaryChoice: TextButton?,
	choiceTarget: any,
	choiceFrame: GuiObject?,
	detailRows: { Frame },
	detailScope: Scope.Scope,
	rowScope: Scope.Scope,
	preparedRows: { scope: Scope.Scope, views: { RowView }, dispose: () -> () }?,
	rendering: boolean,
	render: () -> (),
	queue: () -> (),
	note: string,
	opened: { [any]: any },
	lastOpen: any,
	listApi: any,
	closeEditor: (emitter: any) -> (),
	closeEditors: () -> (),

	-- Reads the emitters of the group.
	expanded: boolean,
	detailsKey: string?,
	timerStamp: number?,
	actions: { [string]: any },
	rows: { RowData },
	views: { RowView },
	memberKey: string,
	overflow: number,
	dirty: boolean,
	picked: { [any]: boolean },
	anchor: any,
	lastPress: { emitter: any, generation: number, at: number, point: Vector2, anchor: any, picked: boolean? }?,
	rebuild: (skipped: { Skipped }) -> (),

	-- Solo for the whole list.
	settle: () -> boolean,
	soloAllState: (eligible: { any }?) -> (boolean, boolean),
	clearSolo: () -> boolean,

	-- Chooses rows with Shift and Ctrl, and opens a row.
	selectedMembers: () -> { any },
	rowPress: (index: number, event: InputObject) -> boolean,
	solo: (index: number) -> boolean,
	toggleOpen: (index: number) -> boolean,

	-- Creates the parts of one row.
	rawRow: (index: number) -> RowView,

	-- Creates and reuses the rows.
	makeRow: (index: number, owner: Scope.Scope) -> RowView,
	prepareRows: (memberCount: number) -> (() -> ())?,

	-- Reads what every row must show.
	readRows: () -> (),

	-- Draws the rows.
	renderEditors: () -> number,
	renderList: (area: { x: number, y: number, w: number, h: number }?) -> (),

	-- Starts and stops the card together with its page.
	updateVisibility: (nextVisible: boolean, keepPicks: boolean?) -> (),
}

function Context.new(ports: Received): Context
	-- The parts fill in the other fields in the order Card.new calls them.
	return table.clone(ports) :: any
end

return Context
