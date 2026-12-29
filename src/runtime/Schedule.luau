--!strict
--!optimize 2
local Schema = require(script.Parent.Schema)

local Schedule = {}

type Event = { index: number, burst: Schema.Burst }

export type Result = {
	emit: number,
	burstEmit: number,
	clear: boolean,
	finished: boolean,
	transitions: number,
	catchingUp: boolean,
}

export type State = {
	config: Schema.Config,
	events: { Event },
	seed: number,
	cycleSeed: number,
	time: number,
	cursor: number,
	loopIndex: number,
	start: number,
	duration: number,
	ending: number,
	nextTime: number,
	rate: number,
	fraction: number,
	burstIndex: number,
	finished: boolean,
	result: Result,
}

local function mix(n: number): number
	n = bit32.bxor(n, bit32.rshift(n, 16))
	n = bit32.band(n * 1664525 + 1013904223, 0xffffffff)
	return bit32.bxor(n, bit32.rshift(n, 13))
end

function Schedule.sample(seed: number, cycle: number, channel: number): number
	return mix(bit32.bxor(mix(bit32.bxor(seed % 4294967296, cycle % 4294967296)), channel)) / 4294967296
end

function Schedule.sampleSlot(seed: number, cycle: number, index: number, channel: number): number
	local cycleSeed = mix(bit32.bxor(seed % 4294967296, cycle % 4294967296))
	return mix(bit32.bxor(cycleSeed, bit32.lrotate(index % 4294967296, 11), channel)) / 4294967296
end

local function cycleSample(state: State, channel: number): number
	return mix(bit32.bxor(state.cycleSeed, channel)) / 4294967296
end

local function roll(state: State, bounds: Schema.Range, channel: number): number
	-- Samples are addressed by seed/cycle/channel, not consumed from an RNG.
	-- A constant bound has the same value without computing an unused draw.
	if bounds.min == bounds.max then
		return bounds.min + 0
	end

	return bounds.min + (bounds.max - bounds.min) * cycleSample(state, channel)
end

local function nextTime(state: State)
	local event = state.events[state.burstIndex]
	state.nextTime = if event and event.burst.time < state.duration
		then state.start + event.burst.time
		else state.ending
end

local function loop(state: State, start: number)
	state.start, state.cursor, state.burstIndex = start, start, 1

	-- Channel draws share a seed/cycle prefix; retaining it consumes no draw.
	state.cycleSeed = mix(bit32.bxor(state.seed % 4294967296, state.loopIndex % 4294967296))
	state.duration, state.rate = roll(state, state.config.duration, 12), roll(state, state.config.rate, 11)
	state.ending = start + state.duration
	nextTime(state)
end

function Schedule.new(config: Schema.Config, seed: number?): State
	local copy = Schema.copy(config)
	local state: State = {
		config = copy,
		events = {},
		seed = seed or 0,
		cycleSeed = 0,
		time = 0,
		cursor = 0,
		loopIndex = 1,
		start = 0,
		duration = 1,
		ending = 1,
		nextTime = 1,
		rate = 0,
		fraction = 0,
		burstIndex = 1,
		finished = false,
		result = {
			emit = 0,
			burstEmit = 0,
			clear = false,
			finished = false,
			transitions = 0,
			catchingUp = false,
		},
	}

	for i, burst in copy.bursts do
		table.insert(state.events, { index = i, burst = burst })
	end

	table.sort(state.events, function(a, b)
		return if a.burst.time == b.burst.time then a.index < b.index else a.burst.time < b.burst.time
	end)

	local delay = copy.delay.min + (copy.delay.max - copy.delay.min) * Schedule.sample(state.seed, 0, 13)
	loop(state, delay)
	return state
end

