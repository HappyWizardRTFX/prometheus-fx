--!strict
-- What one curve that is being edited holds and can do.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Compiler = require(script.Parent.Parent.Parent.Shared.compile.BackendCompiler)
local Commands = require(script.Parent.Parent.Commands)
local EnvelopeConstraint = require(script.Parent.Parent.EnvelopeConstraint)

export type Exposure = {
	color: ColorSequence,
	brightness: number,
	influence: number,
	emission: number,
	gradient: string?,
	curve: string?,
	brightnessPayload: string?,
	projection: string?,
	colorMode: string?,
}

export type Snapshot = {
	native: Types.NativeSnapshot,
	metadata: string?,
	invalidMetadata: boolean?,
	exposure: Exposure?,
}

export type PropertyBinding = {
	read: () -> Snapshot,
	alive: () -> boolean,
	importNative: (Types.NativeSnapshot) -> Types.Document,
	writeArtifact: (Types.CompiledArtifact, Types.Document?) -> (),
	writeSnapshot: (Types.NativeSnapshot) -> (),
	writeMetadata: (string?) -> (),
	observe: (() -> ()) -> () -> (),
	compileDocument: ((Types.Document, number, Snapshot, (() -> ())?) -> Types.CompiledArtifact)?,
	validateEdit: ((Types.Document) -> string?)?,
	-- A projection or fit-quality change never writes these targets; only edits do.
	preferenceOnly: boolean?,
	keepAuthored: ((Snapshot) -> boolean?)?,
	writable: (() -> boolean)?,
	repeatEdit: (() -> boolean)?,
	afterHistory: (() -> (boolean, string?))?,
	writeCompoundMetadata: ((string, Snapshot, Snapshot, Types.CompiledArtifact?, boolean) -> ())?,
	rollback: ((Snapshot, Snapshot) -> ())?,
}

export type History = { begin: (string?, boolean?) -> string?, finish: (string, boolean?) -> () }

export type Phase = "Ready" | "Editing" | "Finishing" | "ReadOnly" | "Unavailable" | "Closed"

export type Operation = {
	doc: Types.Document,
	gestureBase: Types.Document?,
	snapshot: Snapshot,
	token: string,
	changed: boolean,
	wasDirty: boolean,
	editError: string?,
	envelopeBaseline: EnvelopeConstraint.Certificate?,
}

export type ConstraintWork = {
	operation: Operation,
	base: Types.Document,
	requested: Types.Document,
	serial: number,
	precision: number,
	epoch: number,
	revision: number,
	requestedAt: number,
	baseline: EnvelopeConstraint.Certificate?,
	worker: thread?,
}

export type Session = {
	definition: Types.PropertyDefinition,
	binding: PropertyBinding,
	history: History,
	document: Types.Document,
	expected: Snapshot,
	initial: { snapshot: Snapshot, doc: Types.Document }?,
	revision: number,
	epoch: number,
	selection: { [string]: boolean },
	activeId: string?,
	compiled: Types.CompiledArtifact?,
	compileThread: thread?,
	finishThread: thread?,
	compileRevision: number,
	compileEpoch: number,
	constraintWork: ConstraintWork?,
	constraintError: string?,
	constraintResult: EnvelopeConstraint.Result?,
	presetChain: { source: Types.ValueSource, revision: number, epoch: number }?,
	constraintMetrics: {
		requests: number,
		applied: number,
		slices: number,
		maxSliceMs: number,
		lastLatencyMs: number,
	},
	lastResult: { token: string, status: string, authorApplied: boolean }?,
	historyError: string?,
	appliedArtifact: Types.CompiledArtifact?,
	previewWorkspace: Compiler.PreviewWorkspace?,
	operation: Operation?,
	ending: boolean,
	readonly: boolean,
	closed: boolean,
	deleted: boolean,
	message: string,
	dirty: boolean,
	onChanged: (() -> ())?,
	disconnect: (() -> ())?,

	-- What it can do.
	emit: (self: Session) -> (),
	phase: (self: Session) -> Phase,
	isEditable: (self: Session) -> boolean,
	setTolerance: (self: Session, value: number, relativeTolerance: number?) -> boolean,
	projectKeepInRange: (self: Session, enabled: boolean?) -> (),
	setKeepInRange: (self: Session, enabled: boolean, moved: Types.Document?) -> boolean,
	reload: (self: Session) -> (),
	observe: (self: Session) -> (),
	select: (self: Session, ids: { [string]: boolean }, active: string?) -> (),
	view: (self: Session) -> Types.Document,
	presetSource: (self: Session, preserve: boolean?) -> Types.ValueSource,
	rememberPreset: (self: Session, source: Types.ValueSource, preserve: boolean?) -> (),
	begin: (self: Session, label: string?, distinguishEmpty: boolean?) -> boolean,
	command: (self: Session, command: Commands.Command, fromGestureStart: boolean?) -> boolean,
	submitEnvelope: (
		self: Session,
		requested: Types.Document,
		base: Types.Document,
		precision: number?
	) -> (),
	advanceEnvelope: (self: Session) -> boolean,
	anchorGesture: (self: Session) -> (),
	queueGesture: (self: Session, command: Commands.Command) -> boolean,
	compileDraft: (self: Session, doc: Types.Document) -> Types.CompiledArtifact,
	compile: (self: Session) -> Types.CompiledArtifact,
	prepare: (self: Session) -> Types.CompiledArtifact?,
	receive: (self: Session, artifact: Types.CompiledArtifact, epoch: number) -> boolean,
	stopFinish: (self: Session) -> (),
	scheduleFinish: (self: Session) -> (),
	commit: (self: Session) -> (),
	finishRecording: (self: Session, status: string?, authorApplied: boolean?) -> (),
	preview: (self: Session) -> (),
	flush: (self: Session) -> (),
	cancel: (self: Session) -> (),
	historyChanged: (self: Session) -> boolean,
	settle: (self: Session) -> (),
	close: (self: Session) -> (),
}

return nil
