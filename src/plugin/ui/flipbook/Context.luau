--!strict
-- Everything the parts of the flipbook preview share. View.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.
local Draft = require(script.Parent.Parent.TextDraft)
local Grid = require(script.Parent.Parent.TextureGrid)
local Gui = require(script.Parent.Parent.Gui)
local Input = require(script.Parent.Parent.InputAdapter)
local Properties = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Scope = require(script.Parent.Parent.Scope)

local Context = {}

export type Record = (string, () -> boolean, () -> boolean, ((boolean) -> boolean)?) -> () -> boolean

export type Ports = {
	ghost: (string, string, Vector2) -> TextButton,
	hint: ((TextButton, string) -> ())?,
	apply: (Properties.Patch) -> boolean,
	notice: (string) -> (),
	place: () -> (),
	source: () -> (Content?, boolean),
	record: Record?,
	smallParent: Frame?,
	quick: {
		poll: (string) -> (boolean, string?),
		open: () -> boolean,
		apply: (Properties.Patch) -> boolean,
		current: () -> string?,
		capture: () -> (Properties.State?, ((Properties.Patch) -> (boolean, string?))?),
	}?,
}

-- What View.new received.
export type Received = {
	canvas: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	ports: Ports,
}

export type Context = Received & {
	-- What the preview shows now.
	state: typeof(Properties.read(nil :: any)),
	mode: Enum.ParticleFlipbookMode,
	columns: number,
	rows: number,
	speed: typeof(Properties.speed(nil :: any)),
	showing: boolean,
	frame: number,
	phase: number,
	heartbeat: RBXScriptConnection?,
	random: Random,
	grid: typeof(Grid.new(nil :: any, nil :: any)),

	-- The sheet, the frame number and the corner buttons.
	window: Frame,
	sheet: ImageLabel,
	layout: TextButton,
	layoutIcon: Frame,
	play: TextButton,
	playIcon: Frame,
	stopIcon: Frame,
	caption: TextLabel,

	-- Draws one frame and moves to the next.
	paint: () -> (),
	positionFrame: () -> (),
	advance: (dt: number) -> (),
	stop: () -> boolean,

	-- The menu with the grid and the speed.
	menuTop: number,
	defaultWidth: number,
	menuHeight: number,
	requestedWidth: number,
	shield: Frame,
	menu: ScrollingFrame,
	owner: { closed: boolean, message: string, emit: (self: any) -> () },
	revision: number,
	epoch: number,
	fields: {
		{
			box: TextBox,
			draft: typeof(Draft.bind(nil :: any, nil :: any, nil :: any, nil :: any)),
			read: () -> number,
		}
	},
	pendingCustom: TextBox?,
	closeMenu: (commit: boolean?) -> boolean,
	choose: (value: Enum.ParticleFlipbookLayout) -> boolean,
	resetSingle: () -> boolean,

	-- The tiles that choose a grid.
	label: (
		parent: GuiObject,
		name: string,
		text: string,
		x: number,
		y: number,
		width: number,
		height: number,
		size: number?
	) -> TextLabel,
	normalFill: typeof(Gui.tint(nil :: any, nil :: any)),
	fieldOutline: typeof(Gui.tint(nil :: any, nil :: any)),
	tiles: { { button: TextButton, stroke: UIStroke, caption: TextLabel, icon: Frame } },
	optionButtons: { [string]: TextButton },
	layoutsByName: { [string]: Enum.ParticleFlipbookLayout },
	gridChoices: { Registry.Option },
	custom: TextButton,
	customLabel: TextLabel,
	multiply: TextButton,
	axisSelection: { (boolean) -> () },
	paintSelection: () -> (),

	-- The number fields of the menu.
	numberField: (...any) -> TextBox,
	columnsBox: TextBox,
	rowsBox: TextBox,
	bothBox: TextBox,
	divider: Frame,
	speedBox: TextBox,
	speedUnit: TextLabel,

	-- Opens, resizes and closes the menu.
	resize: () -> (),
	toggleMenu: () -> boolean,
	focusField: (box: TextBox) -> boolean,
	grip: TextButton,
	setWidth: (width: number) -> boolean,

	-- The commands that Quick Favorites can run.
	canQuick: () -> boolean,
	quickPoll: (action: string) -> (boolean, string?),
	openForQuick: () -> boolean,

	-- What the corner buttons do.
	togglePlay: (allowPending: boolean?) -> boolean,
}

function Context.new(ports: Received): Context
	-- The parts fill in the other fields in the order View.new calls them.
	return table.clone(ports) :: any
end

return Context