local function integrate(state: State, finish: number, window: number)
	local from = state.cursor
	if finish <= from then
		return
	end

	if window > from then
		local oldEnd = math.min(finish, window)
		local old = state.fraction + state.rate * (oldEnd - from)
		state.fraction = old - math.floor(old)
		from = oldEnd
	end

	if finish > from then
		local total = state.fraction + state.rate * (finish - from)
		local emit = math.floor(total + 1e-10)
		state.result.emit += emit
		state.fraction = math.max(0, total - emit)
	end

	state.cursor = finish
end

-- Internal entry: Player validates dt once, scales it by native 0..1 TimeScale,
-- and supplies an integer budget in 0..64. Public callers use advance below.
function Schedule._advance(state: State, dt: number, limit: number): Result
	local result = state.result
	result.emit, result.clear, result.transitions = 0, false, 0
	result.burstEmit = 0

	if state.finished then
		result.finished = true
		result.catchingUp = false
		return result
	end

	state.time += dt

	-- All starts/cursors/events are nonnegative; a negative early window is equivalent to zero.
	local window = state.time - 0.25

	if limit > 0 and state.time >= state.start and state.time < state.nextTime then
		local elapsed = state.time - state.cursor
		if elapsed > 0 and state.cursor >= window then
			local total = state.fraction + state.rate * elapsed
			local emitted = math.floor(total + 1e-10)
			result.emit, state.fraction, state.cursor = emitted, math.max(0, total - emitted), state.time
		else
			integrate(state, state.time, window)
		end

		result.finished, result.catchingUp = false, false
		return result
	end

	while result.transitions < limit and state.time >= state.start do
		local ending = state.ending
		local event = state.events[state.burstIndex]
		local eventTime = state.nextTime
		if eventTime > state.time then
			integrate(state, state.time, window)
			break
		end

		integrate(state, eventTime, window)
		result.transitions += 1

		if eventTime < ending and event then
			local burst = event.burst
			if
				eventTime >= window
				and (not burst.firstLoop or state.loopIndex == 1)
				and (
					burst.chance == 1
					or (burst.chance > 0 and cycleSample(state, 200 + event.index) < burst.chance)
				)
			then
				local count = burst.count.min
				if burst.count.max ~= count then
					count += math.floor(cycleSample(state, 100 + event.index) * (burst.count.max - count + 1))
				end

				result.emit += count
				result.burstEmit += count
			end

			state.burstIndex += 1
			nextTime(state)
		else
			local count = if state.config.loop == "Once" then 1 else state.config.loopCount
			if state.config.loop ~= "Infinite" and state.loopIndex >= count then
				state.finished = true
				result.clear = state.config.onFinish == "Kill"
				break
			end

			state.loopIndex += 1
			loop(state, ending)
		end
	end

	result.finished = state.finished
	result.catchingUp = not state.finished and state.cursor < state.time and state.time >= state.start
	return result
end

function Schedule.advance(state: State, dt: number, budget: number?): Result
	assert(dt >= 0 and dt < math.huge, "Schedule delta must be finite and nonnegative.")
	return Schedule._advance(state, dt, math.clamp(math.floor(budget or 64), 0, 64))
end

-- Player consumes values before invoking a sink, avoiding a mutable result lease
-- and its per-frame writes on the ordinary no-event path. The event/hitch path
-- remains the same bounded scheduler as the public API.
function Schedule._step(state: State, dt: number, limit: number): (number, number, boolean, boolean, number)
	local now = state.time + dt
	if
		not state.finished
		and limit > 0
		and now >= state.start
		and now < state.nextTime
		and state.cursor >= now - 0.25
	then
		local elapsed = now - state.cursor
		local emitted = 0

		if elapsed > 0 then
			local total = state.fraction + state.rate * elapsed
			emitted = math.floor(total + 1e-10)
			state.fraction = math.max(0, total - emitted)
		end

		state.time, state.cursor = now, now
		return emitted, 0, false, false, 0
	end

	local result = Schedule._advance(state, dt, limit)
	return result.emit, result.transitions, result.finished, result.clear, result.burstEmit
end

