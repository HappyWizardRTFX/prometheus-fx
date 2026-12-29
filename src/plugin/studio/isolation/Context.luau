--!strict
-- Everything the parts of Solo share. Isolation.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.

local Context = {}

-- Solo has nothing to do. The panel shows this as a notice, not as an error.
Context.NO_OTHER_EMITTERS = "No other emitters to mute"

export type Transactions = {
	begin: (string, string) -> string?,
	finish: (string, Enum.FinishRecordingOperation) -> (),
}

export type Mask = { [ParticleEmitter]: boolean }

export type Saved = {
	enabled: boolean,
	name: string,
	expectedEnabled: boolean,
	expectedName: string,
	foreignName: boolean?,
}

export type PendingRelease = { saved: Saved, marker: any, legacy: any }

export type State = {
	global: Mask?,
	groups: { [Instance]: Mask },
	saved: { [ParticleEmitter]: Saved },
	excluded: Mask,
	explorerNames: boolean,
}

export type Insertion = { name: string, display: string?, token: string? }

export type Replay = { before: State, after: State, released: ParticleEmitter? }

export type Written = { enabled: boolean, name: string, marker: any, legacyMarker: any, preview: any }

-- What Isolation.new received.
export type Ports = {
	root: Instance,
	changed: ((boolean) -> ())?,
	transactions: Transactions?,
	options: { owner: number?, recoveryRoot: Instance?, explorerNames: boolean? }?,
}

export type Context = Ports & {
	-- What is muted now, and what the emitters looked like before.
	owner: any,
	recoveryRoot: Instance,
	transaction: Transactions,
	state: State,
	records: { [string]: Replay },
	recordOrder: { Replay },
	keepRecord: (record: Replay) -> (),
	connections: { RBXScriptConnection },
	watchers: { [ParticleEmitter]: { RBXScriptConnection } },
	issues: { ParticleEmitter },
	earlier: boolean,
	journal: { [ParticleEmitter]: Written }?,
	pending: { token: string, operation: Enum.FinishRecordingOperation }?,
	closed: boolean,
	queued: boolean,
	mutating: boolean,
	additions: Mask,
	additionRecordings: { [ParticleEmitter]: string? },
	currentRecording: string?,
	insertion: Insertion?,
	message: string,
	notice: string,
	recoveryIssue: string,
	summaryDirty: boolean,
	cachedSummary: string,
	statusQueued: boolean,
	cachedCount: number,
	cachedNames: string,
	pendingReleases: { [ParticleEmitter]: PendingRelease },
	pendingMarkers: { [ParticleEmitter]: () -> () },
	releaseQueued: boolean,
	queueReleases: () -> (),

	-- Tells the panel that something changed.
	endMutation: () -> (),
	releaseCurrent: (emitter: ParticleEmitter, release: PendingRelease) -> boolean,
	notify: () -> (),
	active: () -> boolean,
	statusChanged: () -> (),

	-- Notices when somebody else changes a muted emitter.
	watchState: () -> (),

	-- Mutes and unmutes emitters.
	write: (
		emitter: ParticleEmitter,
		enabled: boolean,
		name: string,
		marker: string?,
		release: PendingRelease?
	) -> (),

	-- Turns eyes and Solo on and off.
	selected: (objects: { Instance }) -> Mask,
	desired: (emitter: ParticleEmitter) -> boolean?,
	isSoloed: (emitter: ParticleEmitter) -> boolean,
	toggle: (objects: { Instance }, localOnly: boolean, skipEmpty: boolean?) -> (boolean, string),
	soloOne: (emitter: Instance) -> (boolean, string),
	soloAll: (emitters: { Instance }, on: boolean) -> (boolean, string),

	-- Gives an emitter back when nothing mutes it any more.
	forgetReleased: (chosen: Mask) -> (),
	finishPending: () -> boolean,

	-- Makes every emitter match the chosen eyes.
	nativeEnabled: (emitter: ParticleEmitter, baseline: boolean, visible: boolean) -> boolean,
	expectedNative: (emitter: ParticleEmitter, saved: Saved) -> boolean,
	captureExternal: () -> (),
	applyEmitter: (emitter: ParticleEmitter) -> (),
	synchronize: () -> (),

	-- Makes one Undo step of a change.
	transact: (label: string, change: () -> (), appendTo: Insertion?) -> (boolean, string),

	-- Restores emitters after Studio closed while some were muted.
	collectRecovery: () -> (),
	restore: () -> (boolean, string),
	recoverAdded: (appendTo: Insertion?) -> (boolean, string),
	recoverStartup: () -> (),

	-- Mutes emitters that appear while Solo is on.
	enroll: (emitter: ParticleEmitter, recordingName: string, show: boolean?) -> () -> (),
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Isolation.new calls them.
	return table.clone(ports) :: any
end

return Context
