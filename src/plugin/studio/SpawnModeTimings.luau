--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Timings = {}
Timings.repeatMatchKey = "PFXAuthorStreamRepeatTiming"

type Fields = { [string]: number }
type Ids = { stream: string?, bursts: { string }, more: { string }? }
export type Cache = { [ParticleEmitter]: { [string]: any } }

local stream: { [string]: Fields } = {
	Once = { times = 3, on = 0.5, pause = 1 },
	Repeat = { forTime = 1 },
	Forever = { forTime = 1, times = 3, on = 0.5, pause = 1 },
}

local burst: { [string]: Fields } = { Once = { times = 3, every = 2 }, Forever = { times = 3 }, Repeat = {} }

local function visibleTrack(track: any, hidden: Fields): any
	local copy = table.clone(track)

	for field, default in hidden do
		copy[field] = default
	end

	return copy
end

function Timings.visible(config: Schema.ConfigV2): Schema.ConfigV2
	local copy = table.clone(config)
	copy.bursts = {}

	if config.stream then
		copy.stream = visibleTrack(config.stream, stream[config.stream.mode])
		local value = copy.stream
		if value then
			if value.mode ~= "Repeat" then
				value.endless = nil
			end

			if value.rate.kind == "Fixed" then
				value.hold = 0.25
			end
		end
	end

	for i, b in config.bursts do
		copy.bursts[i] = visibleTrack(b, burst[b.mode])
	end

	if config.moreStreams then
		local list: { Schema.Stream } = {}
		copy.moreStreams = list

		for i, extra in config.moreStreams do
			local value = visibleTrack(extra, stream[extra.mode])
			if value.mode ~= "Repeat" then
				value.endless = nil
			end

			if value.rate.kind == "Fixed" then
				value.hold = 0.25
			end

			list[i] = value
		end
	end

	return copy
end

function Timings.remember(cache: Cache, e: ParticleEmitter, ids: Ids, config: Schema.ConfigV2)
	local row = cache[e] or {}

	if config.stream and ids.stream then
		row[ids.stream] = config.stream
	end

	if config.moreStreams and ids.more then
		for i, extra in config.moreStreams do
			if ids.more[i] then
				row[ids.more[i]] = extra
			end
		end
	end

	for i, b in config.bursts do
		if ids.bursts[i] then
			row[ids.bursts[i]] = b
		end
	end

	cache[e] = row
end

local function restoreTrack(track: any, hidden: Fields, previous: any)
	if previous then
		for field, default in hidden do
			-- A non-default field explicitly stored by an older PFX still takes precedence.
			if track[field] == default then
				track[field] = previous[field]
			end
		end
	end
end

function Timings.restore(cache: Cache, e: ParticleEmitter, ids: Ids, config: Schema.ConfigV2)
	local row = cache[e]
	if not row then
		return
	end

	if config.stream and ids.stream then
		local previous = row[ids.stream]
		restoreTrack(config.stream, stream[config.stream.mode], previous)

		if config.stream.mode ~= "Repeat" and previous and previous.endless then
			config.stream.endless = true
		end

		if config.stream.rate.kind == "Fixed" and config.stream.hold == 0.25 and previous then
			config.stream.hold = previous.hold
		end
	end

	if config.moreStreams and ids.more then
		for i, extra in config.moreStreams do
			local previous = if ids.more[i] then row[ids.more[i]] else nil
			restoreTrack(extra, stream[extra.mode], previous)

			if extra.mode ~= "Repeat" and previous and previous.endless then
				extra.endless = true
			end

			if extra.rate.kind == "Fixed" and extra.hold == 0.25 and previous then
				extra.hold = previous.hold
			end
		end
	end

	for i, b in config.bursts do
		restoreTrack(b, burst[b.mode], row[ids.bursts[i]])
	end
end

function Timings.matchedRepeat(emitter: ParticleEmitter): Vector2?
	local value = emitter:GetAttribute(Timings.repeatMatchKey)
	if typeof(value) == "Vector2" and value.X >= 1 and value.X < math.huge then
		return value
	end

	return nil
end

return Timings
