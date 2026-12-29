--!strict
-- The preview of streams and bursts in Studio. Its parts are in the folder spawnpreview.
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Player = require(script.Parent.Parent.Runtime.Player)
local Snapshot = require(script.Parent.PreviewSnapshot)
local Resolver = require(script.Parent.SelectionEmitters)
local Contract = require(script.Parent.spawnpreview.Contract)
local Preparing = require(script.Parent.spawnpreview.Preparing)
local Owning = require(script.Parent.spawnpreview.Owning)
local Following = require(script.Parent.spawnpreview.Following)
local Commands = require(script.Parent.spawnpreview.Commands)
local Looping = require(script.Parent.spawnpreview.Looping)
local Selecting = require(script.Parent.spawnpreview.Selecting)
local Updating = require(script.Parent.spawnpreview.Updating)
local Reporting = require(script.Parent.spawnpreview.Reporting)

local Preview = {}

export type ConfigReader = Contract.ConfigReader
export type Ports = Contract.Ports

Preview.__index = Preview

export type Preview = Contract.Preview

function Preview.new(
	options: Player.Options?,
	readConfig: Contract.ConfigReader?,
	ports: Contract.Ports?
): Contract.Preview
	local configured: Contract.Ports = ports or {}
	local reader: Contract.ConfigReader = readConfig
		or function(emitter: ParticleEmitter)
			local value = Schema.readRuntime(emitter)
			return value
		end

	local self: Contract.Preview = setmetatable({
		options = options or {},
		readConfig = reader,
		ports = configured,
		features = configured.features or Schema.features,
		controller = nil :: any,
		companions = {},
		requests = {},
		request = nil,
		resolveExplicit = Resolver.new(configured.resolver),
		explicitMessage = "",
		pendingReplay = false,
		pausedScope = nil,
		copyOwners = {},
		copies = {},
		copySources = {},
		suspendedBySolo = {},
		pendingCleanup = {},
		labelVisible = false,
		message = "",
		player = nil,
		handle = nil,
		targets = {},
		resolved = nil,
		target = nil,
		visible = false,
		live = false,
		running = false,
		suspended = false,
		editFocused = true,
		focusReceived = false,
		blurReceived = false,
		resumeFrame = false,
		group = false,
		controlled = false,
		playableStream = false,
		closed = false,
		clock = 0,
		repeatAt = nil,
		revision = -1,
		observation = Snapshot.new(),
	}, Preview) :: any

	self.controller = self:_newController()
	return self
end

-- Creates the players of the selected emitters.
Preview._sync = Preparing._sync
Preview._newController = Preparing._newController
Preview._isolated = Preparing._isolated
Preview._preflight = Preparing._preflight
Preview._prepare = Preparing._prepare
Preview._observe = Preparing._observe
Preview._roots = Preparing._roots

-- Tells the panel what is playing.
Preview.copyFor = Reporting.copyFor
Preview.setLabelVisible = Reporting.setLabelVisible
Preview.stats = Reporting.stats
Preview.snapshot = Reporting.snapshot
Preview.authoredProperty = Reporting.authoredProperty
Preview.timer = Reporting.timer
Preview.close = Reporting.close

-- Finds which preview an emitter belongs to.
Preview._owner = Owning._owner
Preview.groupController = Owning.groupController
Preview.ownsExplicit = Owning.ownsExplicit
Preview.inspect = Owning.inspect
Preview.handleFor = Owning.handleFor
Preview._dropIdleCompanions = Owning._dropIdleCompanions
Preview._releaseMembers = Owning._releaseMembers
Preview._split = Owning._split

-- Applies an edit while the effect plays.
Preview._restartLoop = Following._restartLoop
Preview._hotSwap = Following._hotSwap
Preview.liveEdit = Following.liveEdit
Preview._followEndless = Following._followEndless
Preview._needsRestart = Following._needsRestart
Preview.refreshGroup = Following.refreshGroup

-- Emit, Play and Stop.
Preview._admit = Commands._admit
Preview._resolveNext = Commands._resolveNext
Preview.emitExplicit = Commands.emitExplicit
Preview.playExplicit = Commands.playExplicit
Preview.emitRoots = Commands.emitRoots
Preview.play = Commands.play
Preview.setReplay = Commands.setReplay
Preview.canStop = Commands.canStop
Preview._retryCleanup = Commands._retryCleanup
Preview.stop = Commands.stop

-- Plays effects again and lets an emitter join the next cycle.
Preview.replayingFor = Looping.replayingFor
Preview._muted = Looping._muted
Preview._suspend = Looping._suspend
Preview._returnsBeside = Looping._returnsBeside
Preview._settleSuspended = Looping._settleSuspended
Preview.loopingMember = Looping.loopingMember
Preview._joinsNextCycle = Looping._joinsNextCycle
Preview.setLayerReplay = Looping.setLayerReplay
Preview.replayExplicit = Looping.replayExplicit

-- Follows the selection and lets emitters go.
Preview.releaseSources = Selecting.releaseSources
Preview.releaseForApply = Selecting.releaseForApply
Preview.selectionChanged = Selecting.selectionChanged
Preview.setEditFocused = Selecting.setEditFocused

-- Does the work of one frame.
Preview.update = Updating.update

return Preview