-- Track scheduling is a separate data-version branch inside the same module.
-- Player owns the single clock/Heartbeat; the v1 functions above stay exact.
export type BurstEvent = { index: number, count: number, time: number, cycle: number }
export type TrackResult = Result & { events: { BurstEvent }, pieces: number }

type StreamState = {
	track: Schema.Stream,
	cycle: number,
	active: boolean,
	done: boolean,
	nextTime: number,
	variable: boolean,
	fixedRate: number,
	slotCycle: number?,
	slotIndex: number?,
	slotRate: number,
}

type BurstState = { track: Schema.BurstV2, index: number, cycle: number, done: boolean, nextTime: number }

export type TrackState = {
	config: Schema.ConfigV2,
	time: number,
	cursor: number,
	start: number,
	ending: number,
	rate: number,
	fraction: number,
	nextTime: number,
	finished: boolean,
	cleared: boolean,
	seed: number,
	streamState: StreamState?,
	burstStates: { BurstState },
	result: TrackResult,
	eventPool: { BurstEvent },
	killAt: number?,
	-- P499: Stream 2..8 run as their own tracks; rate is the sum, own* keep the first's state.
	extras: { TrackState }?,
	ownRate: number?,
	ownFinished: boolean?,
	ownTime: number?,
	ownNextTime: number?,
}

function Schedule.sampleValue(
	item: Schema.Value,
	seed: number,
	cycle: number,
	base: number,
	purpose: number,
	integer: boolean?,
	slot: number?
): number
	if item.kind == "Fixed" then
		return item.a
	end

	if item.kind == "Either" then
		local channel = base + 3

		return if item.pick >= 100
				or (
					item.pick > 0
					and (
							if slot
								then Schedule.sampleSlot(seed, cycle, slot, channel)
								else Schedule.sample(seed, cycle, channel)
						)
						< item.pick / 100
				)
			then item.a
			else item.b
	end

	local channel = base + purpose
	local sample = if slot
		then Schedule.sampleSlot(seed, cycle, slot, channel)
		else Schedule.sample(seed, cycle, channel)

	return item.min
		+ (if integer then math.floor(sample * (item.max - item.min + 1)) else sample * (item.max - item.min))
end

-- The event is excluded at the authored deadline. Multiplication and addition
-- of decimal times can produce differences of a few floating-point units.
function Schedule.beforeDeadline(time: number, deadline: number): boolean
	return time < deadline - math.abs(deadline) * 2 ^ -50
end

local function trackNext(state: TrackState)
	local nextEvent, alive = math.huge, false
	local stream = state.streamState
	if stream and not stream.done then
		nextEvent, alive = stream.nextTime, true
	end

	for _, burst in state.burstStates do
		if not burst.done then
			nextEvent, alive = math.min(nextEvent, burst.nextTime), true
		end
	end

	state.finished = not alive
	local cutoff = state.killAt
	state.nextTime = if cutoff
			and not state.cleared
			and not Schedule.beforeDeadline(nextEvent, cutoff)
		then cutoff
		else nextEvent
end

