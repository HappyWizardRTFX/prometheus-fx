--!strict
-- Authoring contracts contain numbers and strings only. Engine objects belong to bindings.
export type Domain = { kind: string, min: number, max: number, unit: string }
export type Interpolation = "Linear" | "Cubic" | "Constant"
export type TangentMode = "Auto" | "User" | "Broken"
export type NewKeyShape = "Broken" | "Smooth"
export type SourceKind = "Constant" | "Curve" | "NativeEnvelope" | "Channels" | "ColorGradient"
export type CompileStatus = "Exact" | "Approximate" | "Rejected" | "Unsupported"

export type ViewPolicy = {
	fixedTime: boolean,
	margin: number,
	normalize: boolean,
	normalizeUnboundedOutside: boolean?,
	initialValueRange: { minimum: number, maximum: number }?,
	boundedFit: boolean?,
}

export type Key = {
	id: string,
	t: number,
	value: number,
	interpolation: Interpolation,
	tangent: TangentMode,
	inSlope: number,
	outSlope: number,
	weighted: boolean?,
	inWeight: number?,
	outWeight: number?,
}

export type ScalarCurve = { id: string, domain: Domain, keys: { Key } }

export type ValueSource = {
	kind: SourceKind,
	channels: { [string]: ScalarCurve },
	constant: number?,
}

export type Approvals = { envelope: boolean, steps: boolean }

export type Document = {
	schema: number,
	id: string,
	property: string,
	source: ValueSource,
	approvals: Approvals?,
	pendingNative: boolean?,
}

export type NativePoint = { t: number, value: number, envelope: number }
export type ColorPoint = { t: number, r: number, g: number, b: number }

-- Opaque canonical native value. Only the binding understands its payload.
export type NativeSnapshot = { backend: string, points: { NativePoint }, colorPoints: { ColorPoint }? }

export type PropertyDefinition = {
	id: string,
	className: string,
	property: string,
	attribute: string,
	valueType: string,
	valueEditor: string,
	unit: string,
	domain: Domain,
	minimum: number?,
	keepInRange: boolean?,
	envelopeHint: string?,
	valueStep: number?,
	wheelStep: number?,
	maximum: number?,
	interpolations: { Interpolation },
	backends: { string },
	errorMetric: string,
	absoluteTolerance: number,
	relativeTolerance: number,
	maxAuthorKeys: number,
	maxDocumentBytes: number,
	view: ViewPolicy?,
}

export type CompiledArtifact = {
	status: CompileStatus,
	backend: string,
	revision: number,
	points: { NativePoint }?,
	colorPoints: { ColorPoint }?,
	brightness: number?,
	displayColors: { ColorPoint }?,
	error: number,
	tolerance: number,
	randomnessChanged: boolean,
	requiresAcceptance: boolean,
	diagnostics: { string },
	work: number,
	stepTransitions: boolean?,
	transitionWidth: number?,
	continuousError: number?,
	provisional: boolean?,
}

-- Future motion preparation is a bounded data contract, not a runtime VM.
export type MotionRequest = {
	version: number,
	domain: Domain,
	space: string, -- Local | World
	positionUnit: string,
	velocityUnit: string,
	maxTracks: number,
	maxKeysPerTrack: number,
}

export type BoundedTracks = {
	version: number,
	domain: Domain,
	space: string,
	unit: string,
	tracks: { ScalarCurve },
}

export type MotionCompileResult = {
	status: "Prepared" | "Rejected" | "Unsupported",
	tracks: BoundedTracks?,
	diagnostics: { string },
	maxActiveTracks: number,
}

export type MotionCompiler = (MotionRequest, ValueSource) -> MotionCompileResult

return {}
