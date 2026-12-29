--!strict
-- Everything the parts of Quick Favorites share. Quick.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.
local Input = require(script.Parent.Parent.InputAdapter)
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Scope = require(script.Parent.Parent.Scope)

local Context = {}

export type CachedRow = {
	button: TextButton,
	scope: Scope.Scope,
	appearance: string,
	index: number,
	width: number,
	data: any,
}

-- What Quick.new received.
export type Ports = {
	parent: GuiObject,
	scope: Scope.Scope,
	input: Input.Input,
	model: any,
	ports: any,
}

export type Context = Ports & {
	-- The windows of Quick Favorites.
	registry: Registry.Registry,
	shield: Frame,
	layer: Frame,
	handlers: { [any]: any },
	opened: boolean,
	applying: boolean,
	live: { [any]: any },
	anchor: Vector2,
	rows: { any },
	selected: number,
	titleWidths: { [any]: any },
	timings: { storage: number, poll: number, layout: number, rows: number },
	sourceEpoch: any,
	observed: any,
	revision: any,
	windowFirst: number,
	windowLast: number,
	contextScope: Scope.Scope,
	choiceScope: Scope.Scope,
	window: { [number]: CachedRow },
	windowCache: Frame,
	openEpoch: number,
	pendingChoice: thread?,
	numberEdit: { submit: (boolean?) -> (), box: TextBox }?,
	redraw: () -> (),
	close: () -> (),
	contextMenu: (Registry.Binding, Vector2, any?, GuiObject?) -> (),
	choose: (any, Vector2?) -> (),
	main: any,
	source: any,
	item: any,
	choices: any,
	body: ScrollingFrame,
	empty: TextLabel,
	turnOn: TextButton,

	-- Closes the menu and its submenus.
	place: (view: any, point: Vector2, width: number, height: number) -> (number, number),
	fixedKey: (command: any) -> string?,
	keyText: (command: any) -> string,
	cancelChoiceTimer: () -> (),
	clearChoices: () -> (),
	clearSubmenus: () -> (),

	-- Creates one row of the menu.
	row: (
		container: GuiObject,
		own: Scope.Scope,
		width: number,
		y: number,
		data: any,
		run: () -> (),
		right: ((TextButton) -> ())?,
		hover: (() -> ())?
	) -> TextButton,

	-- Shows a list of actions next to a row.
	menu: (view: any, point: Vector2, title: string, entries: { any }, own: Scope.Scope) -> (),
	execute: (data: any) -> (),

	-- Types a number inside the menu.
	editNumber: (editor: Registry.NumberEdit, point: Vector2, title: string, layout: string?) -> (),

	-- Opens the menu.
	open: () -> boolean,

	-- Keys while the menu is open.
	key: (name: string, shift: boolean, control: boolean, alt: boolean) -> boolean,

	-- Clicks while the menu is open.
	press: (event: any, hit: any) -> boolean,
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Quick.new calls them.
	return table.clone(ports) :: any
end

return Context
