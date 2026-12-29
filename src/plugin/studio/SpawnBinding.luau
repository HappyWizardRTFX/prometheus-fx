--!strict
-- The link between the Emitter page and one emitter. Its parts are in the folder spawnbinding.
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Model = require(script.Parent.SpawnModel)
local TrackIds = require(script.Parent.SpawnTrackIds)
local SpawnMute = require(script.Parent.SpawnMute)
local Contract = require(script.Parent.spawnbinding.Contract)
local Fields = require(script.Parent.spawnbinding.Fields)
local Reading = require(script.Parent.spawnbinding.Reading)
local Changing = require(script.Parent.spawnbinding.Changing)
local Configuring = require(script.Parent.spawnbinding.Configuring)
local Tracks = require(script.Parent.spawnbinding.Tracks)
local Settings = require(script.Parent.spawnbinding.Settings)
local Cards = require(script.Parent.spawnbinding.Cards)
local Grouping = require(script.Parent.spawnbinding.Grouping)
local Favorites = require(script.Parent.spawnbinding.Favorites)
local Restoring = require(script.Parent.spawnbinding.Restoring)

local Binding = {}

Binding.__index = Binding

export type GroupScope = Contract.GroupScope
export type Options = Contract.Options
export type Binding = Contract.Binding

function Binding.new(options: Contract.Options?, cacheOwner: Contract.Binding?): Contract.Binding
	-- Weak-table metadata is erased at this dictionary boundary, as in RateLease.
	local rememberedIds: { [ParticleEmitter]: Contract.Ids } = setmetatable({}, { __mode = "k" }) :: any
	local nativeStreams: { [ParticleEmitter]: Schema.Stream } = setmetatable({}, { __mode = "k" }) :: any
	local idleEnabled: { [ParticleEmitter]: boolean } = setmetatable({}, { __mode = "k" }) :: any

	return setmetatable({
		target = nil,
		config = nil,
		legacy = nil,
		issues = {},
		controlled = false,
		readOnly = false,
		recovery = nil,
		lastValidSpawn = setmetatable({}, { __mode = "k" }) :: any,
		modeTimings = setmetatable({}, { __mode = "k" }) :: any,
		lifetime = { min = 0, max = 0 },
		nativeRate = 0,
		ids = { bursts = {} },
		identity = if cacheOwner then cacheOwner.identity else TrackIds.new(),
		mute = SpawnMute.new(),
		nativeMute = nil,
		batchNativeMutes = {},
		memory = Model.memory(),
		rememberedIds = rememberedIds,
		nativeStreams = nativeStreams,
		idleEnabled = idleEnabled,
		features = Schema.features,
		autoPlay = false,
		revision = 0,
		commitRevision = 0,
		epoch = 0,
		closed = false,
		message = "",
		snapshot = {},
		operation = nil,
		connections = {},
		options = options or {},
		applying = false,
		collapsed = {},
		importDraft = nil,
	}, Binding) :: any
end

function Binding.emit(self: Contract.Binding)
	if not self.closed and self.options.changed then
		self.options.changed()
	end
end

function Binding.close(self: Contract.Binding, unloading: boolean?): boolean
	if self.closed then
		return true
	end

	local ok, finished = pcall(self.finish, self, true)
	if not ok then
		self.message = "Finishing spawn history: " .. ErrorText.clean(finished)
	end

	if not (ok and finished) and not unloading then
		return false
	end

	self.closed = true
	self:clearNativeMute()

	for emitter in self.batchNativeMutes do
		self:releaseBatchNativeMute(emitter)
	end

	for _, connection in self.connections do
		connection:Disconnect()
	end

	table.clear(self.connections)
	self.identity.clear()
	self.mute.clear()
	self.memory.clear()
	table.clear(self.lastValidSpawn)
	table.clear(self.modeTimings)
	table.clear(self.rememberedIds)
	table.clear(self.nativeStreams)
	table.clear(self.idleEnabled)

	self.pendingIds, self.pendingNative = nil, nil
	if self.operation and self.operation.group then
		local group = self.operation.group
		if group.frame then
			group.frame:Disconnect()
			group.frame = nil
		end

		if group.tick then
			pcall(task.cancel, group.tick)
			group.tick = nil
		end
	end

	self.operation = nil
	return ok and finished == true
end

-- Writes one value of an emitter.
Binding.writeField = Fields.writeField

-- Begins, applies and ends one change.
Binding.groupLabel = Changing.groupLabel
Binding.begin = Changing.begin
Binding.finish = Changing.finish
Binding._apply = Changing._apply
Binding.groupEditing = Changing.groupEditing

-- Chooses and mutes streams and bursts.
Binding.clearNativeMute = Tracks.clearNativeMute
Binding.releaseBatchNativeMute = Tracks.releaseBatchNativeMute
Binding.trackId = Tracks.trackId
Binding.selectTrack = Tracks.selectTrack
Binding.isMuted = Tracks.isMuted
Binding.canMuteNative = Tracks.canMuteNative
Binding.muteTrack = Tracks.muteTrack
Binding.mutedCount = Tracks.mutedCount
Binding.previewConfig = Tracks.previewConfig

-- Reads the emitter and follows its changes.
Binding._read = Reading._read
Binding.refresh = Reading.refresh
Binding.bind = Reading.bind

-- Saves the streams and bursts of an emitter.
Binding._configure = Configuring._configure

-- Changes the values of a stream or a burst.
Binding.setValue = Settings.setValue
Binding.setTiming = Settings.setTiming
Binding.setStreamEndless = Settings.setStreamEndless
Binding.setMode = Settings.setMode
Binding.setWhenDone = Settings.setWhenDone
Binding.setVanishAt = Settings.setVanishAt
Binding.lifeValue = Settings.lifeValue
Binding.setLife = Settings.setLife
Binding.setAutoPlay = Settings.setAutoPlay

-- Adds and deletes streams and bursts.
Binding.addStream = Cards.addStream
Binding.deleteStream = Cards.deleteStream
Binding.addBurst = Cards.addBurst
Binding.deleteBurst = Cards.deleteBurst
Binding.chooseCard = Cards.chooseCard

-- Changes several emitters at once.
Binding.muteAllInPreview = Grouping.muteAllInPreview
Binding.groupInfo = Grouping.groupInfo
Binding._queueGroupPreview = Grouping._queueGroupPreview
Binding._finishGroup = Grouping._finishGroup

-- Runs the actions of Quick Favorites.
Binding.runGroupFavorite = Favorites.runGroupFavorite
Binding.favoriteCurrent = Favorites.favoriteCurrent
Binding.prepareFavorite = Favorites.prepareFavorite
Binding.matchStarred = Favorites.matchStarred

-- Repairs, imports and removes the PFX settings of an emitter.
Binding.backToPlain = Restoring.backToPlain
Binding.repair = Restoring.repair
Binding.startOver = Restoring.startOver
Binding.adoptNativeRate = Restoring.adoptNativeRate
Binding.importHint = Restoring.importHint
Binding.importLegacy = Restoring.importLegacy

return Binding
