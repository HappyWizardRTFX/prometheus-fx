--!strict
export type Observer = {
	enabled: () -> boolean,
	set: (boolean) -> (),
	record: (InputObject, GuiObject, boolean) -> (),
	snapshot: () -> { enabled: boolean, frame: number, events: number, identities: number },
}

export type Steps = { base: number, shift: number, ctrl: number }

local Theme = require(script.Parent.ThemeRegistry)

export type Spec = {
	visual: GuiObject?,
	hoverColor: Theme.ColorRef?,
	showHoverStroke: boolean?,
	showFocusStroke: boolean?,
	focusTarget: TextBox?,
	showBadge: boolean?,
	read: () -> number?,
	begin: () -> boolean,
	change: (number) -> boolean,
	finish: (boolean) -> (),
	clamp: (number) -> number,
	steps: () -> Steps,
	prepare: (() -> boolean)?,
	valid: (() -> boolean)?,
	pending: (() -> boolean)?,
	format: ((number) -> string)?,
}

export type Entry = { enter: (GuiObject?) -> (), leave: () -> (), target: GuiObject }

export type Controller = {
	attach: ({ GuiObject }, Spec, any) -> Entry,
	route: (InputObject, GuiObject) -> boolean,
	owns: (GuiObject) -> boolean,
	at: ((GuiObject, Vector2) -> GuiObject?)?,
	finish: (boolean) -> (),
	tick: () -> (),
	active: () -> boolean,
	count: () -> number,
	clearHover: () -> (),
}

export type Extra = {
	caption: boolean?,
	hoverColor: Theme.ColorRef?,
	showFocusStroke: boolean?,
	showBadge: boolean?,
	steps: () -> Steps,
	change: ((number) -> boolean)?,
	clamp: ((number) -> number)?,
	prepare: (() -> boolean)?,
	valid: (() -> boolean)?,
	pending: (() -> boolean)?,
}

return {}
