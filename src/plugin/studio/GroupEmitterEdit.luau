--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Spawn = require(script.Parent.SpawnModel)

local Edit = {}

export type Intent = {
	kind: "Card"
		| "Stream"
		| "AddStream"
		| "DeleteStream"
		| "Burst"
		| "AddBurst"
		| "DeleteBurst"
		| "Life"
		| "AutoPlay"
		| "WhenDone"
		| "Vanish",
	field: string?,
	index: number?,
	matchStarred: boolean?,
}

local function fillStreams(target: Schema.ConfigV2, source: Schema.ConfigV2, count: number)
	if not target.stream then
		local primary = assert(source.stream, "Missing starred Stream")
		target.stream = Spawn.streamCopy(primary)
	end

	if count <= 1 then
		return
	end

	local more = target.moreStreams or {}
	local sourceMore = assert(source.moreStreams, "Missing starred extra Streams")

	for i = #more + 1, count - 1 do
		local authored = assert(sourceMore[i], "Missing starred Stream")
		more[i] = Spawn.streamCopy(authored)
	end

	target.moreStreams = if #more > 0 then more else nil
end

local function fillBursts(target: Schema.ConfigV2, source: Schema.ConfigV2, count: number)
	for i = #target.bursts + 1, count do
		local authored = assert(source.bursts[i], "Missing starred Burst")
		target.bursts[i] = table.clone(authored)
		target.bursts[i].count = table.clone(authored.count)
	end
end

local function matchMode(target: Schema.ConfigV2, source: Schema.ConfigV2)
	local stream = source.stream
	if not stream then
		target.stream = nil
		target.moreStreams = nil
	elseif not target.stream then
		target.stream = Spawn.streamCopy(stream)
	end

	if #source.bursts == 0 then
		table.clear(target.bursts)
	elseif #target.bursts == 0 then
		fillBursts(target, source, 1)
	end
end

type Work = {
	-- A copy of the schedule that is being edited.
	config: Schema.ConfigV2,
	-- A copy of the starred schedule, from which values are taken.
	source: Schema.ConfigV2,
	intent: Intent,
	differentMode: boolean,
}

local function editFirstStream(edit: Work)
	local config, source, intent = edit.config, edit.source, edit.intent
	local missing = config.stream == nil
	local preserveMode = intent.matchStarred
		and not missing
		and (intent.field == "hold" or intent.field == "times")
	if not preserveMode then
		matchMode(config, source)
	end

	if (edit.differentMode and not preserveMode) or missing or not intent.field then
		config.stream = source.stream
	else
		local track, nextTrack = config.stream :: any, source.stream :: any
		local property = intent.field
		track[property] = nextTrack[property]

		if property == "times" then
			track.endless = nextTrack.endless
		end
	end
end

local function editExtraStream(edit: Work, streamIndex: number)
	local config, source, intent = edit.config, edit.source, edit.intent
	local existing = config.stream ~= nil
		and config.moreStreams ~= nil
		and config.moreStreams[streamIndex - 1] ~= nil

	local preserveMode = intent.matchStarred
		and existing
		and (intent.field == "hold" or intent.field == "times")
	if not preserveMode then
		matchMode(config, source)
	end

	fillStreams(config, source, streamIndex)
	local more = assert(config.moreStreams, "Missing extra Streams")
	local sourceMore = assert(source.moreStreams, "Missing starred extra Streams")
	local nextStream = assert(sourceMore[streamIndex - 1], "Missing starred Stream")

	if (edit.differentMode and not preserveMode) or not existing or not intent.field then
		more[streamIndex - 1] = Spawn.streamCopy(nextStream)
	else
		local track, nextTrack = more[streamIndex - 1] :: any, nextStream :: any
		local property = intent.field
		track[property] = nextTrack[property]

		if property == "times" then
			track.endless = nextTrack.endless
		end
	end
end

local function addStream(edit: Work): (Schema.ConfigV2?, string?, number?)
	local config, source = edit.config, edit.source
	local index = assert(edit.intent.index, "Missing new Stream index")

	if Spawn.streamCount(config) >= Schema.maxStreams then
		return nil, "Eight streams maximum."
	end

	local sourceStream = if index == 1
		then source.stream
		elseif source.moreStreams then source.moreStreams[index - 1]
		else nil

	local authored = if sourceStream
		then Spawn.streamCopy(sourceStream)
		else Spawn.newStream({ kind = "Fixed", a = 10 })

	if not config.stream then
		config.stream = authored
		return config, nil, 1
	end

	local more = config.moreStreams or {}
	table.insert(more, authored)
	config.moreStreams = more

	return config, nil, #more + 1
end

local function deleteStream(edit: Work): (Schema.ConfigV2?, string?, number?)
	local config = edit.config
	local index = assert(edit.intent.index, "Missing removed Stream index")
	if index == 1 then
		if not config.stream then
			return config, nil, nil
		end

		if config.moreStreams and #config.moreStreams > 0 then
			config.stream = table.remove(config.moreStreams, 1)
			if #config.moreStreams == 0 then
				config.moreStreams = nil
			end
		else
			config.stream = nil
		end

		return config, nil, 1
	end

	if not config.moreStreams or not config.moreStreams[index - 1] then
		return config, nil, nil
	end

	table.remove(config.moreStreams, index - 1)

	if #config.moreStreams == 0 then
		config.moreStreams = nil
	end

	return config, nil, index
end

