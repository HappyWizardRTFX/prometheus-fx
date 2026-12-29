--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)
local beforeDeadline = require(script.Parent.Parent.Runtime.Schedule).beforeDeadline

local Timing = {}

export type Result = {
	scheduleMin: number,
	scheduleMax: number,
	lastEmission: number?,
	visibleEnd: number?,
	estimated: boolean,
	canEmit: boolean,
	repeatingEmission: boolean,
	infiniteSchedule: boolean,
	handleEndUpper: number,
}

-- Display bounds only. Player/Replay continue to use their actual handles.
-- Ranges/chance/native stream timing produce an upper estimate, not a promise
-- that every run emits a particle at the indicated last instant.
function Timing.calculate(config: Schema.Config, lifetime: Schema.Range): Result
	local infinite = config.loop == "Infinite"
	local count = if config.loop == "Once" then 1 else config.loopCount
	local scheduleMin = if infinite then math.huge else config.delay.min + count * config.duration.min
	local scheduleMax = if infinite then math.huge else config.delay.max + count * config.duration.max

	local estimated = config.delay.min ~= config.delay.max
		or config.duration.min ~= config.duration.max
		or lifetime.min ~= lifetime.max

	local last: number? = nil
	local repeating = false

	if config.rate.max > 0 then
		last = scheduleMax
		repeating, estimated = true, true
	end

	for _, burst in config.bursts do
		if burst.count.max <= 0 or burst.chance <= 0 or burst.time >= config.duration.max then
			continue
		end

		local event: number

		if burst.firstLoop then
			event = config.delay.max + burst.time
		elseif infinite then
			event = math.huge
			repeating = true
		else
			event = config.delay.max + (count - 1) * config.duration.max + burst.time
			repeating = repeating or count > 1
		end

		last = if last then math.max(last, event) else event

		if burst.chance < 1 or burst.count.min == 0 or burst.time >= config.duration.min then
			estimated = true
		end
	end

	local visible = if last then last + lifetime.max else nil
	if visible and config.onFinish == "Kill" and not infinite then
		visible = math.min(visible, scheduleMax)
	end

	return {
		scheduleMin = scheduleMin,
		scheduleMax = scheduleMax,
		lastEmission = last,
		visibleEnd = visible,
		estimated = estimated,
		canEmit = last ~= nil,
		repeatingEmission = repeating,
		infiniteSchedule = infinite,
		handleEndUpper = if config.onFinish == "Kill" then scheduleMax else scheduleMax + lifetime.max,
	}
end

function Timing.label(result: Result): string
	if not result.canEmit then
		return "No emission"
	end

	if result.visibleEnd == math.huge then
		return "Effect length: infinite"
	end

	return string.format(
		"Effect length %s %.4g s",
		if result.estimated then "~" else "=",
		result.visibleEnd :: number
	)
end

export type TrackResult = Result & {
	streamEnd: number,
	lastBurstFire: number?,
	naturalVisibleEnd: number?,
	lifeMin: number,
	lifeMax: number,
	hasForever: boolean,
	defaultVanishAt: number,
	vanishLimited: boolean,
}

function Timing.eitherBounds(value: Schema.LifeEither): (number, number)
	if value.pick <= 0 then
		return value.b, value.b
	elseif value.pick >= 100 then
		return value.a, value.a
	end

	return math.min(value.a, value.b), math.max(value.a, value.b)
end

local function bounds(value: Schema.Value): (number, number)
	if value.kind == "Fixed" then
		return value.a, value.a
	end

	if value.kind == "Between" then
		return value.min, value.max
	end

	return Timing.eitherBounds(value)
end

function Timing.reachableBursts(burst: Schema.BurstV2, cutoff: number?): number
	local count = if burst.mode == "Once" then 1 elseif burst.mode == "Repeat" then burst.times else math.huge

	if not cutoff then
		return count
	end

	if not beforeDeadline(burst.start, cutoff) then
		return 0
	end

	if count == 1 then
		return 1
	end

	local last = math.min(count - 1, math.floor((cutoff - burst.start) / burst.every))
	if not beforeDeadline(burst.start + last * burst.every, cutoff) then
		last -= 1
	end

	return last + 1
end

