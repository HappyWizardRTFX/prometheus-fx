--!strict
--!optimize 2
local RunService = game:GetService("RunService")
local Schema = require(script.Parent.Schema)
local Schedule = require(script.Parent.Schedule)

local advance = Schedule._step
local advanceEvents = Schedule._advance

local Signal = require(script.Parent.Signal)
local RateLease = require(script.Parent.RateLease)
local LifetimeLease = require(script.Parent.LifetimeLease)
local FrameClock = require(script.Parent.FrameClock)

local Player = {}

-- P499: a variable rate or extra streams make the run drive emission itself.
local function manualRate(config: Schema.ConfigV2): boolean
	-- Several streams have independent windows, so one native Rate cannot follow them.
	return (config.stream ~= nil and config.stream.rate.kind ~= "Fixed")
		or (config.moreStreams ~= nil and #config.moreStreams > 0)
end

Player.__index = Player

export type Handle = {
	stop: (mode: string?) -> (),
	isPlaying: () -> boolean,
	finished: Signal.Signal,
	emissionFinished: Signal.Signal,
	instance: Instance?,
}

export type Options = {
	manual: boolean?,
	nativeRate: boolean?,
	emit: ((ParticleEmitter, number) -> ())?,
	clear: ((ParticleEmitter) -> ())?,
	allowed: ((ParticleEmitter) -> boolean)?,
}

type LifeEvent = { index: number, cycle: number, a: number, b: number, frameA: number?, frameB: number? }

type LifePending = {
	value: NumberRange,
	count: number,
	events: { { event: LifeEvent, side: string } },
	due: number,
}

type LifeMix = {
	frame: number,
	weight: number,
	a: number,
	forcedA: number,
	forcedB: number,
	maximum: number,
	rate: number,
	scale: number,
	value: NumberRange?,
	forced: boolean,
}

type Run = {
	emitter: ParticleEmitter,
	schedule: Schedule.State | Schedule.TrackState,
	v2: boolean,
	manualStream: boolean,
	handle: Handle,
	tail: number,
	frozenFor: number,
	stopped: boolean,
	done: boolean,
	connections: { RBXScriptConnection },
	emit: ((ParticleEmitter, number) -> ())?,
	wallStart: number?,
	native: RateLease.Lease?,
	original: RateLease.Snapshot?,
	life: LifetimeLease.Lease?,
	lifeFrame: number,
	lifeEpoch: number,
	lifeAge: number,
	quietLifeBurst: boolean,
	lifeScale: number,
	lifeStart: number,
	lifeSampleEpoch: number,
	lifeSample: NumberRange?,
	lifePending: LifePending?,
	lifeEvents: { LifeEvent },
	lifeClock: (() -> ())?,
	lifeMix: LifeMix,
}

type Work = { alive: boolean, before: (number) -> boolean, after: ((number) -> boolean)?, close: () -> () }

type Clock = {
	time: number,
	cursor: number,
	rate: number,
	fraction: number,
	nextTime: number,
	finished: boolean,
}

export type Player = typeof(setmetatable(
	{} :: {
		runs: { Run },
		works: { Work },
		current: { [ParticleEmitter]: Run },
		pending: { Signal.Signal },
		connection: RBXScriptConnection?,
		manual: boolean,
		nativeRate: boolean,
		features: { lifeEitherBurst: boolean, lifeEitherStream: boolean },
		nativeFrames: number,
		nativeRateIntegral: number,
		restoreFailures: number,
		closed: boolean,
		stepping: boolean,
		notifying: boolean,
		dirty: boolean,
		cursor: number,
		transitions: number,
		requests: number,
		particles: number,
		processingOffset: number,
		processingBudget: number,
		lastFailure: string,
		unsupported: number,
		emit: ((ParticleEmitter, number) -> ())?,
		clear: (ParticleEmitter) -> (),
		allowed: ((ParticleEmitter) -> boolean)?,
	},
	Player
))

local function quietLifeReady(run: Run, track: Schedule.TrackState): boolean
	-- Only event handling can change this eligibility. Quiet frames advance both clock positions together.
	return not run.done
		and not run.stopped
		and run.wallStart == nil
		and run.lifeStart == 0
		and run.lifePending == nil
		and not track.finished
		and track.cursor == track.time
end

local function modeCheck(mode: string?)
	assert(mode == nil or mode == "Complete" or mode == "Kill", "PFX stop mode must be Complete or Kill.")
end

function Player.new(options: Options?): Player
	local o: Options = options or {}
	assert(
		not o.nativeRate or (RunService:IsClient() and RunService:IsRunning()),
		"Native emission requires a running client."
	)

	return setmetatable({
		runs = {},
		works = {},
		current = {},
		pending = {},
		connection = nil,
		manual = o.manual == true,
		nativeRate = o.nativeRate == true,
		features = Schema.features,
		nativeFrames = 0,
		nativeRateIntegral = 0,
		restoreFailures = 0,
		closed = false,
		stepping = false,
		notifying = false,
		dirty = false,
		cursor = 1,
		transitions = 0,
		requests = 0,
		particles = 0,
		processingOffset = 0,
		processingBudget = 1024,
		lastFailure = "",
		unsupported = 0,
		emit = o.emit,
		clear = o.clear or function(e: ParticleEmitter)
			e:Clear()
		end,

		allowed = o.allowed,
	}, Player)
end

function Player._stopEmission(self: Player, run: Run)
	if not run.stopped then
		run.stopped = true
		run.quietLifeBurst = false
		if run.native then
			local native = run.native
			local captured = pcall(self._captureNative, self, run)
			local ok, restored

			if run.life and self.current[run.emitter] == run then
				-- Keep Rate at zero until the held Lifetime is safe to restore.
				ok, restored = pcall(RateLease.update, native, 0, false)
			else
				ok, restored = pcall(RateLease.release, native)
			end

			if not captured or not ok or not restored then
				self.restoreFailures += 1
			end
		end

		run.lifePending = nil
		table.insert(self.pending, run.handle.emissionFinished)
	end
end

function Player._captureNative(_self: Player, run: Run)
	local lease = run.native
	if lease and lease.active and run.emitter.TimeScale > 0 then
		run.tail = math.max(run.tail, lease.lifetime, math.clamp(run.emitter.Lifetime.Max, 0, 20))
	end
end

function Player.authoredRate(self: Player, emitter: ParticleEmitter): number
	local run = self.current[emitter]
	return RateLease.snapshot(emitter, if run then run.native else nil, if run then run.original else nil).rate
end

function Player.authoredEnabled(self: Player, emitter: ParticleEmitter): boolean
	local run = self.current[emitter]
	if run and run.native then
		return RateLease.authoredEnabled(run.native)
	end

	if run and run.original and RateLease.isWriting(emitter) then
		return run.original.enabled
	end

	return emitter.Enabled
end

function Player.ownsNativeEnabled(self: Player, emitter: ParticleEmitter): boolean
	if RateLease.isWriting(emitter) then
		return true
	end

	local run = self.current[emitter]
	return run ~= nil and run.native ~= nil and RateLease.ownsEnabled(run.native)
end

function Player.ownsNativeRate(_self: Player, emitter: ParticleEmitter): boolean
	return RateLease.ownsRate(emitter)
end

function Player._finish(self: Player, run: Run, clearResult: boolean?)
	if run.done then
		return
	end

	self:_stopEmission(run)

	if run.life then
		local safeRestore = clearResult ~= false

		-- Forced retirement (close, deletion or a failed sink) cannot leave a
		-- delayed restore behind. Clear owned cohorts before releasing their value.
		if clearResult == nil and run.tail > 0 and LifetimeLease.owns(run.life) then
			safeRestore = pcall(self.clear, run.emitter)
		end

		if not safeRestore then
			self.restoreFailures += 1
			self.lastFailure = "PFX could not clear its Lifetime cohort; restoration was relinquished."
		end

		local ok, restored = pcall(LifetimeLease.release, run.life, safeRestore)
		if not ok or not restored then
			self.restoreFailures += 1
		end
	end

	if run.native then
		local ok, restored = pcall(RateLease.release, run.native)
		if not ok or not restored then
			self.restoreFailures += 1
		end
	end

	if run.lifeClock then
		run.lifeClock()
		run.lifeClock = nil
	end

	run.done = true
	self.dirty = true
	if self.current[run.emitter] == run then
		self.current[run.emitter] = nil
	end

	for _, connection in run.connections do
		connection:Disconnect()
	end

	table.clear(run.connections)
	table.insert(self.pending, run.handle.finished)
end

function Player._reap(self: Player)
	if not self.dirty then
		return
	end

	self.dirty = false
	local write = 1

	for _, run in self.runs do
		if not run.done then
			self.runs[write] = run
			write += 1
		end
	end

	for i = #self.runs, write, -1 do
		self.runs[i] = nil
	end

	write = 1

	for _, work in self.works do
		if work.alive then
			self.works[write] = work
			write += 1
		end
	end

	for i = #self.works, write, -1 do
		self.works[i] = nil
	end

	if #self.runs == 0 and #self.works == 0 and self.connection then
		self.connection:Disconnect()
		self.connection = nil
	end
end

function Player._wake(self: Player)
	if not self.manual and not self.connection then
		self.connection = RunService.Heartbeat:Connect(function(dt)
			self:step(dt)
		end)
	end
end

function Player.addWork(
	self: Player,
	before: (number) -> boolean,
	after: ((number) -> boolean)?,
	close: () -> ()
): () -> ()
	assert(not self.closed, "PFX playback has stopped.")
	local work: Work = { alive = true, before = before, after = after, close = close }
	table.insert(self.works, work)
	self:_wake()

	return function()
		if not work.alive then
			return
		end

		work.alive = false
		self.dirty = true
		pcall(work.close)
		self:_settle()
	end
end

function Player._settle(self: Player)
	if self.stepping or self.notifying then
		return
	end

	self:_reap()
	self.notifying = true
	local index = 1
	while index <= #self.pending do
		self.pending[index]:Fire()
		index += 1
	end

	table.clear(self.pending)
	self.notifying = false
	self:_reap()
end

function Player._stop(self: Player, run: Run, mode: string?)
	modeCheck(mode)

	if run.done or self.current[run.emitter] ~= run then
		return
	end

	if run.v2 then
		-- An explicit Complete ends the run's deadline as well as its tracks.
		-- Natural emission completion keeps the deadline until Vanish X.
		(run.schedule :: Schedule.TrackState).killAt = nil
	end

	self:_stopEmission(run)

	if run.done or self.current[run.emitter] ~= run then
		self:_settle()
		return
	end

	if (mode or run.schedule.config.onFinish) == "Kill" then
		local cleared = pcall(self.clear, run.emitter)
		if cleared then
			run.tail = 0
		end

		-- A failed Clear cannot prove the owned particles have expired. Retire
		-- the run without restoring their Lifetime, just as forced close does.
		self:_finish(run, cleared)
	end

	if run.tail <= 0 then
		self:_finish(run)
	end

	self:_settle()
end

function Player.play(
	self: Player,
	emitter: ParticleEmitter,
	config: Schema.PlaybackConfig,
	seed: number?
): Handle
	assert(not self.closed, "PFX playback has stopped.")
	assert(seed == nil or (seed == seed and math.abs(seed) < math.huge), "PFX seed must be finite.")
	local v2 = config.version == 2
	local randomSeed = seed or Random.new():NextInteger(0, 2147483647)
	local schedule = if v2
		then Schedule.newV2(config :: Schema.ConfigV2, randomSeed)
		else Schedule.new(config :: Schema.Config, randomSeed)

	local stream = if v2 then (config :: Schema.ConfigV2).stream else nil
	local old = self.current[emitter]
	local lifeOriginal = LifetimeLease.snapshot(emitter, if old then old.life else nil)

	if old then
		self:_captureNative(old)
	end

	local original = if self.nativeRate
		then RateLease.snapshot(emitter, if old then old.native else nil, if old then old.original else nil)
		else nil

	local run: Run
	local handle: Handle = {
		stop = function(mode)
			self:_stop(run, mode)
		end,

		isPlaying = function()
			return not run.done
		end,

		finished = Signal.new(),
		emissionFinished = Signal.new(),
	}

	run = {
		emitter = emitter,
		schedule = schedule,
		v2 = v2,
		manualStream = v2 and manualRate(config :: Schema.ConfigV2),
		lifeFrame = 0,
		lifeEpoch = if old then old.lifeEpoch else -1,
		lifeAge = if old then old.lifeAge else FrameClock.frame,
		quietLifeBurst = false,
		lifeScale = if old and old.life
			then math.min(old.lifeScale, emitter.TimeScale)
			else emitter.TimeScale,
		lifeStart = if old
				and old.life
				and old.lifeEpoch == FrameClock.frame
			then FrameClock.frame + 1
			else 0,
		lifeSampleEpoch = -1,
		lifeEvents = {},
		lifeMix = {
			frame = FrameClock.frame,
			weight = 0,
			a = 0,
			forcedA = 0,
			forcedB = 0,
			maximum = 0,
			rate = 0,
			scale = emitter.TimeScale,
			forced = false,
		},
		handle = handle,
		tail = if old then old.tail else 0,
		frozenFor = 0,
		stopped = false,
		done = false,
		connections = {},
		emit = self.emit,
		wallStart = if self.manual then nil else os.clock(),
		original = original,
	}

	-- Register the new owner before notifying the replaced handle.
	self.current[emitter] = run
	table.insert(self.runs, run)

	if run.done or self.current[emitter] ~= run then
		self:_settle()
		return handle
	end

	table.insert(
		run.connections,
		emitter.Destroying:Connect(function()
			self:_finish(run)
			self:_settle()
		end)
	)

	table.insert(
		run.connections,
		emitter.AncestryChanged:Connect(function()
			if not emitter:IsDescendantOf(workspace) then
				self:_finish(run)
				self:_settle()
			end
		end)
	)

	if not emitter:IsDescendantOf(workspace) then
		self:_finish(run)
	end

	local lifeConfig = if v2 then (config :: Schema.ConfigV2).lifeEither else nil
	local ratePossible = if v2 then stream ~= nil else (config :: Schema.Config).rate.max > 0
	if
		not run.done
		and self.nativeRate
		and (ratePossible or lifeConfig ~= nil or (old and old.life ~= nil))
	then
		local lease = RateLease.new(emitter, original :: RateLease.Snapshot, function()
			self:_stop(run, "Complete")
		end, function(lifetime)
			if not run.done then
				run.tail = math.max(run.tail, lifetime)
			end
		end, v2 and stream ~= nil and emitter:HasTag(Schema.durationTag))
		run.native = lease

		for _, connection in lease.connections do
			table.insert(run.connections, connection)
		end

		local ok = pcall(RateLease.update, lease, 0, false)
		if not ok then
			self:_finish(run)
		end
	end

	if
		not run.done
		and self.current[emitter] == run
		and (
			(lifeConfig and (self.features.lifeEitherBurst or (stream and self.features.lifeEitherStream)))
			or (old and old.life and LifetimeLease.owns(old.life))
		)
	then
		local life = LifetimeLease.new(emitter, lifeOriginal, function()
			self:_stop(run, "Complete")
		end)
		run.life = life

		-- Streamless v2 runs can only borrow an inactive Rate lease. Their
		-- scheduled path never changes its zero rate.
		run.quietLifeBurst = v2 and stream == nil and quietLifeReady(run, schedule :: Schedule.TrackState)
		run.lifeClock = FrameClock.acquire()

		if life.connection then
			table.insert(run.connections, life.connection)
		end
	end

	if old then
		self:_finish(old)
	end

	if not run.done then
		self:_wake()
	end

	self:_settle()
	return handle
end

local function sameValueV2(a: Schema.Value, b: Schema.Value): boolean
	if a.kind ~= b.kind then
		return false
	end

	if a.kind == "Fixed" and b.kind == "Fixed" then
		return a.a == b.a
	elseif a.kind == "Between" and b.kind == "Between" then
		return a.min == b.min and a.max == b.max
	elseif a.kind == "Either" and b.kind == "Either" then
		return a.a == b.a and a.b == b.b and a.pick == b.pick
	end

	return false
end

local function sameStreamV2(a: Schema.Stream?, b: Schema.Stream?): boolean
	if (a == nil) ~= (b == nil) then
		return false
	end

	if not a or not b then
		return true
	end

	return a.mode == b.mode
		and a.hold == b.hold
		and a.forTime == b.forTime
		and a.times == b.times
		and (a.endless == true) == (b.endless == true)
		and a.on == b.on
		and a.pause == b.pause
		and a.start == b.start
		and sameValueV2(a.rate, b.rate)
end

local function sameEmissionV2(a: Schema.ConfigV2, b: Schema.ConfigV2): boolean
	if not sameStreamV2(a.stream, b.stream) then
		return false
	end

	local moreA, moreB = a.moreStreams, b.moreStreams
	local countA = if moreA then #moreA else 0
	local countB = if moreB then #moreB else 0
	if countA ~= countB then
		return false
	end

	if moreA and moreB then
		for i = 1, countA do
			if not sameStreamV2(moreA[i], moreB[i]) then
				return false
			end
		end
	end

	if #a.bursts ~= #b.bursts then
		return false
	end

	for i = 1, #a.bursts do
		local ba, bb = a.bursts[i], b.bursts[i]
		if
			ba.mode ~= bb.mode
			or ba.times ~= bb.times
			or ba.every ~= bb.every
			or ba.start ~= bb.start
			or not sameValueV2(ba.count, bb.count)
		then
			return false
		end
	end

	return true
end

local function sameTracksV2(a: Schema.ConfigV2, b: Schema.ConfigV2): boolean
	return a.onFinish == b.onFinish and a.vanishAt == b.vanishAt and sameEmissionV2(a, b)
end

-- Apply a live edit to a playing v2 run without restarting it. Returns false
-- when the edit needs a different native lease, so the caller restarts.
function Player.reconfigure(self: Player, emitter: ParticleEmitter, config: Schema.PlaybackConfig): boolean
	local run = self.current[emitter]
	if not run or run.done or not run.v2 or config.version ~= 2 then
		return false
	end

	local track = run.schedule :: Schedule.TrackState
	local nextConfig = config :: Schema.ConfigV2
	if
		(track.config.stream == nil) ~= (nextConfig.stream == nil)
		or (track.config.lifeEither == nil) ~= (nextConfig.lifeEither == nil)
		or track.config.onFinish ~= nextConfig.onFinish
	then
		return false
	end

	-- After the last emission only Vanish is still ahead, so only it can change.
	if run.stopped then
		local waitsForVanish = track.killAt ~= nil and not track.cleared
		if not waitsForVanish or not sameEmissionV2(track.config, nextConfig) then
			return false
		end
	end

	local oldLife = track.config.lifeEither
	local nextLife = nextConfig.lifeEither

	if sameTracksV2(track.config, nextConfig) then
		track.config = Schema.copyV2(nextConfig)
	else
		Schedule.reconfigureV2(track, nextConfig)
	end

	if
		oldLife ~= nil
		and nextLife ~= nil
		and (oldLife.a ~= nextLife.a or oldLife.b ~= nextLife.b or oldLife.pick ~= nextLife.pick)
	then
		run.lifeMix = {
			frame = FrameClock.frame,
			weight = 0,
			a = 0,
			forcedA = 0,
			forcedB = 0,
			maximum = 0,
			rate = 0,
			scale = emitter.TimeScale,
			value = nil,
			forced = false,
		}
		run.lifeSampleEpoch = -1
		run.lifeSample = nil
		local pending = run.lifePending

		if pending and run.life then
			local newA, newB = NumberRange.new(nextLife.a), NumberRange.new(nextLife.b)
			local firstEvent = pending.events[1]
			local side = if firstEvent then firstEvent.side else nil
			local remapped = if side == "a"
				then newA
				elseif side == "b" then newB
				elseif pending.value == NumberRange.new(oldLife.a) then newA
				else newB
			pending.value = remapped
		end
	end

	run.manualStream = manualRate(nextConfig)
	if run.manualStream and run.native and (run.native.active or run.native.requested ~= 0) then
		pcall(RateLease.update, run.native, 0, false)
	end

	if not run.done then
		self:_wake()
	end

	return true
end

local function emitLife(self: Player, run: Run, count: number): boolean
	if count <= 0 or run.done or run.stopped or self.current[run.emitter] ~= run then
		return false
	end

	local lifetime = math.clamp(run.emitter.Lifetime.Max, 0, 20)

	-- A sink may Emit and then throw. Reserve the cohort before invoking it.
	run.tail = math.max(run.tail, lifetime)
	if run.emit then
		run.emit(run.emitter, count)
	else
		run.emitter:Emit(count)
	end

	if not run.done then
		self.requests += 1
		self.particles += count
		run.tail = math.max(run.tail, lifetime)
	end

	return not run.done and not run.stopped and self.current[run.emitter] == run
end

local function emitSplit(self: Player, run: Run, result: Schedule.TrackResult, emitted: number)
	local lease = run.life :: LifetimeLease.Lease
	local state = run.schedule :: Schedule.TrackState
	local life = state.config.lifeEither
	local a = if life then NumberRange.new(life.a) else lease.original
	local b = if life then NumberRange.new(life.b) else lease.original
	local frame = FrameClock.frame
	local streamCount = emitted - result.burstEmit
	local streaming = (run.native ~= nil and run.native.active) or streamCount > 0
	local mix = run.lifeMix
	local function weigh(weight: number, value: NumberRange?, forced: boolean)
		mix.weight += weight
		mix.maximum = math.max(mix.maximum, weight)

		if value == a then
			mix.a += weight

			if forced then
				mix.forcedA += weight
			end
		elseif forced then
			mix.forcedB += weight
		end
	end

	if mix.frame ~= frame then
		-- Attribute the completed interval to the value/Rate that produced it,
		-- not the new Rate sampled by the schedule at this Heartbeat.
		if frame == mix.frame + 1 then
			weigh(
				mix.rate * FrameClock.delta * math.min(mix.scale, run.emitter.TimeScale),
				mix.value,
				mix.forced
			)
		end

		mix.frame, mix.rate, mix.value, mix.forced = frame, 0, nil, false
	end

	local tolerance = 0.15
	if
		life
		and a ~= b
		and mix.weight >= math.max(1, mix.maximum) / tolerance
		and (
			mix.forcedA / mix.weight > life.pick / 100 + tolerance
			or 1 - mix.forcedB / mix.weight < life.pick / 100 - tolerance
		)
	then
		self.unsupported += 1
		self.lastFailure = string.format(
			"PFX Lifetime Either service limit: frame %d, forced A %.6g, forced B %.6g, total weight %.6g, target %.6g, tolerance %.2f, rate %.6g, seed %d.",
			frame,
			mix.forcedA,
			mix.forcedB,
			mix.weight,
			life.pick / 100,
			tolerance,
			run.schedule.rate,
			state.seed
		)
		warn(self.lastFailure)

		self:_stop(run, "Complete")
		return
	end

	local sampled: NumberRange? = nil

	if streaming then
		if life and self.features.lifeEitherStream and run.lifeSampleEpoch ~= frame then
			run.lifeFrame += 1
			run.lifeSampleEpoch = frame

			-- Burst fences take precedence. Free frames repay the observed Stream
			-- mixture error without changing Rate, quotas or the frame fence.
			local quantum =
				math.max(run.schedule.rate * FrameClock.delta * run.emitter.TimeScale, streamCount, 1e-9)

			local target = life.pick / 100
			local probability = math.clamp(target + (target * mix.weight - mix.a) / quantum, 0, 1)
			run.lifeSample = if Schedule.sample(state.seed, run.lifeFrame, 4) < probability then a else b
		end

		sampled = if life and self.features.lifeEitherStream then run.lifeSample else lease.original
	end

	local allocations: { LifeEvent } = {}
	local totalA, totalB = 0, 0

	for _, event in result.events do
		local nA = event.count

		if life and self.features.lifeEitherBurst then
			local amount = event.count * life.pick / 100
			nA = math.floor(amount)
			if Schedule.sample(state.seed, event.cycle, 100 * event.index + 4) < amount - nA then
				nA += 1
			end
		end

		local record: LifeEvent = { index = event.index, cycle = event.cycle, a = nA, b = event.count - nA }
		table.insert(allocations, record)
		table.insert(run.lifeEvents, record)

		if #run.lifeEvents > 128 then
			table.remove(run.lifeEvents, 1)
		end

		totalA += record.a
		totalB += record.b
	end

	local pending = run.lifePending
	local due = pending ~= nil and pending.due <= frame
	if not streaming and not due and totalA + totalB == 0 then
		return
	end

	local value = if run.lifeEpoch == frame
		then lease.last
		else if due
			then (pending :: LifePending).value
			else if sampled
				then sampled
				else if (lease.last == a and totalA > 0) or (lease.last == b and totalB > 0)
					then lease.last
					else if totalA > 0 then a else b

	if not LifetimeLease.update(lease, value) then
		return
	end

	run.lifeEpoch = frame
	if run.native and run.native.active then
		mix.rate, mix.scale, mix.value, mix.forced = run.schedule.rate, run.emitter.TimeScale, value, due
	elseif streamCount > 0 then
		weigh(streamCount, value, due)
	end

	local count = streamCount

	if due then
		local ready = pending :: LifePending
		count += ready.count

		for _, item in ready.events do
			if item.side == "a" then
				item.event.frameA = frame
			else
				item.event.frameB = frame
			end
		end

		run.lifePending = nil
	end

	local function allocate(record: LifeEvent, side: string, amount: number, lifetime: NumberRange)
		if amount <= 0 then
			return
		end

		if lifetime == value then
			count += amount

			if side == "a" then
				record.frameA = frame
			else
				record.frameB = frame
			end
		else
			local waiting = run.lifePending
			if not waiting then
				waiting = { value = lifetime, count = 0, events = {}, due = frame + 1 }
				run.lifePending = waiting
			end

			local queued = waiting :: LifePending
			assert(queued.value == lifetime, "PFX Lifetime phase values conflict.")

			assert(
				#queued.events < 256,
				"PFX Lifetime event service limit exceeded before another real Heartbeat."
			)

			queued.count += amount
			table.insert(queued.events, { event = record, side = side })
		end
	end

	for _, record in allocations do
		allocate(record, "a", record.a, a)
		allocate(record, "b", record.b, b)
	end

	if count > 0 then
		emitLife(self, run, count)
	end
end

@native
local function quietLifePrefix(self: Player, dt: number, start: number, count: number, offset: number): number
	local runs = self.runs
	local frame, frameDelta = FrameClock.frame, FrameClock.delta
	local previousFrame = frame - 1
	local index = (start + offset - 1) % count + 1

	while offset < count do
		local run = runs[index]
		if not run.quietLifeBurst then
			break
		end

		local clock = run.schedule :: Clock
		local previous = clock.time
		self.processingOffset = offset

		local scale: number = run.emitter.TimeScale
		if scale ~= 1 then
			scale = math.clamp(scale, 0, 1)
		end

		local now = previous + dt * scale
		if scale == 0 or now >= clock.nextTime or previous < now - 0.25 then
			break
		end

		-- No native field write or callback can occur in this prefix. A later
		-- owner that might produce one returns to the ordered traversal below.
		local prior, previousScale = run.lifeAge, run.lifeScale
		if prior == frame then
			if scale < previousScale then
				run.lifeScale = scale
			end
		else
			if prior == previousFrame then
				local tail = run.tail
				if tail > 0 then
					run.tail = math.max(0, tail - frameDelta * math.min(scale, previousScale))
				end
			end

			run.lifeAge = frame

			if scale ~= previousScale then
				run.lifeScale = scale
			end
		end

		clock.time, clock.cursor = now, now
		offset += 1
		index = if index == count then 1 else index + 1
	end

	return offset
end

@native
local function traverse(
	self: Player,
	dt: number,
	start: number,
	count: number,
	offset: number,
	budget: number
): number
	local runs, allowed = self.runs, self.allowed
	local candidate = runs[(start + offset - 1) % count + 1]
	if budget > 0 and not allowed and candidate.quietLifeBurst then
		offset = quietLifePrefix(self, dt, start, count, offset)
		if offset == count then
			return budget
		end
	end

	-- Split the remaining cyclic order without a wrap branch for each owner.
	-- Keep the same checkpoints for protected error/budget recovery.
	local first = (start + offset - 1) % count + 1
	local last = math.min(count, first + count - offset - 1)
	local second = count - offset - (last - first + 1)
	local position = offset

	for segment = 1, 2 do
		local low = if segment == 1 then first else 1
		local high = if segment == 1 then last else second
		for index = low, high do
			self.processingOffset = position
			position += 1
			local run = runs[index]
			if run.done then
				continue
			end

			local emitter = run.emitter
			local lease, life = run.native, run.life
			if lease and not life and not emitter:IsDescendantOf(workspace) then
				self:_finish(run)
				continue
			end

			-- Read the live property even with Deferred signals. At normal speed
			-- there is no clamp or rescaling to perform.
			local scale: number = emitter.TimeScale
			local delta = dt

			if scale ~= 1 then
				scale = math.clamp(scale, 0, 1)
				delta *= scale
			end

			if
				lease
				and lease.active
				and not run.manualStream
				and scale > 0
				and budget > 0
				and not life
				and not allowed
			then
				local schedule = run.schedule :: Clock
				local previous = schedule.time
				local now = previous + delta
				if
					lease.requested == schedule.rate
					and now < schedule.nextTime
					and previous >= now - 0.25
				then
					-- Active leases have passed startDelay/first-tick clipping, are not
					-- stopped/finished, and match both this segment's rate and cursor=time.
					-- The ordinary native segment has no event, lease write or callback.
					-- Keep the exact accumulator arithmetic of Schedule._step while
					-- avoiding its return/dispatch and the generic emission branches.
					local rate = schedule.rate
					local elapsed = now - previous
					if elapsed > 0 then
						local total = schedule.fraction + rate * elapsed
						local fraction = total - math.floor(total + 1e-10)
						schedule.fraction = if fraction > 0 then fraction else 0
					end

					schedule.time, schedule.cursor = now, now

					-- A continuously active tail equal to the current Lifetime stays equal
					-- after aging/refill; older captured tails still age conservatively.
					if run.tail ~= lease.lifetime then
						run.tail = math.max(0, run.tail - delta, lease.lifetime)
					end

					self.nativeFrames += 1
					self.nativeRateIntegral += rate * delta
					continue
				end
			end

			local age = delta

			if life then
				-- Age only consecutive real Heartbeats and keep the smaller observed scale.
				local frame = FrameClock.frame
				age = if frame == run.lifeAge + 1
					then FrameClock.delta * math.min(scale, run.lifeScale)
					else 0

				run.lifeScale = if frame == run.lifeAge then math.min(scale, run.lifeScale) else scale
				run.lifeAge = frame
			end

			if
				not run.manualStream
				and not run.stopped
				and scale > 0
				and not allowed
				and budget > 0
				and not run.wallStart
				and not lease
				and not life
			then
				local clock = run.schedule :: Clock
				local previous = clock.time
				local now = previous + delta
				if
					clock.rate == 0
					and not clock.finished
					and clock.cursor == previous
					and now < clock.nextTime
					and previous >= now - 0.25
				then
					-- A Burst-only interval with no event or queued birth cannot
					-- change the held lifetime, stream weights or the native lease.
					clock.time, clock.cursor = now, now
					run.tail = math.max(0, run.tail - age)
					continue
				end
			end

			-- A quiet Lifetime interval only advances private clocks. AncestryChanged
			-- retires its lease, and every path that could emit or write checks
			-- Workspace synchronously before touching the emitter.
			if lease and life and not emitter:IsDescendantOf(workspace) then
				self:_finish(run)
				continue
			end

			local scheduleDelta = delta
			local wallStart = run.wallStart
			if wallStart then
				-- Heartbeat dt can include time before this run was created mid-frame.
				-- Existing inherited tails still age across the whole frame below.
				scheduleDelta = math.min(dt, math.max(0, os.clock() - wallStart)) * scale
				run.wallStart = nil
			end

			run.tail = math.max(0, run.tail - age)

			if lease and lease.active and scale > 0 then
				run.tail = math.max(run.tail, lease.lifetime)
			end

			local track = if run.v2 then run.schedule :: Schedule.TrackState else nil
			local deadline = track and track.killAt ~= nil and not track.cleared
			if (not run.stopped or deadline) and scale > 0 and FrameClock.frame >= run.lifeStart then
				local fenced = run.lifeStart > 0
				if fenced then
					-- A replacement could not produce before this fence. Start its
					-- schedule here, so a long deferred first tick cannot clip event0.
					run.lifeStart, run.wallStart, scheduleDelta = 0, nil, 0
				end

				local emitted, transitions, finished, clear, bursts = 0, 0, false, false, 0
				local trackResult: Schedule.TrackResult? = nil

				if track then
					local result =
						Schedule.advanceV2(track, scheduleDelta, if budget >= 64 then 64 else budget)
					trackResult = result

					emitted, transitions, finished, clear, bursts =
						result.emit, result.transitions, result.finished, result.clear, result.burstEmit
				elseif lease and not allowed then
					-- The ordinary active segment was handled above. Reuse the bounded
					-- event/hitch path directly instead of checking the value fast path again.
					local result = advanceEvents(
						run.schedule :: Schedule.State,
						scheduleDelta,
						if budget >= 64 then 64 else budget
					)

					emitted, transitions, finished, clear, bursts =
						result.emit, result.transitions, result.finished, result.clear, result.burstEmit
				else
					emitted, transitions, finished, clear, bursts = advance(
						run.schedule :: Schedule.State,
						scheduleDelta,
						if budget >= 64 then 64 else budget
					)
				end

				budget -= transitions
				self.processingBudget = budget

				if clear then
					-- Vanish invalidates queued births before servicing a due B.
					run.lifePending = nil
				end

				local permitted = not allowed or allowed(emitter)

				if lease and not run.manualStream then
					local ready = not finished
						and run.schedule.nextTime > run.schedule.time
						and run.schedule.cursor == run.schedule.time
						and run.schedule.time >= run.schedule.start
						and permitted

					local rate = run.schedule.rate
					local active = ready and rate > 0
					local desired = if active then rate else 0

					-- Unchanged segments need no lease call. All writes still go through
					-- its foreign-value validation and reentrant restoration guards.
					if lease.requested ~= desired or lease.active ~= active then
						RateLease.update(lease, rate, active)
					end

					emitted = bursts

					if lease.active then
						run.tail = math.max(run.tail, lease.lifetime)
						self.nativeFrames += 1
						self.nativeRateIntegral += run.schedule.rate * scheduleDelta
					end
				end

				if permitted and not run.done and not run.stopped and run.life and trackResult then
					emitSplit(self, run, trackResult, emitted)
				elseif emitted > 0 and permitted and not run.done and not run.stopped then
					local lifetime = math.clamp(emitter.Lifetime.Max, 0, 20)

					if run.emit then
						run.emit(emitter, emitted)
					else
						emitter:Emit(emitted)
					end

					if not run.done then
						self.requests += 1
						self.particles += emitted
						run.tail = math.max(run.tail, lifetime)
					end
				end

				if not run.done and finished and (clear or not run.lifePending) then
					self:_stopEmission(run)

					if clear and self.current[emitter] == run then
						local cleared = pcall(self.clear, emitter)
						if cleared then
							run.tail = 0
						end

						self:_finish(run, cleared)
					end
				end

				if life and track and not track.streamState then
					run.quietLifeBurst = quietLifeReady(run, track)
				end
			end

			if run.stopped and run.tail > 0 and scale <= 0 then
				run.frozenFor += dt
				if run.frozenFor >= 2 then
					local cleared = pcall(self.clear, emitter)
					self:_finish(run, cleared)
				end
			elseif run.stopped and run.tail <= 0 and not (track and track.killAt and not track.cleared) then
				self:_finish(run)
			elseif run.frozenFor > 0 then
				run.frozenFor = 0
			end
		end
	end

	return budget
end

function Player.step(self: Player, dt: number)
	assert(dt >= 0 and dt < math.huge, "PFX delta must be finite and nonnegative.")

	if self.closed or self.stepping then
		return
	end

	self.stepping = true
	for _, work in self.works do
		if work.alive then
			local ok, alive = pcall(work.before, dt)
			if not ok or not alive then
				work.alive = false
				self.dirty = true
				pcall(work.close)
			end
		end
	end

	local count, budget = #self.runs, 1024
	local start = if count > 0 then (self.cursor - 1) % count + 1 else 1
	local offset = 0

	self.processingBudget = budget

	while offset < count do
		local ok, remaining = pcall(traverse, self, dt, start, count, offset, budget)
		if ok then
			budget = remaining :: number
			break
		end

		local failedIndex = (start + self.processingOffset - 1) % count + 1
		self.lastFailure = "PFX playback stopped: " .. tostring(remaining)
		self:_finish(self.runs[failedIndex])
		offset, budget = self.processingOffset + 1, self.processingBudget
	end

	self.cursor = start + 1
	self.transitions = 1024 - budget
	for _, work in self.works do
		if work.alive and work.after then
			local ok, alive = pcall(work.after, dt)
			if not ok or not alive then
				work.alive = false
				self.dirty = true
				pcall(work.close)
			end
		end
	end

	self.stepping = false
	self:_settle()
end

function Player.detach(self: Player, emitter: ParticleEmitter, handle: Handle)
	local run = self.current[emitter]
	if not run or run.handle ~= handle then
		return
	end

	-- The emitter and any live particles have been handed to another owner.
	if run.native then
		RateLease.release(run.native, false)
		run.native = nil
	end

	if run.life then
		LifetimeLease.release(run.life, false)
		run.life = nil
	end

	self:_finish(run)
	self:_settle()
end

function Player.stopTargets(self: Player, target: Instance): { Handle }
	-- A stop callback may replace another run; only stop this invocation's owners.
	local handles: { Handle } = {}

	for emitter, run in self.current do
		if emitter == target or emitter:IsDescendantOf(target) then
			table.insert(handles, run.handle)
		end
	end

	return handles
end

function Player.stop(self: Player, target: Instance, mode: string?)
	modeCheck(mode)

	for _, handle in self:stopTargets(target) do
		handle.stop(mode)
	end
end

function Player.stats(self: Player): { active: number, connections: number, transitions: number }
	local connections = if self.connection then 1 else 0
	local active = 0
	local clock = false

	for _, run in self.runs do
		clock = clock or run.lifeClock ~= nil

		if not run.done then
			active += 1
		end

		for _, connection in run.connections do
			if connection.Connected then
				connections += 1
			end
		end
	end

	return {
		active = active,
		connections = connections + (if clock then 1 else 0),
		transitions = self.transitions,
	}
end

function Player.close(self: Player)
	if self.closed then
		return
	end

	self.closed = true
	local wasStepping = self.stepping

	-- Destroying/ancestry callbacks must not compact the arrays being closed.
	self.stepping = true
	for _, work in self.works do
		if work.alive then
			work.alive = false
			self.dirty = true
			pcall(work.close)
		end
	end

	for _, run in self.runs do
		self:_finish(run)
	end

	self.stepping = wasStepping
	self:_settle()
end

function Player.group(handles: { Handle }): Handle
	local finished, emitted = Signal.new(), Signal.new()
	local remaining, emitting = #handles, #handles

	local function done()
		remaining -= 1
		if remaining == 0 then
			finished:Fire()
			table.clear(handles)
		end
	end

	local function stopped()
		emitting -= 1
		if emitting == 0 then
			emitted:Fire()
		end
	end

	for _, handle in handles do
		if handle.emissionFinished.fired then
			stopped()
		else
			handle.emissionFinished:Once(stopped)
		end

		if handle.finished.fired then
			done()
		else
			handle.finished:Once(done)
		end
	end

	if remaining == 0 then
		finished:Fire()
		emitted:Fire()
	end

	return {
		stop = function(mode)
			modeCheck(mode)
			local copy = table.clone(handles)
			for _, h in copy do
				h.stop(mode)
			end
		end,

		isPlaying = function()
			return not finished.fired
		end,

		finished = finished,
		emissionFinished = emitted,
	}
end

return Player