function Schedule.newV2(config: Schema.ConfigV2, seed: number?): TrackState
	local c = Schema.copyV2(config)
	local state: TrackState = {
		config = c,
		time = 0,
		cursor = 0,
		start = 0,
		ending = 0,
		rate = 0,
		fraction = 0,
		nextTime = math.huge,
		finished = false,
		cleared = false,
		seed = seed or 0,
		burstStates = {},
		eventPool = {},
		killAt = if c.onFinish == "Kill" then c.vanishAt else nil,
		result = {
			emit = 0,
			burstEmit = 0,
			clear = false,
			finished = false,
			transitions = 0,
			catchingUp = false,
			events = {},
			pieces = 0,
		},
	}

	local stream = c.stream
	if stream then
		local rate = stream.rate
		state.streamState = {
			track = stream,
			cycle = 0,
			active = false,
			done = false,
			nextTime = stream.start,
			variable = rate.kind ~= "Fixed",
			fixedRate = if rate.kind == "Fixed" then rate.a else 0,
			slotRate = 0,
		}
		state.start = stream.start
		state.ending = if stream.mode == "Forever" or (stream.mode == "Repeat" and stream.endless)
			then math.huge
			else if stream.mode == "Once"
				then stream.start + stream.forTime
				else stream.start + stream.times * stream.on + (stream.times - 1) * stream.pause
	end

	for i, burst in c.bursts do
		table.insert(
			state.burstStates,
			{ track = burst, index = i, cycle = 0, done = false, nextTime = burst.start }
		)

		state.ending = math.max(
			state.ending,
			if burst.mode == "Forever"
				then math.huge
				else if burst.mode == "Once"
					then burst.start
					else burst.start + (burst.times - 1) * burst.every
		)
	end

	trackNext(state)

	if c.moreStreams and #c.moreStreams > 0 then
		state.ownRate, state.ownFinished, state.ownTime, state.ownNextTime =
			state.rate, state.finished, state.time, state.nextTime

		local extras: { TrackState } = {}
		local finished = state.ownFinished == true

		for i, extra in c.moreStreams do
			local sub = Schedule.newV2({
				version = 2,
				stream = extra,
				bursts = {},
				onFinish = c.onFinish,
				vanishAt = c.vanishAt,
			}, (seed or 0) + i * 7919)
			table.insert(extras, sub)

			state.ending = math.max(state.ending, sub.ending)
			state.nextTime = math.min(state.nextTime, sub.nextTime)
			finished = finished and sub.finished
		end

		state.extras = extras
		state.finished = finished
	end

	return state
end

local function slotAt(track: Schema.Stream, time: number): (number?, number, number, number)
	local start = track.start
	if time < start then
		return nil, 0, start, start
	end

	local cycle, ending = 0, math.huge

	if track.mode == "Once" then
		ending = start + track.forTime
		if not Schedule.beforeDeadline(time, ending) then
			return nil, 0, ending, math.huge
		end
	elseif track.mode == "Repeat" then
		local period = track.on + track.pause
		cycle = math.floor((time - start) / period + 1e-9)
		if not track.endless and cycle >= track.times then
			return nil, 0, time, math.huge
		end

		local nextOn = start + (cycle + 1) * period
		start += cycle * period
		ending = if track.pause == 0 then nextOn else start + track.on
		if not Schedule.beforeDeadline(time, ending) then
			local nextStart = if track.endless or cycle + 1 < track.times then nextOn else math.huge
			return nil, 0, ending, nextStart
		end
	end

	local index = math.max(0, math.floor((time - start) / track.hold + 1e-9))
	return cycle, index, start + index * track.hold, math.min(start + (index + 1) * track.hold, ending)
end

local function slotRate(stream: StreamState, seed: number, cycle: number, index: number): number
	if stream.slotCycle ~= cycle or stream.slotIndex ~= index then
		stream.slotCycle, stream.slotIndex = cycle, index
		stream.slotRate = Schedule.sampleValue(stream.track.rate, seed, cycle, 0, 1, nil, index)
	end

	return stream.slotRate
end

local function retainExpiredEdges(state: TrackState, stream: StreamState, from: number, cutoff: number)
	-- Keep the prior carry and the partial slots at the two edges. Fully expired
	-- slots cannot be summed from their hash keys without replaying the skipped span.
	local total = state.fraction
	local track, epsilon = stream.track, stream.track.hold * 1e-9
	local cycle, index, start, ending = slotAt(track, from)
	if cycle and from > start + epsilon then
		local edge = math.min(ending, cutoff)
		total += slotRate(stream, state.seed, cycle, index) * (edge - from)
		from = edge
	end

	if from < cutoff then
		local lastCycle, lastIndex, lastStart = slotAt(track, cutoff)
		if lastCycle and cutoff > lastStart + epsilon then
			total += slotRate(stream, state.seed, lastCycle, lastIndex) * (cutoff - math.max(from, lastStart))
		end
	end

	state.fraction = total - math.floor(total)
