--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Player = require(script.Parent.Parent.Runtime.Player)
local Signal = require(script.Parent.Parent.Runtime.Signal)
local Timing = require(script.Parent.SpawnTiming)

local Snapshot = {}

type Config = Schema.Config | Schema.ConfigV2

Snapshot.__index = Snapshot

export type State = "Before" | "Delay" | "Emitting" | "Fading" | "Stopped" | "Completed" | "Frozen"

export type Info = {
	state: State,
	elapsed: number,
	timing: Timing.Result?,
	scheduleRunning: boolean,
	visibleComplete: boolean,
	generation: number,
}

export type Snapshot = typeof(setmetatable(
	{} :: {
		target: ParticleEmitter?,
		elapsed: number,
		generation: number,
		started: boolean,
		stopped: boolean,
		completed: boolean,
		emissionFinished: boolean,
		timing: Timing.Result?,
		config: Config?,
		clock: (() -> number)?,
		startAt: number,
		connections: { Signal.Connection },
	},
	Snapshot
))

function Snapshot.new(): Snapshot
	return setmetatable({
		target = nil,
		elapsed = 0,
		generation = 0,
		started = false,
		stopped = false,
		completed = false,
		emissionFinished = false,
		timing = nil,
		config = nil,
		clock = nil,
		startAt = 0,
		connections = {},
	}, Snapshot)
end

function Snapshot.disconnect(self: Snapshot)
	for _, connection in self.connections do
		connection:Disconnect()
	end

	table.clear(self.connections)
end

function Snapshot.reset(self: Snapshot, target: ParticleEmitter?)
	self:disconnect()
	self.generation += 1
	self.target, self.elapsed, self.started, self.stopped, self.completed, self.emissionFinished =
		target, 0, false, false, false, false
	self.timing, self.config = nil, nil
	self.clock, self.startAt = nil, 0
end

function Snapshot.captureClock(self: Snapshot)
	if self.clock then
		local elapsed = self.clock()
		if elapsed == elapsed and elapsed >= 0 and elapsed < math.huge then
			self.elapsed = elapsed
		end
	end
end

function Snapshot.start(
	self: Snapshot,
	target: ParticleEmitter,
	config: Config,
	handle: Player.Handle,
	clock: (() -> number)?,
	startAt: number?
)
	self:reset(target)
	self.started = true
	self.clock = clock

	local life = { min = target.Lifetime.Min, max = target.Lifetime.Max }

	if config.version == Schema.legacyVersion then
		local old = config :: Schema.Config
		self.config, self.timing = Schema.copy(old), Timing.calculate(old, life)
		self.startAt = startAt or old.delay.max
	else
		local current = config :: Schema.ConfigV2
		self.config, self.timing = Schema.copyV2(current), Timing.calculateV2(current, life)
		self.startAt = startAt or Timing.firstV2(current)
	end

	self:captureClock()
	local generation = self.generation
	self.completed, self.emissionFinished = handle.finished.fired, handle.emissionFinished.fired
	table.insert(
		self.connections,
		handle.finished:Once(function()
			if self.generation == generation and not self.stopped then
				self:captureClock()
				self.clock = nil
				self.completed = true
				self:disconnect()
			end
		end)
	)

	table.insert(
		self.connections,
		handle.emissionFinished:Once(function()
			if self.generation == generation and not self.stopped then
				self.emissionFinished = true
			end
		end)
	)
end

function Snapshot.stop(self: Snapshot)
	if (not self.started or self.stopped) and #self.connections == 0 then
		return
	end

	self:disconnect()
	self:captureClock()
	self.clock = nil
	if self.started then
		self.stopped = true
	end

	self.generation += 1
end

function Snapshot.reconfigure(self: Snapshot, config: Config)
	local target = self.target
	if not self.started or self.stopped or self.completed or not target then
		return
	end

	local life = { min = target.Lifetime.Min, max = target.Lifetime.Max }

	if config.version == Schema.legacyVersion then
		local old = config :: Schema.Config
		self.config, self.timing = Schema.copy(old), Timing.calculate(old, life)
		self.startAt = old.delay.max
	else
		local current = config :: Schema.ConfigV2
		self.config, self.timing = Schema.copyV2(current), Timing.calculateV2(current, life)
		self.startAt = Timing.firstV2(current)
	end
end

function Snapshot.tick(self: Snapshot, dt: number)
	local target = self.target
	if
		not self.started
		or self.stopped
		or self.completed
		or not target
		or not target:IsDescendantOf(workspace)
	then
		return
	end

	if self.clock then
		self:captureClock()
	elseif dt == dt and dt > 0 and dt < math.huge then
		self.elapsed += dt * math.clamp(target.TimeScale, 0, 1)
	end
end

function Snapshot.read(self: Snapshot): Info
	local timing = self.timing
	local visibleComplete = timing ~= nil
		and (
			not timing.canEmit or (timing.visibleEnd ~= nil and self.elapsed >= (timing.visibleEnd :: number))
		)

	local state: State = "Before"

	if self.started then
		if self.stopped then
			state = "Stopped"
		elseif self.completed or visibleComplete then
			state = "Completed"
		elseif self.target and self.target.TimeScale == 0 then
			state = "Frozen"
		elseif self.config and self.elapsed < self.startAt then
			state = "Delay"
		elseif
			self.emissionFinished or (timing and timing.lastEmission and self.elapsed > timing.lastEmission)
		then
			state = "Fading"
		else
			state = "Emitting"
		end
	end

	return {
		state = state,
		elapsed = self.elapsed,
		timing = timing,
		scheduleRunning = self.started and not self.stopped and not self.completed,
		visibleComplete = visibleComplete,
		generation = self.generation,
	}
end

function Snapshot.format(info: Info): string
	if info.state == "Before" then
		return "Not started"
	end

	local timing = info.timing
	local label = if info.state == "Frozen"
		then "Frozen (TimeScale=0)"
		else if info.state == "Fading" then "Particles fading" else info.state

	if info.state == "Completed" and info.scheduleRunning then
		label = "Visible effect complete; schedule continues"
	end

	if timing and not timing.canEmit then
		label = "No emission" .. (if info.scheduleRunning then "; schedule continues" else "")
	end

	local clock = string.format("%.2f s", info.elapsed)

	if timing and not timing.infiniteSchedule and timing.visibleEnd and timing.visibleEnd < math.huge then
		clock = string.format(
			"%s%.2f / %.2f s",
			if timing.estimated then "~" else "",
			math.min(info.elapsed, timing.visibleEnd),
			timing.visibleEnd
		)
	elseif timing and timing.estimated then
		clock = "~" .. clock
	end

	if timing and timing.infiniteSchedule then
		label ..= "; schedule infinite"
	end

	return clock .. "  |  " .. label
end

return Snapshot
