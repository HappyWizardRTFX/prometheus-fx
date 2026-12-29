--!strict
-- What the preview of streams and bursts in Studio holds and can do.
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Player = require(script.Parent.Parent.Parent.Runtime.Player)
local Snapshot = require(script.Parent.Parent.PreviewSnapshot)
local Controller = require(script.Parent.Parent.PreviewController)
local Session = require(script.Parent.Parent.PreviewSession)
local Config = require(script.Parent.Parent.PreviewConfig)
local Resolver = require(script.Parent.Parent.SelectionEmitters)
local TemporaryEmitter = require(script.Parent.Parent.TemporaryEmitter)

export type ConfigReader = Config.Reader

export type Ports = {
	features: Config.Features?,
	isolated: (() -> (boolean, string?))?,
	changed: ((string) -> ())?,
	muted: ((ParticleEmitter) -> boolean)?,
	selection: (() -> { Instance })?,
	previewWritable: ((boolean?) -> (boolean, string?))?,
	now: (() -> number)?,
	limitEditHitches: boolean?,
	resolver: Resolver.Ports?,
}

export type Explicit = {
	roots: { Instance },
	owner: string,
	kind: string,
	replay: boolean,
	excluded: { [ParticleEmitter]: boolean }?,
}

export type Paused = {
	result: Resolver.Result,
	owner: string,
	kind: string,
	continuing: { [ParticleEmitter]: boolean }?,
}