end

local function integrateVariable(
	state: TrackState,
	stream: StreamState,
	from: number,
	finish: number,
	window: number
)
	if finish <= from then
		return
	end

	if window > from then
		local cutoff = math.min(finish, window)
		retainExpiredEdges(state, stream, from, cutoff)
		from = cutoff
	end

	local total = state.fraction

	-- The active-time calculation is independent of the burst transition budget.
	-- Each iteration advances to a live slot or On boundary, or skips the current pause.
	-- A 0.25s window intersects at most six Repeat phases and six hold boundaries.
	while from < finish do
		local cycle, index, _, ending = slotAt(stream.track, from)
		local pieceEnd = math.min(ending, finish)
		if pieceEnd <= from then
			break
		end

		if cycle then
			state.result.pieces += 1
			total += slotRate(stream, state.seed, cycle, index) * (pieceEnd - from)
		end

		from = pieceEnd
	end

	local emitted = math.floor(total + 1e-10)
	state.result.emit += emitted
	state.fraction = math.max(0, total - emitted)
end

local function integrateTrack(state: TrackState, finish: number, window: number)
	local from = state.cursor
	if finish <= from then
		return
	end

	if state.streamState and state.streamState.variable then
		state.cursor = finish
		return
	end

	if window > from then
		local oldEnd = math.min(finish, window)
		local old = state.fraction + state.rate * (oldEnd - from)
		state.fraction, from = old - math.floor(old), oldEnd
	end

	if finish > from then
		local total = state.fraction + state.rate * (finish - from)
		local emitted = math.floor(total + 1e-10)
		state.result.emit += emitted
		state.fraction = math.max(0, total - emitted)
	end

	state.cursor = finish
end

local function clearTrack(state: TrackState)
	state.cleared, state.finished, state.rate, state.nextTime = true, true, 0, math.huge
	state.time = state.killAt or state.time
	state.cursor = state.time
	state.result.clear = true
	if state.streamState then
		state.streamState.done = true
	end

	for _, burst in state.burstStates do
		burst.done = true
	end
end

local advanceOne: (TrackState, number, number?) -> TrackResult
function Schedule.advanceV2(state: TrackState, dt: number, budget: number?): TrackResult
	local extras = state.extras
	if not extras then
		return advanceOne(state, dt, budget)
	end

	state.rate, state.finished = state.ownRate or 0, state.ownFinished == true
	state.time, state.nextTime = state.ownTime or state.time, state.ownNextTime or state.nextTime
	local result = advanceOne(state, dt, budget)

	state.ownRate, state.ownFinished, state.ownTime, state.ownNextTime =
		state.rate, state.finished, state.time, state.nextTime
	local total, finished, catching = state.rate, state.finished, result.catchingUp
	local maxTime, minNext = state.time, state.nextTime

	for _, sub in extras do
		local part = advanceOne(sub, dt, budget)

		if result.clear and not sub.cleared then
			clearTrack(sub)
		end

		result.emit += part.emit
		result.transitions += part.transitions
		result.pieces += part.pieces
		result.clear = result.clear or part.clear
		total += sub.rate
		finished = finished and sub.finished

		catching = catching or part.catchingUp
		maxTime = math.max(maxTime, sub.time)
		minNext = math.min(minNext, sub.nextTime)
	end

	state.rate, state.finished, state.time, state.nextTime = total, finished, maxTime, minNext
	result.finished, result.catchingUp = finished, catching
	return result
end

