--!strict
-- What the link between the Emitter page and one emitter holds and can do.
local BatchEdit = require(script.Parent.Parent.BatchEdit)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Model = require(script.Parent.Parent.SpawnModel)
local TrackIds = require(script.Parent.Parent.SpawnTrackIds)
local SpawnMute = require(script.Parent.Parent.SpawnMute)
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local Recovery = require(script.Parent.Parent.SpawnRecovery)
local Timings = require(script.Parent.Parent.SpawnModeTimings)
local GroupEmitterEdit = require(script.Parent.Parent.GroupEmitterEdit)

export type Ids = TrackIds.Ids

export type Values = { [string]: any }

export type Entry = { key: string, before: any, last: any, attempted: any, attempting: boolean }

export type GroupScope = {
	members: { ParticleEmitter },
	current: () -> boolean,
	eligible: (ParticleEmitter) -> boolean,
	started: () -> (),
	released: () -> (),
	preview: {
		draw: ((ParticleEmitter, ParticleEmitter) -> ()) -> (),
		close: () -> (),
	}?,
}

export type GroupChange = {
	label: string,
	intent: GroupEmitterEdit.Intent,
	config: Schema.ConfigV2,
	extra: Values?,
}

export type GroupOperation = {
	scope: GroupScope,
	change: GroupChange?,
	frame: RBXScriptConnection?,
	tick: thread?,
	lastBurst: number?,
	initial: { [ParticleEmitter]: Schema.ConfigV2 },
}

export type Operation = {
	token: string,
	name: string,
	card: Model.Card?,
	journal: { Entry },
	entries: { [string]: Entry },
	closing: boolean,
	cancelled: boolean,
	group: GroupOperation?,
}

export type Options = {
	before: (() -> boolean)?,
	changed: (() -> ())?,
	committed: ((boolean) -> ())?,
	owner: number?,
	begin: ((string) -> string?)?,
	finish: ((string) -> ())?,
	write: ((ParticleEmitter, string, any) -> ())?,
	previewWritable: ((boolean?) -> (boolean, string?))?,
	group: (() -> GroupScope?)?,
	groupActive: (() -> boolean)?,
}

