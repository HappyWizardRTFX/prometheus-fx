--!strict
-- What one preview of an effect holds and can do.
local Player = require(script.Parent.Parent.Parent.Runtime.Player)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Signal = require(script.Parent.Parent.Parent.Runtime.Signal)
local Config = require(script.Parent.Parent.PreviewConfig)

export type Scope = {
	id: string | number,
	kind: string,
	owner: string,
	members: { ParticleEmitter },
	continuing: { [ParticleEmitter]: boolean }?,
	native: ((ParticleEmitter) -> boolean)?,
	valid: (ParticleEmitter) -> boolean,
	current: (() -> boolean)?,
}

export type Target = {
	emitter: ParticleEmitter,
	release: (() -> ())?,
	reuse: ((Schema.PlaybackConfig) -> boolean)?,
}

export type Ports = {
	reader: Config.Reader?,
	features: Config.Features?,
	allowed: ((ParticleEmitter) -> boolean)?,
	player: Player.Options?,
	now: (() -> number)?,
	prepare: ((ParticleEmitter, Schema.PlaybackConfig) -> Target)?,
	preflight: (({ ParticleEmitter }) -> (boolean, string?))?,
	guard: ((ParticleEmitter, Schema.PlaybackConfig) -> (boolean, string?))?,
	changed: (() -> ())?,
	activated: ((Player.Player, { ParticleEmitter }, Player.Handle, Scope) -> ())?,
	chunk: number?,
}

export type Skipped = { name: string, reason: string }

export type Member = {
	source: ParticleEmitter,
	playback: ParticleEmitter,
	handle: Player.Handle,
	config: Schema.PlaybackConfig,
	release: (() -> ())?,
	reuse: ((Schema.PlaybackConfig) -> boolean)?,
	links: { RBXScriptConnection },
	finished: Signal.Connection?,
	retired: boolean,
	forever: boolean,
	native: boolean,
}

export type Preparation = { scope: Scope, members: { ParticleEmitter }, cursor: number, first: boolean }

export type Session = {
	ports: Ports,
	closed: boolean,
	generation: number,
	state: string,
	message: string,
	replay: boolean,
	player: Player.Player?,
	handle: Player.Handle?,
	request: Scope?,
	preparation: Preparation?,
	members: { Member },
	retained: { [ParticleEmitter]: Target },
	remaining: { [ParticleEmitter]: boolean },
	skipped: { Skipped },
	started: boolean,
	elapsed: number,
	t0: number?,
	gapAt: number?,
	forever: boolean,
	cycle: number,
	identity: string | number?,
	kind: string,
	owner: string,
	found: number,
	accepted: number,
	cleanupFailures: number,
	notifyFailures: number,
	lastNotice: number,
	updating: boolean,
	emissionFailure: string?,

	-- What it can do.
	_release: (self: Session, continuing: boolean?) -> number,
	stop: (self: Session) -> (),
	_fail: (self: Session, message: string) -> (),
	_begin: (self: Session, scope: Scope, members: { ParticleEmitter }, first: boolean) -> boolean,
	emit: (self: Session, scope: Scope) -> boolean,
	setReplay: (self: Session, value: boolean, scope: Scope?) -> boolean,
	_drop: (self: Session, member: Member, generation: number) -> (),
	releaseSources: (self: Session, removed: { [ParticleEmitter]: boolean }) -> (),
	suspend: (self: Session, muted: { [ParticleEmitter]: boolean }) -> (),
	_prepare: (self: Session) -> (),
	_completed: (self: Session) -> (),
	_advance: (self: Session, dt: number) -> (),
	update: (self: Session, dt: number) -> (),
	stats: (
		self: Session
	) -> {
		active: number,
		connections: number,
		nativeConnections: number,
		signalSubscriptions: number,
		handles: number,
		preparing: boolean,
		cleanupFailures: number,
		notifyFailures: number,
	},
	close: (self: Session) -> (),
}

return nil