function advanceOne(state: TrackState, dt: number, budget: number?): TrackResult
	assert(dt >= 0 and dt < math.huge, "Schedule delta must be finite and nonnegative.")
	local result = state.result
	result.emit, result.burstEmit, result.clear, result.transitions, result.catchingUp = 0, 0, false, 0, false
	result.pieces = 0
	table.clear(result.events)

	local cutoff = if not state.cleared then state.killAt else nil
	if state.cleared or (state.finished and not cutoff) then
		result.finished = true
		return result
	end

	local previous = state.time
	state.time += dt
	local now = state.time
	local target = if cutoff then math.min(now, cutoff) else now
	local window, limit = now - 0.25, math.clamp(math.floor(budget or 64), 0, 64)
	local stream = state.streamState
	if stream and stream.variable and not stream.done and dt > 0 then
		integrateVariable(state, stream, previous, target, window)
	end

	while result.transitions < limit and state.nextTime <= target do
		local eventTime = state.nextTime
		if cutoff and eventTime >= cutoff then
			integrateTrack(state, cutoff, window)
			clearTrack(state)
			break
		end

		integrateTrack(state, eventTime, window)
		result.transitions += 1

		if stream and not stream.done and stream.nextTime == eventTime then
			local track = stream.track

			if not stream.active then
				stream.active, state.start, state.rate = true, eventTime, stream.fixedRate
				stream.nextTime = if track.mode == "Forever"
					then math.huge
					else eventTime + (if track.mode == "Once" then track.forTime else track.on)
			else
				stream.active, state.rate = false, 0
				if track.mode == "Once" or (not track.endless and stream.cycle + 1 >= track.times) then
					stream.done = true
					stream.nextTime = math.huge
				else
					stream.cycle += 1
					stream.nextTime = track.start + stream.cycle * (track.on + track.pause)
				end
			end
		else
			for _, burst in state.burstStates do
				if burst.done or burst.nextTime ~= eventTime then
					continue
				end

				local track = burst.track

				if eventTime >= window then
					local count =
						Schedule.sampleValue(track.count, state.seed, burst.cycle, 100 * burst.index, 2, true)
					result.emit += count
					result.burstEmit += count
					local index = #result.events + 1
					local event = state.eventPool[index]
					if not event then
						event = { index = 0, count = 0, time = 0, cycle = 0 }
						state.eventPool[index] = event
					end

					event.index, event.count, event.time, event.cycle =
						burst.index, count, eventTime, burst.cycle
					result.events[index] = event
				end

				if track.mode == "Once" or (track.mode == "Repeat" and burst.cycle + 1 >= track.times) then
					burst.done = true
					burst.nextTime = math.huge
				else
					burst.cycle += 1
					burst.nextTime = track.start + burst.cycle * track.every
				end

				break
			end
		end

		trackNext(state)
	end

	if not state.cleared and state.nextTime > target and limit > 0 then
		integrateTrack(state, target, window)
	end

	-- A deadline is not postponed by an exhausted catch-up budget. Old emissions
	-- may be skipped, but the owned Clear/finish still happens at X.
	if cutoff and not state.cleared and now >= cutoff then
		clearTrack(state)
	end

	if stream and stream.variable and not state.cleared then
		local cycle, index = slotAt(stream.track, target)
		state.rate = if cycle then slotRate(stream, state.seed, cycle, index) else 0
	end

	result.finished = state.finished
	result.catchingUp = not state.cleared and state.nextTime <= target
	return result
end