export type Binding = {
	target: ParticleEmitter?,
	config: Schema.ConfigV2?,
	legacy: Schema.Config?,
	issues: { Schema.Issue },
	controlled: boolean,
	readOnly: boolean,
	recovery: Recovery.Proposal?,
	lastValidSpawn: { [ParticleEmitter]: Schema.ConfigV2 },
	modeTimings: Timings.Cache,
	lifetime: Schema.Range,
	nativeRate: number,
	ids: Ids,
	pendingIds: Ids?,
	identity: typeof(TrackIds.new()),
	mute: typeof(SpawnMute.new()),
	nativeMute: { lease: SourceEnabled.Lease, id: string }?,
	batchNativeMutes: { [ParticleEmitter]: { lease: SourceEnabled.Lease, id: string } },
	memory: typeof(Model.memory()),
	rememberedIds: { [ParticleEmitter]: Ids },
	nativeStreams: { [ParticleEmitter]: Schema.Stream },
	idleEnabled: { [ParticleEmitter]: boolean },
	pendingNative: Schema.Stream?,
	selectedId: string?,
	expandedId: string?,
	-- Track cards are open unless collapsed; each card toggles on its own (E1).
	collapsed: { [string]: boolean },
	features: { lifeEitherBurst: boolean, lifeEitherStream: boolean },
	autoPlay: boolean,
	revision: number,
	commitRevision: number,
	epoch: number,
	closed: boolean,
	message: string,
	snapshot: Values,
	operation: Operation?,
	connections: { RBXScriptConnection },
	options: Options,
	applying: boolean,
	importDraft: {
		target: ParticleEmitter,
		revision: number,
		config: Schema.Config,
		warnings: string,
		count: any,
		delay: any,
		duration: any,
	}?,

	-- What it can do.
	new: (options: Options?, cacheOwner: Binding?) -> Binding,
	emit: (self: Binding) -> (),
	groupLabel: (self: Binding) -> string,
	clearNativeMute: (self: Binding) -> (),
	releaseBatchNativeMute: (self: Binding, emitter: ParticleEmitter) -> boolean,
	_read: (self: Binding) -> (),
	refresh: (self: Binding) -> (),
	bind: (self: Binding, target: Instance?) -> boolean,
	begin: (self: Binding, label: string) -> boolean,
	finish: (self: Binding, cancel: boolean?) -> boolean,
	_apply: (self: Binding, desired: Values, label: string) -> boolean,
	_configure: (
		self: Binding,
		requested: Schema.ConfigV2,
		label: string,
		extra: Values?,
		wanted: Ids?,
		force: boolean?,
		intent: GroupEmitterEdit.Intent?
	) -> boolean,
	trackId: (self: Binding, track: string | number) -> string?,
	selectTrack: (self: Binding, track: string | number, expand: boolean?) -> (),
	isMuted: (self: Binding, track: string | number) -> boolean,
	canMuteNative: (self: Binding) -> boolean,
	muteTrack: (self: Binding, track: string | number) -> boolean,
	mutedCount: (self: Binding) -> number,
	previewConfig: (self: Binding, emitter: ParticleEmitter?) -> Schema.PlaybackConfig?,
	setValue: (self: Binding, track: string | number, field: string, value: Schema.Value) -> boolean,
	setTiming: (self: Binding, track: string | number, field: string, value: number) -> boolean,
	setStreamEndless: (self: Binding, on: boolean, track: string?) -> boolean,
	setMode: (self: Binding, track: string | number, mode: string) -> boolean,
	addStream: (self: Binding) -> boolean,
	deleteStream: (self: Binding, track: string?) -> boolean,
	addBurst: (self: Binding) -> boolean,
	deleteBurst: (self: Binding, index: number) -> boolean,
	chooseCard: (self: Binding, card: Model.Card) -> boolean,
	setWhenDone: (self: Binding, mode: string) -> boolean,
	muteAllInPreview: (
		self: Binding,
		targets: { ParticleEmitter },
		current: () -> boolean
	) -> (boolean, string?),
	groupInfo: (
		self: Binding,
		emitter: ParticleEmitter
	) -> (Schema.ConfigV2?, string?, string?, { [string]: string }?, boolean?),
	_queueGroupPreview: (self: Binding, group: GroupOperation) -> (),
	_finishGroup: (self: Binding, group: GroupOperation, cancel: boolean) -> boolean,
	groupEditing: (self: Binding) -> boolean,
	runGroupFavorite: (self: Binding, id: string, value: string?) -> boolean,
	favoriteCurrent: (self: Binding, emitter: ParticleEmitter, id: string) -> (any, string?),
	prepareFavorite: (
		self: Binding,
		emitter: ParticleEmitter,
		id: string,
		value: string?
	) -> (BatchEdit.Plan?, string?),
	setVanishAt: (self: Binding, value: number) -> boolean,
	lifeValue: (self: Binding) -> Schema.Value,
	setLife: (self: Binding, value: Schema.Value) -> boolean,
	matchStarred: (self: Binding, kind: string, field: string?, index: number?, label: string) -> boolean,
	setAutoPlay: (self: Binding, value: boolean) -> boolean,
	backToPlain: (self: Binding) -> boolean,
	repair: (self: Binding) -> boolean,
	startOver: (self: Binding) -> boolean,
	adoptNativeRate: (self: Binding) -> boolean,
	importHint: (self: Binding) -> string?,
	importLegacy: (self: Binding, confirm: boolean?) -> boolean,
	close: (self: Binding, unloading: boolean?) -> boolean,
}

export type PreparedConfiguration = {
	config: Schema.ConfigV2,
	desired: Values,
	warnings: string,
	converted: boolean,
	issues: { Schema.Issue },
}

return nil
