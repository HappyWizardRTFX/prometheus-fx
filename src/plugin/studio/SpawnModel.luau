--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Format = require(script.Parent.Parent.editor.NumberFormat)
local Timing = require(script.Parent.SpawnTiming)

local Model = {}
-- Sorted engine bounds retain the authored left/right order separately.
function Model.between(left: number, right: number): Schema.Value
	return {
		kind = "Between",
		min = math.min(left, right),
		max = math.max(left, right),
		flip = if left > right then true else nil,
	}
end

function Model.valueSides(value: Schema.Value): (number, number)
	if value.kind == "Between" then
		return if value.flip then value.max else value.min, if value.flip then value.min else value.max
	end

	return value.a, if value.kind == "Either" then value.b else value.a
end

export type Card = "Stream" | "Burst" | "Both"
export type Memory = { stream: Schema.Stream?, moreStreams: { Schema.Stream }?, bursts: { Schema.BurstV2 }? }

function Model.valueCopy(value: Schema.Value): Schema.Value
	if value.kind == "Fixed" then
		return { kind = "Fixed", a = value.a }
	end

	if value.kind == "Between" then
		return { kind = "Between", min = value.min, max = value.max, flip = value.flip }
	end

	return { kind = "Either", a = value.a, b = value.b, pick = value.pick }
end

function Model.streamCopy(stream: Schema.Stream): Schema.Stream
	local copy = table.clone(stream)
	copy.rate = Model.valueCopy(stream.rate)
	return copy
end

function Model.streamsCopy(streams: { Schema.Stream }): { Schema.Stream }
	local result: { Schema.Stream } = {}

	for _, stream in streams do
		table.insert(result, Model.streamCopy(stream))
	end

	return result
end

function Model.burstsCopy(bursts: { Schema.BurstV2 }): { Schema.BurstV2 }
	local result: { Schema.BurstV2 } = {}

	for _, burst in bursts do
		local copy = table.clone(burst)
		copy.count = Model.valueCopy(burst.count)
		table.insert(result, copy)
	end

	return result
end

function Model.newStream(rate: Schema.Value?): Schema.Stream
	return {
		rate = if rate then Model.valueCopy(rate) else { kind = "Fixed", a = 10 },
		hold = 0.25,
		mode = "Forever",
		start = 0,
		forTime = 1,
		times = 3,
		on = 0.5,
		pause = 1,
	}
end

function Model.newBurst(): Schema.BurstV2
	return { count = { kind = "Fixed", a = 30 }, mode = "Once", start = 0, times = 3, every = 2 }
end

function Model.native(rate: number): Schema.ConfigV2
	return {
		version = 2,
		stream = Model.newStream({ kind = "Fixed", a = rate }),
		bursts = {},
		onFinish = "Complete",
	}
end

function Model.card(config: Schema.ConfigV2): Card?
	if config.stream then
		return if #config.bursts > 0 then "Both" else "Stream"
	end

	return if #config.bursts > 0 then "Burst" else nil
end

function Model.isNative(config: Schema.ConfigV2): boolean
	local stream = config.stream

	return stream ~= nil
		and #config.bursts == 0
		and config.moreStreams == nil
		and stream.rate.kind == "Fixed"
		and stream.mode == "Forever"
		and stream.start == 0
		and config.lifeEither == nil
		and config.vanishAt == nil
end

function Model.isNativeSource(emitter: ParticleEmitter): boolean
	if not Schema.hasV2(emitter) and emitter:GetAttribute("RTFXSpawn") == nil then
		return true
	end

	local config = Schema.readV2(emitter)
	return config ~= nil and Model.isNative(config)
end

function Model.firstValue(value: Schema.Value): number
	local left = Model.valueSides(value)
	return left
end

function Model.cycleValue(value: Schema.Value, integer: boolean?): Schema.Value
	local function number(n: number): number
		return if integer then math.round(n) else n
	end

	if value.kind == "Fixed" then
		return { kind = "Between", min = number(value.a), max = number(value.a) }
	end

	if value.kind == "Between" then
		local left, right = Model.valueSides(value)
		return { kind = "Either", a = number(left), b = number(right), pick = 50 }
	end

	return { kind = "Fixed", a = number(value.a) }
end

function Model.valueText(value: Schema.Value): string
	if value.kind == "Fixed" then
		return Format.short(value.a)
	end

	if value.kind == "Between" then
		local left, right = Model.valueSides(value)
		return Format.short(left) .. "-" .. Format.short(right)
	end

	return Format.short(value.a) .. " or " .. Format.short(value.b)
end