-- Replace a running track's config in place. The new schedule is rebuilt from
-- the same seed and caught up to the current time without emitting, so the
-- table identity and the clock of the run survive a live edit.
function Schedule.reconfigureV2(state: TrackState, config: Schema.ConfigV2): TrackState
	local hadStream = state.streamState ~= nil
	local oldStreamActiveAtZero = state.streamState ~= nil and state.streamState.active
	local oldFraction = math.max(0, state.fraction - math.floor(state.fraction))
	local oldBursts = state.burstStates
	local oldExtras = state.extras
	local wasCleared = state.cleared
	local fresh = Schedule.newV2(config, state.seed)
	local now = state.time

	if now > 0 then
		local result = Schedule.advanceV2(fresh, now, 64)
		local guard = 0
		while result.catchingUp and guard < 1000000 do
			result = Schedule.advanceV2(fresh, 0, 64)
			guard += 1
		end
	else
		-- When reconfigured at t == 0 right after step(0) (e.g. between the two
		-- Heartbeat phases of a Life Either burst), mark already-fired t == 0
		-- bursts and active streams as consumed so they never double-fire.
		for i, burst in fresh.burstStates do
			local previousBurst = oldBursts[i]
			if
				previousBurst
				and (previousBurst.done or previousBurst.cycle > 0)
				and not burst.done
				and burst.nextTime == 0
			then
				local bTrack = burst.track
				if bTrack.mode == "Once" or (bTrack.mode == "Repeat" and burst.cycle + 1 >= bTrack.times) then
					burst.done = true
					burst.nextTime = math.huge
				else
					burst.cycle += 1
					burst.nextTime = bTrack.start + burst.cycle * bTrack.every
				end
			end
		end

		local fStream = fresh.streamState
		if
			oldStreamActiveAtZero
			and fStream
			and not fStream.done
			and not fStream.active
			and fStream.nextTime == 0
		then
			local sTrack = fStream.track
			fStream.active, fresh.start = true, 0
			fresh.rate = if fStream.variable then slotRate(fStream, fresh.seed, 0, 0) else fStream.fixedRate

			fStream.nextTime = if sTrack.mode == "Forever"
				then math.huge
				else (if sTrack.mode == "Once" then sTrack.forTime else sTrack.on)
		end

		trackNext(fresh)

		if fresh.extras then
			fresh.ownRate, fresh.ownFinished, fresh.ownTime, fresh.ownNextTime =
				fresh.rate, fresh.finished, fresh.time, fresh.nextTime
			local total, finished, minNext = fresh.rate, fresh.finished, fresh.nextTime

			for i, sub in fresh.extras do
				local prevSub = if oldExtras then oldExtras[i] else nil
				local subStream = sub.streamState
				if
					prevSub
					and prevSub.streamState
					and prevSub.streamState.active
					and subStream
					and not subStream.done
					and not subStream.active
					and subStream.nextTime == 0
				then
					local sTrack = subStream.track
					subStream.active, sub.start = true, 0
					sub.rate = if subStream.variable
						then slotRate(subStream, sub.seed, 0, 0)
						else subStream.fixedRate

					subStream.nextTime = if sTrack.mode == "Forever"
						then math.huge
						else (if sTrack.mode == "Once" then sTrack.forTime else sTrack.on)

					trackNext(sub)
				end

				total += sub.rate
				finished = finished and sub.finished
				minNext = math.min(minNext, sub.nextTime)
			end

			fresh.rate, fresh.finished, fresh.nextTime = total, finished, minNext
		end
	end

	-- Carry forward O(1) fractional emission accumulation so unrelated edits and
	-- continuous rate drags never discard partial progress via retainExpiredEdges.
	if hadStream and fresh.streamState and not fresh.streamState.done and not fresh.cleared then
		fresh.fraction = oldFraction
	end

	if oldExtras and fresh.extras then
		for i, sub in fresh.extras do
			local prevSub = oldExtras[i]
			if
				prevSub
				and prevSub.streamState
				and sub.streamState
				and not sub.streamState.done
				and not sub.cleared
			then
				sub.fraction = math.max(0, prevSub.fraction - math.floor(prevSub.fraction))
			end
		end
	end

	-- Vanish was moved to a moment that has already passed. Catching up used the
	-- clear without showing it, so leave it for the next step of the run.
	if fresh.cleared and not wasCleared then
		fresh.cleared = false

		-- The clear moved the clock back to that moment. Another edit before the
		-- next step must still start from the real time.
		fresh.time, fresh.cursor = now, now
		if fresh.extras then
			fresh.ownTime = now
		end
	end

	local result = fresh.result
	result.emit, result.burstEmit, result.clear, result.transitions, result.catchingUp = 0, 0, false, 0, false
	result.pieces = 0
	table.clear(result.events)

	local target = state :: any
	table.clear(target)

	for key, value in fresh :: any do
		target[key] = value
	end

	return state
end

return Schedule