function Timing.firstV2(config: Schema.ConfigV2): number
	local first = math.huge
	local cutoff = if config.onFinish == "Kill" then config.vanishAt else nil
	local function include(start: number, value: Schema.Value)
		local _, maximum = bounds(value)
		if maximum > 0 and (not cutoff or beforeDeadline(start, cutoff)) then
			first = math.min(first, start)
		end
	end

	if config.stream then
		include(config.stream.start, config.stream.rate)
	end

	local extras: { Schema.Stream } = config.moreStreams or {}
	for _, extra in extras do
		include(extra.start, extra.rate)
	end

	for _, burst in config.bursts do
		include(burst.start, burst.count)
	end

	return if first < math.huge then first else 0
end

function Timing.calculateV2(config: Schema.ConfigV2, lifetime: Schema.Range): TrackResult
	local lifeMin, lifeMax = lifetime.min, lifetime.max

	if config.lifeEither then
		lifeMin, lifeMax = bounds({
			kind = "Either",
			a = config.lifeEither.a,
			b = config.lifeEither.b,
			pick = config.lifeEither.pick,
		})
	end

	local finish, streamEnd, lastBurst = 0, 0, nil :: number?
	local last, naturalLast = nil :: number?, nil :: number?
	local estimated, repeating, forever = lifeMin ~= lifeMax, false, false
	local cutoff = if config.onFinish == "Kill" then config.vanishAt else nil

	-- P499: every stream (1..8) extends the schedule; the latest one decides.
	local streams: { Schema.Stream } = {}

	if config.stream then
		table.insert(streams, config.stream)
	end

	local extras: { Schema.Stream } = config.moreStreams or {}
	for _, extra in extras do
		table.insert(streams, extra)
	end

	for _, stream in streams do
		local endless = stream.mode == "Forever" or (stream.mode == "Repeat" and stream.endless == true)
		forever = forever or endless

		local ending = if endless
			then math.huge
			else if stream.mode == "Once"
				then stream.start + stream.forTime
				else stream.start + stream.times * stream.on + (stream.times - 1) * stream.pause
		streamEnd = math.max(streamEnd, ending)

		finish = math.max(finish, ending)
		local _, maximum = bounds(stream.rate)
		if maximum > 0 then
			naturalLast = if naturalLast then math.max(naturalLast, ending) else ending
			repeating, estimated = true, true

			if not cutoff or beforeDeadline(stream.start, cutoff) then
				local reach = if cutoff then math.min(ending, cutoff) else ending
				last = if last then math.max(last, reach) else reach
			end
		end
	end

	for _, burst in config.bursts do
		local ending = if burst.mode == "Forever"
			then math.huge
			else if burst.mode == "Once"
				then burst.start
				else burst.start + (burst.times - 1) * burst.every
		finish = math.max(finish, ending)

		lastBurst = if lastBurst then math.max(lastBurst, ending) else ending
		forever = forever or burst.mode == "Forever"
		local minimum, maximum = bounds(burst.count)
		if maximum <= 0 then
			continue
		end

		naturalLast = if naturalLast then math.max(naturalLast, ending) else ending
		estimated = estimated or minimum == 0
		repeating = repeating or burst.mode ~= "Once"

		local reachable = Timing.reachableBursts(burst, cutoff)
		if reachable == 0 then
			continue
		end

		local actual = if reachable == math.huge
			then math.huge
			else burst.start + (reachable - 1) * burst.every
		last = if last then math.max(last, actual) else actual
	end

	local naturalVisible = if naturalLast then naturalLast + lifeMax else nil
	local visible = if cutoff then cutoff else if last then last + lifeMax else nil
	local requested = math.max(streamEnd, if lastBurst then lastBurst + lifeMin / 2 else 0, 0.05)

	return {
		scheduleMin = finish,
		scheduleMax = finish,
		lastEmission = last,
		visibleEnd = visible,
		estimated = if cutoff then false else estimated,
		canEmit = last ~= nil,
		repeatingEmission = repeating,
		infiniteSchedule = finish == math.huge,
		handleEndUpper = if cutoff then cutoff else math.max(finish, visible or 0),
		streamEnd = streamEnd,
		lastBurstFire = lastBurst,
		naturalVisibleEnd = naturalVisible,
		lifeMin = lifeMin,
		lifeMax = lifeMax,
		hasForever = forever,
		defaultVanishAt = math.min(requested, 3600),
		vanishLimited = requested > 3600,
	}
end

return Timing