function Model.summary(track: Schema.Stream | Schema.BurstV2): string
	local raw = track :: any
	local text: string

	if raw.rate then
		text = Model.valueText(raw.rate)
			.. "/s, "
			.. (
				if track.mode == "Forever"
					then "forever"
					else if track.mode == "Once"
						then "once, " .. Format.short(raw.forTime) .. " s"
						else "repeat " .. (if raw.endless
							then "forever, "
							else tostring(track.times) .. " times, ") .. Format.short(raw.on) .. " s on, " .. Format.short(
							raw.pause
						) .. " s off"
			)
	elseif track.mode == "Once" then
		return Model.valueText(raw.count)
			.. ", once, "
			.. (if track.start == 0 then "now" else "after " .. Format.short(track.start) .. " s")
	else
		text = Model.valueText(raw.count)
			.. ", "
			.. (if track.mode == "Forever" then "forever" else tostring(track.times) .. " times")
			.. ", every "
			.. Format.short(raw.every)
			.. " s"
	end

	return text .. (if track.start > 0 then ", after " .. Format.short(track.start) .. " s" else "")
end

function Model.chooseCard(
	config: Schema.ConfigV2,
	card: Card,
	remembered: Memory,
	fallbackRate: number?
): (Schema.ConfigV2, Memory)
	local c = Schema.copyV2(config)
	local memory: Memory = {
		stream = if remembered.stream then Model.streamCopy(remembered.stream) else nil,
		moreStreams = if remembered.moreStreams then Model.streamsCopy(remembered.moreStreams) else nil,
		bursts = if remembered.bursts then Model.burstsCopy(remembered.bursts) else nil,
	}

	if card == "Stream" then
		if #c.bursts > 0 then
			memory.bursts = Model.burstsCopy(c.bursts)
			c.bursts = {}
		end
	elseif card == "Burst" and c.stream then
		memory.stream = Model.streamCopy(c.stream)
		memory.moreStreams = if c.moreStreams and #c.moreStreams > 0
			then Model.streamsCopy(c.moreStreams)
			else nil

		c.stream = nil
		c.moreStreams = nil
	end

	if card ~= "Burst" and not c.stream then
		c.stream = if memory.stream
			then Model.streamCopy(memory.stream)
			else Model.newStream({
				kind = "Fixed",
				a = if fallbackRate and fallbackRate > 0 then fallbackRate else 10,
			})

		if memory.moreStreams and #memory.moreStreams > 0 then
			c.moreStreams = Model.streamsCopy(memory.moreStreams)
		end
	end

	if card ~= "Stream" and #c.bursts == 0 then
		c.bursts = if memory.bursts and #memory.bursts > 0
			then Model.burstsCopy(memory.bursts)
			else { Model.newBurst() }
	end

	return c, memory
end

-- P499: "stream" is Stream 1; "stream2".."stream8" address config.moreStreams.
function Model.streamNumber(track: any): number?
	if track == "stream" then
		return 1
	end

	if type(track) == "string" then
		local n = tonumber(string.match(track, "^stream(%d)$"))
		if n and n >= 2 and n <= Schema.maxStreams then
			return n
		end
	end

	return nil
end

function Model.isStream(track: any): boolean
	return Model.streamNumber(track) ~= nil
end

function Model.streamAt(config: Schema.ConfigV2?, track: any): Schema.Stream?
	local n = Model.streamNumber(track)
	if not config or not n then
		return nil
	end

	if n == 1 then
		return config.stream
	end

	return if config.moreStreams then config.moreStreams[n - 1] else nil
end

function Model.streamCount(config: Schema.ConfigV2?): number
	if not config or not config.stream then
		return 0
	end

	return 1 + (if config.moreStreams then #config.moreStreams else 0)
end

function Model.withoutMuted(
	config: Schema.ConfigV2,
	mute: { stream: boolean, bursts: { [number]: boolean } }
): Schema.ConfigV2
	local c = Schema.copyV2(config)

	if mute.stream then
		c.stream = nil
	end

	local bursts: { Schema.BurstV2 } = {}
	for i, burst in c.bursts do
		if not mute.bursts[i] then
			table.insert(bursts, burst)
		end
	end

	c.bursts = bursts
	return c
end

function Model.effectLength(config: Schema.ConfigV2, life: Schema.Range): Timing.TrackResult
	return Timing.calculateV2(config, life)
end

function Model.memory()
	local store: { [Instance]: Memory } = setmetatable({}, { __mode = "k" }) :: any

	return {
		get = function(emitter: Instance): Memory
			return store[emitter] or {}
		end,

		set = function(emitter: Instance, value: Memory)
			store[emitter] = value
		end,

		clear = function()
			table.clear(store)
		end,
	}
end

return Model
