--!strict
-- Everything the parts of the Mouse page of Settings share. Mouse.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.
local Gestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Input = require(script.Parent.Parent.InputAdapter)
local Recorder = require(script.Parent.Parent.MouseRecorder)
local Scope = require(script.Parent.Parent.Scope)

local Context = {}

-- What Mouse.new received.
export type Ports = {
	page: ScrollingFrame,
	scope: Scope.Scope,
	prefs: any,
	add: (GuiObject, number) -> (),
	invoke: (string, any?) -> boolean,
	examples: any,
	hint: (GuiObject, string) -> (),
	redraw: () -> (),
	input: Input.Input?,
	diagnostics: TextButton,
}

-- One action that the user can change.
export type RowView = {
	root: Frame,
	number: TextLabel,
	fill: Frame,
	title: TextLabel,
	where: TextLabel,
	stripe: Frame,
	reset: TextButton,
	control: Frame,
	value: string,
	headerHeight: number?,

	-- A “hold” action has one button for every key, a gesture has one button that records.
	buttons: { [string]: TextButton },
	strokes: { [string]: UIStroke },
	gesture: TextButton?,
	off: TextButton?,
	offStroke: UIStroke?,

	-- A new gesture that another action already uses, until the user decides.
	conflict: any?,
	warning: GuiObject?,
	swap: GuiObject?,
	turnOff: GuiObject?,
	cancel: GuiObject?,
	pending: string?,
	pendingBefore: string?,
	pendingOther: string?,
	pendingOtherBefore: string?,
}

export type Context = Ports & {
	-- The rows and what they show now.
	views: { [string]: RowView },
	requestReset: (TextButton?) -> boolean,
	builtin: any,
	builtinFlow: { { root: GuiObject, heading: boolean } },
	setBuiltinExpanded: (boolean) -> boolean,
	mounted: boolean,
	helpRows: { [string]: GuiObject },
	updateHelp: (id: string) -> (),
	numberRow: (row: GuiObject, spec: Gestures.Spec) -> TextLabel,
	recorder: Recorder.Controller?,
	recordFrame: Frame?,
	recordingRow: any,
	beginRecording: (string) -> boolean,
	reset: TextButton?,
	render: () -> (),
	counter: TextLabel?,
	resolve: (string, string) -> boolean,

	-- Two actions on the same gesture.
	clearWarnings: () -> (),
	layoutConflict: (v: RowView) -> (),
	choose: (id: string, value: string) -> boolean,

	-- The buttons with the possible gestures.
	pill: (button: TextButton, id: string, value: string) -> number,

	-- Creates the page when it is first opened.
	ensure: () -> (),
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Mouse.new calls them.
	return table.clone(ports) :: any
end

return Context
