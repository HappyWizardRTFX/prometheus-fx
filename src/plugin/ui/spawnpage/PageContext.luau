--!strict
-- Everything the parts of the Emitter page share. View.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.
local Binding = require(script.Parent.Parent.Parent.studio.SpawnBinding)
local EmptyField = require(script.Parent.Parent.EmptyField)
local GameScriptRow = require(script.Parent.Parent.GameScriptRow)
local Input = require(script.Parent.Parent.InputAdapter)
local Panel = require(script.Parent.Parent.InGamePanel)
local Scope = require(script.Parent.Parent.Scope)
local ScrollFieldClip = require(script.Parent.Parent.ScrollFieldClip)
local Strip = require(script.Parent.Parent.TimelineStrip)

local PageContext = {}

export type Options = {
	requestRender: (() -> ())?,
	inGameGeometry: Panel.Geometry?,
	light: (() -> boolean)?,
	hint: (TextButton, string, Scope.Scope?) -> (),
	play: (boolean) -> (),
	stop: (boolean) -> (),
	live: () -> boolean,
	setLive: (boolean) -> (),
	placeCopy: () -> (),
	runtime: () -> (string, string),
	grouped: (() -> boolean)?,
	groupAutoPlayDiffers: (() -> boolean)?,
	install: () -> (),
	code: () -> string,
	import: (() -> ())?,
	importHint: (() -> string?)?,
	settings: (() -> boolean)?,
	runtimeState: (() -> string)?,
	autoAdded: (() -> boolean)?,
	-- Selects the object that blocks the PFX game script (Conflict state).
	revealConflict: (() -> ())?,
	review: (() -> (boolean, string, string))?,
	replaying: (() -> boolean)?,
	toggleReplay: (() -> ())?,
	layout: () -> string,
	timeline: () -> boolean,
	timer: (() -> (boolean, number, string, boolean))?,
	emitting: (() -> boolean)?,
	playing: (() -> boolean)?,
	canStop: (() -> boolean)?,
	-- Answers for a plain stream and for a whole group. A plain stream that
	-- Roblox emits returns false without a reason.
	canPreview: (() -> (boolean, string?))?,
}

-- What View.new received.
export type Ports = {
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	options: Options,
}

export type Context = Ports & {
	-- The scrolling page.
	root: Frame,
	scroll: ScrollingFrame,
	clipFields: typeof(ScrollFieldClip.new(nil :: any, nil :: any)),
	body: Frame,
	small: TextLabel,

	-- What the page shows now.
	empty: typeof(EmptyField.new(nil :: any, nil :: any)),
	wasEmpty: boolean,
	layout: any,
	layouts: { [string]: { scope: Scope.Scope, view: any } },
	currentLayout: string,
	generation: number,
	observedEpoch: typeof(((nil :: any) :: Binding.Binding).epoch),
	renderCount: number,
	rendering: boolean,
	render: () -> (),
	footer: any,
	popup: any,
	header: any,
	controls: { [string]: any },
	fields: { any },

	-- Plays and stops the effect from the header.
	overlayChanged: () -> (),
	context: () -> (),
	settle: () -> boolean,
	changed: () -> (),
	closePopovers: () -> (),
	grouped: () -> boolean,
	oneTarget: () -> boolean,
	openGameCode: () -> boolean,
	preview: () -> (boolean, string?),
	play: (group: boolean) -> (),

	-- The header and the Game Script row.
	gameRow: typeof(GameScriptRow.new(nil :: any)),
	gameActions: { [string]: any },

	-- The rows of the page and the messages above them.
	timeline: typeof(Strip.new(nil :: any, nil :: any, nil :: any, nil :: any, nil :: any)),
	rowHeight: () -> number,
	status: TextLabel,
	outside: { root: Frame, label: TextLabel, button: TextButton, action: any },
	import: { root: Frame, label: TextLabel, button: TextButton, action: any },
	rateWarning: { root: Frame, label: TextLabel, button: TextButton, action: any },

	-- The message about settings that cannot be read.
	recovery: Frame,
	recoveryHeight: () -> number,

	-- The playing time.
	paintTimer: () -> (),

	-- Builds the fields of the current mode.
	mountLayout: () -> boolean,
}

function PageContext.new(ports: Ports): Context
	-- The parts fill in the other fields in the order View.new calls them.
	return table.clone(ports) :: any
end

return PageContext
