--!strict
-- Everything the parts of the theme registry share. Registry.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.
local AccentPalette = require(script.Parent.Parent.AccentPalette)
local Defaults = require(script.Parent.Parent.Parent.editor.NewEffectDefaults)
local LightPalette = require(script.Parent.Parent.LightPalette)
local StudioPalette = require(script.Parent.Parent.StudioPalette)
local ThemeInk = require(script.Parent.Parent.ThemeInk)
local Tint = require(script.Parent.Parent.Parent.editor.ThemeTint)

local Context = {}

export type ColorRef = { themeToken: string, base: Color3, guards: { Tint.Guard }?, authored: boolean? }

export type FullTint = {
	setting: Defaults.Tint,
	base: Color3,
	guards: { Tint.Guard },
	color: Color3,
	baseline: number,
}

export type Binding = {
	ref: ColorRef,
	applied: Color3,
	mint: Color3,
	baseline: number,
	accent: string,
	full: FullTint?,
}

export type TintBatch = {
	base: Color3,
	guards: { Tint.Guard },
	entries: { Binding },
	color: Color3,
	violations: number,
}

export type Controller = {
	changed: RBXScriptSignal,
	paint: (Instance, string, Color3 | ColorRef) -> (),
	textMinimum: (Instance, number) -> (),
	setTint: (Defaults.Tint) -> (),
	setMode: (string) -> (),
	setAccent: (string, Defaults.Tint?) -> (),
	setLightBrightness: (string) -> (),
	mode: () -> string,
	accentColor: () -> Color3,
	close: () -> (),
	invalidate: () -> (),
	reconcile: () -> (),
	stats: (
	) -> {
		entries: number,
		objects: number,
		visited: number,
		changed: number,
		baselineViolations: number,
		tintAmount: number,
		tintRechecks: number,
		pendingTintRecheck: boolean,
		droppedBindings: { any },
	},
}

-- What Registry.new received.
export type Ports = {
	root: Instance,
	initial: Defaults.Tint,
	studioPort: StudioPalette.Port?,
	absoluteContrast: boolean?,
}

export type Context = Ports & {
	-- The theme now and the parts that follow it.
	setting: typeof(Defaults.tint(nil :: any)),
	rows: { [Instance]: { [string]: Binding } },
	textMinimums: { [Instance]: number },
	accentId: AccentPalette.Id,
	accentCustom: typeof(AccentPalette.custom(nil :: any)),
	accentKey: typeof(AccentPalette.key(nil :: any, nil :: any)),
	mode: string,
	lightBrightness: LightPalette.Step,
	lightTintCache: { [string]: Color3 },
	colors: StudioPalette.Colors?,
	studioColors: StudioPalette.Colors?,
	inks: typeof(StudioPalette.text(nil :: any, {}))?,
	signal: RBXScriptConnection?,
	closed: boolean,
	themeChanged: BindableEvent,
	dirty: boolean,
	amount: number,
	reconcile: () -> (),
	tintRecheck: thread?,
	tintRechecks: number,
	appearance: typeof(ThemeInk.new(nil :: any, nil :: any))?,
	visited: number,
	changed: number,
	droppedBindings: { any },
	lastStudioHighlight: Color3?,
	syncedAccent: Defaults.Tint?,
	contrastCache: { [string]: Color3 }?,

	-- Keeps text and controls readable on their background.
	rehue: (color: Color3, base: Color3, token: string) -> Color3,
	nativeControlColor: (
		instance: Instance,
		property: string,
		token: string,
		color: Color3,
		requirements: { Tint.Guard }?
	) -> Color3,
	accentContainerColor: (instance: Instance, property: string, token: string, color: Color3) -> Color3,
	sameGuards: (a: { Tint.Guard }?, b: { Tint.Guard }?) -> boolean,
	surface: (palette: StudioPalette.Colors, ref: ColorRef, property: string) -> Color3,

	-- Paints one property.
	paint: (object: Instance, property: string, value: Color3 | ColorRef) -> (),

	-- What Registry.new returns.
	object: Controller,
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Registry.new calls them.
	return table.clone(ports) :: any
end

return Context