local function editBurst(edit: Work): (Schema.ConfigV2?, string?, number?)
	local config, source = edit.config, edit.source
	local index = assert(edit.intent.index, "Missing Burst index")
	local existing = config.bursts[index] ~= nil
	matchMode(config, source)
	fillBursts(config, source, index)

	if edit.differentMode or not existing or not edit.intent.field then
		config.bursts[index] = assert(source.bursts[index], "Missing starred Burst")
	else
		local track, nextTrack = config.bursts[index] :: any, source.bursts[index] :: any
		track[edit.intent.field] = nextTrack[edit.intent.field]
	end

	return config, nil, nil
end

local function addBurst(edit: Work): (Schema.ConfigV2?, string?, number?)
	local config, source = edit.config, edit.source
	local index = assert(edit.intent.index, "Missing new Burst index")
	local authored = source.bursts[index] or Spawn.newBurst()

	if #config.bursts >= 8 then
		return nil, "Eight bursts maximum."
	end

	table.insert(config.bursts, authored)
	return config, nil, #config.bursts
end

local function deleteBurst(edit: Work): (Schema.ConfigV2?, string?, number?)
	local config = edit.config
	local index = assert(edit.intent.index, "Missing removed Burst index")
	if not config.bursts[index] then
		return config, nil, nil
	end

	table.remove(config.bursts, index)
	return config, nil, index
end

local function takeFinish(edit: Work): (Schema.ConfigV2?, string?, number?)
	local config, source = edit.config, edit.source
	config.onFinish, config.vanishAt = source.onFinish, source.vanishAt
	return config, nil, nil
end

-- Each handler returns the edited schedule, a problem, and the index that changed.
local handlers: { [string]: (edit: Work) -> (Schema.ConfigV2?, string?, number?) } = {
	Card = function(edit)
		matchMode(edit.config, edit.source)
		return edit.config, nil, nil
	end,
	Stream = function(edit)
		local streamIndex = edit.intent.index or 1
		if streamIndex <= 1 then
			editFirstStream(edit)
		else
			editExtraStream(edit, streamIndex)
		end

		return edit.config, nil, nil
	end,
	AddStream = addStream,
	DeleteStream = deleteStream,
	Burst = editBurst,
	AddBurst = addBurst,
	DeleteBurst = deleteBurst,
	Life = function(edit)
		edit.config.lifeEither = edit.source.lifeEither
		return edit.config, nil, nil
	end,
	Vanish = takeFinish,
	WhenDone = function(edit)
		if edit.config.onFinish ~= edit.source.onFinish then
			return takeFinish(edit)
		end

		return edit.config, nil, nil
	end,
}

function Edit.apply(
	before: Schema.ConfigV2,
	starred: Schema.ConfigV2,
	intent: Intent
): (Schema.ConfigV2?, string?, number?)
	local edit: Work = {
		config = Schema.copyV2(before),
		source = Schema.copyV2(starred),
		intent = intent,
		differentMode = Spawn.card(before) ~= Spawn.card(starred),
	}

	local handler = handlers[intent.kind]
	if not handler then
		return edit.config, nil, nil
	end

	return handler(edit)
end

local function number(value: number): string
	return string.format("%.12g", value)
end

local function valueText(value: Schema.Value): string
	if value.kind == "Fixed" then
		return number(value.a)
	elseif value.kind == "Between" then
		return if value.flip
			then number(value.max) .. "–" .. number(value.min)
			else number(value.min) .. "–" .. number(value.max)
	end

	return ("%s or %s (%g%%)"):format(number(value.a), number(value.b), value.pick)
end

function Edit.details(
	config: Schema.ConfigV2,
	life: Schema.Value,
	autoPlay: boolean,
	repeatTiming: Vector2?
): { [string]: string }
	local lifetime = config.lifeEither
	local details = {
		Mode = Spawn.card(config) or "No tracks",
		Life = valueText(
			if lifetime
				then { kind = "Either", a = lifetime.a, b = lifetime.b, pick = lifetime.pick }
				else life
		),
		AutoPlay = if autoPlay then "Automatically" else "From my code",
		WhenDone = if config.onFinish == "Kill" then "Vanish" else "Let particles finish",
		Vanish = if config.vanishAt then number(config.vanishAt) else "Automatic",
	}

	local stream = config.stream
	if stream then
		details["Stream.value"] = valueText(stream.rate)

		if stream.rate.kind ~= "Fixed" then
			details["Stream.hold"] = number(stream.hold)
		end

		details["Stream.mode"] = stream.mode
		details["Stream.start"] = number(stream.start)
		details["Stream.forTime"] = number(stream.forTime)

		details["Stream.times"] = if stream.mode ~= "Repeat" and repeatTiming
			then (if repeatTiming.Y == 1 then "Forever" else number(repeatTiming.X))
			else (if stream.endless then "Forever" else number(stream.times))

		details["Stream.on"] = number(stream.on)
		details["Stream.pause"] = number(stream.pause)
	end

	if config.moreStreams then
		for i, extra in config.moreStreams do
			local key = "Stream" .. tostring(i + 1) .. "."
			details[key .. "value"] = valueText(extra.rate)

			if extra.rate.kind ~= "Fixed" then
				details[key .. "hold"] = number(extra.hold)
			end

			details[key .. "mode"] = extra.mode
			details[key .. "start"] = number(extra.start)
			details[key .. "forTime"] = number(extra.forTime)
			details[key .. "times"] = if extra.endless then "Forever" else number(extra.times)
			details[key .. "on"] = number(extra.on)
			details[key .. "pause"] = number(extra.pause)
		end
	end

	for index, burst in config.bursts do
		local key = "Burst" .. tostring(index) .. "."
		details[key .. "value"] = valueText(burst.count)
		details[key .. "mode"] = burst.mode

		details[key .. "start"], details[key .. "times"], details[key .. "every"] =
			number(burst.start), number(burst.times), number(burst.every)
	end

	return details
end

return Edit