export type Preview = {
	options: Player.Options,
	readConfig: ConfigReader,
	ports: Ports,
	features: Config.Features,
	controller: Controller.Controller,
	companions: { Controller.Controller },
	requests: { Explicit },
	request: Explicit?,
	resolveExplicit: Resolver.Resolver,
	explicitMessage: string,
	pendingReplay: boolean,
	pausedScope: Paused?,
	copyOwners: { [ParticleEmitter]: Controller.Controller },
	copies: { [ParticleEmitter]: TemporaryEmitter.Copy },
	copySources: { [ParticleEmitter]: ParticleEmitter },
	suspendedBySolo: { [Controller.Controller]: { [ParticleEmitter]: boolean } },
	pendingCleanup: { [TemporaryEmitter.Copy]: boolean },
	labelVisible: boolean,
	message: string,
	player: Player.Player?,
	handle: Player.Handle?,
	targets: { ParticleEmitter },
	resolved: Resolver.Result?,
	target: ParticleEmitter?,
	visible: boolean,
	live: boolean,
	running: boolean,
	suspended: boolean,
	editFocused: boolean,
	focusReceived: boolean,
	blurReceived: boolean,
	resumeFrame: boolean,
	pausedReplay: boolean?,
	group: boolean,
	controlled: boolean,
	playableStream: boolean,
	closed: boolean,
	clock: number,
	repeatAt: number?,
	revision: number,
	observation: Snapshot.Snapshot,

	-- What it can do.
	_sync: (self: Preview, force: boolean?) -> (),
	_newController: (self: Preview) -> Controller.Controller,
	copyFor: (self: Preview, source: ParticleEmitter) -> ParticleEmitter?,
	setLabelVisible: (self: Preview, visible: boolean) -> (),
	_isolated: (self: Preview) -> (boolean, string?),
	_preflight: (self: Preview, sources: { ParticleEmitter }) -> (boolean, string?),
	_prepare: (
		self: Preview,
		owner: Controller.Controller,
		source: ParticleEmitter,
		config: Schema.PlaybackConfig
	) -> Session.Target,
	_observe: (self: Preview, player: Player.Player, session: Session.Session) -> (),
	_roots: (self: Preview, group: boolean) -> { Instance },
	_owner: (self: Preview, source: ParticleEmitter) -> Controller.Controller?,
	groupController: (self: Preview, members: { ParticleEmitter }?) -> Controller.Controller,
	ownsExplicit: (self: Preview, source: ParticleEmitter?) -> boolean,
	inspect: (self: Preview, source: ParticleEmitter) -> Config.Info,
	handleFor: (self: Preview, source: ParticleEmitter?, whole: boolean?) -> Player.Handle?,
	_dropIdleCompanions: (self: Preview) -> (),
	_releaseMembers: (self: Preview, members: { ParticleEmitter }) -> (),
	_split: (
		self: Preview,
		owner: Controller.Controller,
		sources: { [ParticleEmitter]: boolean },
		kind: string,
		replay: boolean
	) -> (),
	_restartLoop: (
		self: Preview,
		owner: Controller.Controller,
		sources: { [ParticleEmitter]: boolean },
		kind: string
	) -> (),
	_hotSwap: (
		self: Preview,
		owner: Controller.Controller,
		edited: { [ParticleEmitter]: boolean }
	) -> { [ParticleEmitter]: boolean },
	liveEdit: (self: Preview, source: ParticleEmitter?) -> (),
	_followEndless: (
		self: Preview,
		owner: Controller.Controller,
		edited: { [ParticleEmitter]: boolean }
	) -> (),
	_admit: (self: Preview, command: Explicit, result: Resolver.Result) -> (),
	_resolveNext: (self: Preview) -> (),
	emitExplicit: (
		self: Preview,
		roots: { Instance },
		owner: string,
		kind: string,
		replay: boolean?
	) -> boolean,
	playExplicit: (self: Preview, group: boolean?) -> boolean,
	replayingFor: (self: Preview, source: ParticleEmitter?) -> boolean,
	_muted: (self: Preview, source: ParticleEmitter) -> boolean,
	_suspend: (self: Preview, owner: Controller.Controller, source: ParticleEmitter) -> (),
	_returnsBeside: (self: Preview, owner: Controller.Controller, source: ParticleEmitter) -> boolean,
	_settleSuspended: (self: Preview) -> (),
	loopingMember: (self: Preview, source: ParticleEmitter) -> boolean,
	_joinsNextCycle: (self: Preview, owner: Controller.Controller, source: ParticleEmitter) -> boolean,
	_needsRestart: (self: Preview, owner: Controller.Controller, source: ParticleEmitter) -> boolean,
	refreshGroup: (self: Preview, changedRows: { [ParticleEmitter]: boolean }) -> (),
	setLayerReplay: (self: Preview, source: ParticleEmitter, value: boolean) -> boolean,
	replayExplicit: (self: Preview, value: boolean, roots: { Instance }?, kind: string?) -> boolean,
	emitRoots: (self: Preview, roots: { Instance }, owner: string?, kind: string?) -> boolean,
	play: (self: Preview, group: boolean?) -> boolean,
	setReplay: (self: Preview, value: boolean, roots: { Instance }?, kind: string?) -> boolean,
	canStop: (self: Preview) -> boolean,
	_retryCleanup: (self: Preview) -> (),
	stop: (self: Preview, _clear: boolean?) -> (),
	releaseSources: (self: Preview, removed: { [ParticleEmitter]: boolean }) -> (),
	releaseForApply: (self: Preview, target: ParticleEmitter) -> (boolean, string?),
	selectionChanged: (self: Preview) -> (),
	setEditFocused: (self: Preview, focused: boolean) -> (),
	update: (
		self: Preview,
		target: ParticleEmitter?,
		visible: boolean,
		_live: boolean,
		revision: number,
		running: boolean,
		dt: number,
		advance: boolean?
	) -> (),
	stats: (self: Preview) -> { active: number, connections: number, transitions: number },
	snapshot: (self: Preview) -> Snapshot.Info,
	authoredProperty: (self: Preview, emitter: ParticleEmitter, property: string) -> (any, string?),
	timer: (self: Preview, target: ParticleEmitter?) -> string,
	close: (self: Preview) -> (),
}

return nil
