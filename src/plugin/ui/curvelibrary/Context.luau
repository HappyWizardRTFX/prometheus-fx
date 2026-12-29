--!strict
-- Everything the parts of the row of saved curves share. Row.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.
local Action = require(script.Parent.Parent.ActionLease)
local Confirm = require(script.Parent.Parent.ConfirmDialog)
local CurvePreset = require(script.Parent.Parent.Parent.editor.CurvePreset)
local Draft = require(script.Parent.Parent.TextDraft)
local Input = require(script.Parent.Parent.InputAdapter)
local Library = require(script.Parent.Parent.Parent.editor.CurveLibrary)
local Scope = require(script.Parent.Parent.Scope)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Thumbnail = require(script.Parent.Parent.CurveThumbnail)
local Types = require(script.Parent.Parent.Parent.Shared.Types)

local Context = {}

export type Ports = {
	read: () -> (string?, string?),
	patch: (string, string, (() -> boolean)?) -> (boolean, string?),
	context: () -> Draft.Context?,
	generation: () -> number,
	getSession: () -> Session.Session?,
	definition: () -> Types.PropertyDefinition,
	settle: () -> boolean,
	apply: (string, boolean?) -> boolean,
	available: () -> boolean,
	message: (string) -> (),
	record: ((string, string, string) -> () -> boolean)?,
	createThumbnail: ((buffer) -> EditableImage)?,
}

-- What Row.new received.
export type Received = {
	view: any,
	overlays: Frame,
	input: Input.Input,
	scope: Scope.Scope,
	ports: Ports,
}

export type Context = Received & {
	-- What the row shows now.
	list: ScrollingFrame,
	dialog: typeof(Confirm.get(nil :: any)),
	model: typeof(Library.defaults()),
	wire: string,
	generation: number,
	busy: boolean,
	closed: boolean,
	shownWire: string,
	menuGeneration: number,
	readable: boolean,
	rowError: string?,
	actions: { [string]: any },
	bound: { [TextButton]: boolean },
	buttonActions: { [TextButton]: any },
	thumbnail: typeof(Thumbnail.new(nil :: any, nil :: any)),
	thumbnailTask: thread?,
	thumbnailsAgain: boolean,
	menuContext: Draft.Context?,
	menuAction: (() -> boolean)?,
	menuAnchor: Vector2,
	undoBefore: string?,
	undoExpected: string?,
	undoTask: thread?,
	sharedUndo: (() -> boolean)?,
	drag: any,
	rebuild: () -> (),
	refreshImages: () -> (),
	press: (TextButton?, InputObject) -> (),

	-- The menu, the message with Undo and the dragged copy.
	shield: Frame,
	menu: Frame,
	choice: TextButton,
	toast: Frame,
	toastText: TextLabel,
	undoButton: TextButton,
	ghost: Frame,
	marker: Frame,

	-- Shows a message and offers Undo.
	current: (old: Draft.Context?) -> boolean,
	closeMenu: () -> (),
	dismissMenu: (event: InputObject) -> boolean,
	clearGhost: () -> (),
	collapseTask: thread?,
	clearUndo: (immediate: boolean?) -> (),
	placeToast: () -> (),
	activity: (event: InputObject) -> (),

	-- Reads and changes the saved curves.
	read: () -> boolean,
	change: (
		nextModel: Library.Model,
		message: string,
		oldContext: Draft.Context?,
		offerUndo: boolean?
	) -> boolean,

	-- Saves, duplicates, deletes and restores curves.
	makeData: () -> (CurvePreset.Data?, string?),
	duplicate: (data: CurvePreset.Data) -> string?,
	save: () -> boolean,
	remove: (id: string) -> boolean,
	restore: () -> boolean,
	undo: () -> boolean,

	-- The menu of one curve.
	placeMenu: () -> (),
	openMenu: (kind: string, id: string?) -> (),
	menuLease: typeof(Action.bind(
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any
	)),

	-- Drags a curve to another place.
	move: (point: Vector2, delta: Vector2, dt: number) -> (),
	blankHeader: () -> boolean,
	finish: (cancel: boolean) -> (),

	-- Draws the curves and their pictures.
	clearImages: () -> (),

	-- Reacts to scrolling, resizing and closing.
	background: (event: InputObject) -> boolean,
}

function Context.new(ports: Received): Context
	-- The parts fill in the other fields in the order Row.new calls them.
	return table.clone(ports) :: any
end

return Context
