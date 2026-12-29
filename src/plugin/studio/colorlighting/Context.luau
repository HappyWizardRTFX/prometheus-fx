--!strict
-- Everything the parts of the color and light of one emitter share. Lighting.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.
local Batch = require(script.Parent.Parent.BatchEdit)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Storage = require(script.Parent.Parent.BrightnessStorage)
local Types = require(script.Parent.Parent.Parent.Shared.Types)

local Context = {}

export type Exposure = Session.Exposure

export type Change = { field: string, value: any }

export type EmissionGesture = { move: (number) -> boolean, finish: (boolean) -> () }

export type ColorPoint = Types.ColorPoint

export type Decoded = {
	packed: boolean,
	curveWire: string?,
	gradientWire: string?,
	curve: Types.Document?,
	gradient: Types.Document?,
	original: Types.NativeSnapshot?,
	state: Storage.Projection?,
}

-- What Lighting.new received.
export type Ports = {
	emitter: ParticleEmitter,
}

export type Context = Ports & {
	-- Reads the saved and the native color.
	dataOf: (saved: Exposure) -> Decoded?,
	nativeSnapshot: (color: ColorSequence) -> Types.NativeSnapshot,
	gradient: (exposure: Exposure) -> Types.Document,
	nativeBrightness: (value: number) -> Types.NativeSnapshot,

	-- Turns saved values into curves.
	rejectedPreview: Exposure?,
	scalarReplaced: (exposure: Exposure, data: Decoded?) -> boolean,
	authorCurve: (definition: Types.PropertyDefinition, exposure: Exposure) -> Types.Document,
	capture: () -> (Exposure, boolean),

	-- Changes the emitter and restores it.
	write: { [string]: (value: any) -> () },
	field: (state: Exposure, key: string) -> any,
	fields: { string },
	emissionOwner: Exposure?,
	samePair: (left: Exposure, right: Exposure) -> boolean,
	restore: (before: Exposure, owned: Exposure, restoreFields: { string }) -> (),
	apply: (before: Exposure, changes: { Change }) -> Exposure,
	appendPacked: (changes: { Change }, before: Exposure, record: Storage.Record) -> (),
	gradientWire: (start: Exposure, data: Decoded) -> string,
	nativeProjection: (exposure: Exposure) -> Storage.Projection,

	-- Takes over a Brightness that somebody else changed.
	adoptNativeBrightness: (appendTo: string?) -> boolean,
	nativeBrightnessChanged: () -> (),
	compoundMetadata: (
		scalar: boolean,
		encoded: string,
		start: Exposure,
		before: Exposure,
		artifact: Types.CompiledArtifact?,
		pending: boolean
	) -> { Change },
	needsBrightnessReconciliation: () -> boolean,

	-- What the curve editor reads and writes.
	bind: (definition: Types.PropertyDefinition) -> Session.PropertyBinding,

	-- Changes the color of several emitters.
	groupDocument: (definition: Types.PropertyDefinition) -> (Types.Document?, Exposure?, string?),
	groupArtifact: (
		definition: Types.PropertyDefinition,
		before: Exposure,
		document: Types.Document,
		revision: number
	) -> Types.CompiledArtifact,
	batchPlan: (before: Exposure, changes: { Change }) -> Batch.Plan,
	groupPlan: (
		definition: Types.PropertyDefinition,
		before: Exposure,
		document: Types.Document,
		artifact: Types.CompiledArtifact
	) -> Batch.Plan,

	-- Drags the light values.
	beginEmission: () -> EmissionGesture?,

	-- Changes one light value.
	lighting: (name: string, value: number) -> (boolean, string?),
	groupLighting: (before: Exposure, name: string, value: number) -> Batch.Plan,
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Lighting.new calls them.
	return table.clone(ports) :: any
end

return Context
