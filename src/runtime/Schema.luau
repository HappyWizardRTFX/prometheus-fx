--!strict
local ScheduleText = require(script.Parent.ScheduleText)

local Schema = {
	version = 2,
	legacyVersion = 1,
	tag = "PFXAutoPlay",
	legacyTag = "RTFXAutoPlay",
	currentTag = "PFXAutoPlay",
	burstTag = "PFXBurst",
	durationTag = "PFXTimedStream",
	scheduleKey = "PFXSchedule",
}

-- Physical lifetime behavior is not observable through the engine test API.
-- R-279 enables production Either; T1/T2 remain separate user acceptance.
Schema.features = table.freeze({ lifeEitherBurst = true, lifeEitherStream = true })

function Schema.isPartContainer(instance: Instance): boolean
	return instance:IsA("BasePart") and not instance:IsA("Terrain")
end

export type Range = { min: number, max: number }
export type Burst = { time: number, count: Range, chance: number, firstLoop: boolean }

export type Config = {
	version: number,
	rate: Range,
	loop: string,
	loopCount: number,
	duration: Range,
	delay: Range,
	onFinish: string,
	bursts: { Burst },
}

export type Value =
	{ kind: "Fixed", a: number }
	| { kind: "Between", min: number, max: number, flip: boolean? }
	| { kind: "Either", a: number, b: number, pick: number }

export type Stream = {
	rate: Value,
	hold: number,
	mode: string,
	forTime: number,
	times: number,
	endless: boolean?,
	on: number,
	pause: number,
	start: number,
}

export type BurstV2 = { count: Value, mode: string, times: number, every: number, start: number }
export type LifeEither = { a: number, b: number, pick: number }

export type ConfigV2 = {
	version: number,
	stream: Stream?,
	-- P499: Stream 2..8 play beside the first stream; their rates add up.
	moreStreams: { Stream }?,
	bursts: { BurstV2 },
	lifeEither: LifeEither?,
	onFinish: string,
	vanishAt: number?,
}

export type Issue = { field: string, message: string, code: string?, approximate: boolean? }

local fields = {
	"RTFXSpawn",
	"RTFXRate",
	"RTFXLoop",
	"RTFXLoopCount",
	"RTFXLoopDuration",
	"RTFXStartDelay",
	"RTFXOnFinish",
	"RTFXBurstCount",
}

for i = 1, 8 do
	for _, suffix in { "Time", "Count", "Chance", "FirstLoop" } do
		table.insert(fields, "RTFXBurst" .. i .. suffix)
	end
end

Schema.legacyKeys = table.freeze(table.clone(fields))

local v2Fields = {
	"PFXSpawn",
	"PFXStream",
	"PFXRate",
	"PFXRateEither",
	"PFXRateMode",
	"PFXRateFlip",
	"PFXRateHold",
	"PFXStreamMode",
	"PFXStreamFor",
	"PFXStreamTimes",
	"PFXStreamEndless",
	"PFXStreamOn",
	"PFXStreamPause",
	"PFXStreamStart",
	"PFXLifeEither",
	"PFXBurstCount",
	"PFXOnFinish",
	"PFXVanishAt",
}

for i = 1, 8 do
	for _, suffix in { "Count", "CountMode", "CountFlip", "Either", "Mode", "Times", "Every", "Start" } do
		table.insert(v2Fields, "PFXBurst" .. i .. suffix)
	end
end

Schema.maxStreams = 8
table.insert(v2Fields, "PFXStreamExtra")

for i = 2, Schema.maxStreams do
	for _, suffix in
		{
			"Rate",
			"RateMode",
			"RateFlip",
			"RateEither",
			"Hold",
			"Mode",
			"For",
			"Times",
			"Endless",
			"On",
			"Pause",
			"Start",
		}
	do
		table.insert(v2Fields, "PFXStream" .. i .. suffix)
	end
end

Schema.v2Keys = table.freeze(v2Fields)

for _, name in v2Fields do
	table.insert(fields, name)
end

table.insert(fields, Schema.scheduleKey)
Schema.keys = table.freeze(fields)
local owned: { [string]: boolean } = {}

for _, name in fields do
	owned[name] = true
end

function Schema.isRuntimeKey(name: string): boolean
	return owned[name] == true
end

function Schema.isScheduleAttribute(name: string): boolean
	return Schema.isRuntimeKey(name) or name == "EmitCount" or name == "EmitDelay" or name == "EmitDuration"
end

local v2Owned: { [string]: boolean } = {}

for _, name in v2Fields do
	v2Owned[name] = true
end

function Schema.hasV2(instance: Instance): boolean
	if
		instance:HasTag(Schema.burstTag)
		or instance:HasTag(Schema.durationTag)
		or instance:GetAttribute(Schema.scheduleKey) ~= nil
	then
		return true
	end

	-- One native snapshot avoids dozens of cross-engine calls for the common
	-- plain emitter. Presence, including false/zero, retains the same semantics.
	for name in instance:GetAttributes() do
		if v2Owned[name] then
			return true
		end
	end

	return false
end

local function issue(issues: { Issue }, field: string, message: string)
	table.insert(issues, { field = field, message = message })
end

local function number(
	value: any,
	fallback: number,
	low: number,
	high: number,
	field: string,
	issues: { Issue },
	integer: boolean?
): number
	if value == nil then
		return fallback
	end

	if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
		issue(issues, field, field .. " must be a finite number; using its default.")
		return fallback
	end

	local result = math.clamp(if integer then math.round(value) else value, low, high)
	if result ~= value then
		issue(issues, field, field .. " was limited to its supported range.")
	end

	return result
end

local function range(
	value: any,
	fallback: number,
	low: number,
	high: number,
	field: string,
	issues: { Issue },
	integer: boolean?
): Range
	local a, b: any = nil, nil

	if typeof(value) == "NumberRange" then
		a, b = value.Min, value.Max
	elseif type(value) == "table" then
		a, b = value.min, value.max
	elseif type(value) == "number" then
		a, b = value, value
	elseif value ~= nil then
		issue(issues, field, field .. " must be a number range; using its default.")
	end

	a = number(a, fallback, low, high, field, issues, integer)
	b = number(b, fallback, low, high, field, issues, integer)
	if a > b then
		a, b = b, a
		issue(issues, field, "Min and Max were swapped.")
	end

	-- Canonicalize to the precision used by saved NumberRange attributes.
	local native = NumberRange.new(a, b)
	return { min = native.Min, max = native.Max }
end

local function choice(
	value: any,
	fallback: string,
	choices: { [string]: boolean },
	field: string,
	issues: { Issue }
): string
	if value == nil then
		return fallback
	end

	if type(value) == "string" and choices[value] then
		return value
	end

	issue(issues, field, field .. " has an unsupported value; using " .. fallback .. ".")
	return fallback
end

function Schema.validate(raw: any): (Config?, { Issue })
	local issues: { Issue } = {}

	if type(raw) ~= "table" then
		return nil, { { field = "Config", message = "Spawn settings must be a table." } }
	end

	if raw.version ~= nil and raw.version ~= Schema.legacyVersion then
		return nil, { { field = "Version", message = "Unsupported spawn data version; original preserved." } }
	end

	local config: Config = {
		version = 1,
		rate = range(raw.rate, 0, 0, 400, "Rate", issues),
		loop = choice(
			raw.loop,
			"Infinite",
			{ Once = true, Multiple = true, Infinite = true },
			"Loop",
			issues
		),
		loopCount = number(raw.loopCount, 3, 1, 10000, "Loop count", issues, true),
		duration = range(raw.duration, 1, 0.05, 3600, "Loop duration", issues),
		delay = range(raw.delay, 0, 0, 3600, "Start delay", issues),
		onFinish = choice(raw.onFinish, "Complete", { Complete = true, Kill = true }, "On finish", issues),
		bursts = {},
	}

	local bursts = if type(raw.bursts) == "table" then raw.bursts else {}
	if raw.bursts ~= nil and type(raw.bursts) ~= "table" then
		issue(issues, "Bursts", "Bursts must be a list.")
	end

	if #bursts > 8 then
		issue(issues, "Bursts", "Only eight bursts are supported.")
	end

	for i = 1, math.min(8, #bursts) do
		local b = if type(bursts[i]) == "table" then bursts[i] else {}
		local label = "Burst " .. i
		local firstLoop = b.firstLoop == true
		if b.firstLoop ~= nil and type(b.firstLoop) ~= "boolean" then
			issue(issues, label, label .. " First loop only must be boolean.")
		end

		local burst: Burst = {
			time = number(b.time, 0, 0, 3600, label .. " time", issues),
			count = range(b.count, 10, 0, 1000, label .. " count", issues, true),
			chance = number(b.chance, 1, 0, 1, label .. " chance", issues),
			firstLoop = firstLoop,
		}
		table.insert(config.bursts, burst)

		if burst.time >= config.duration.max then
			issue(issues, label, label .. " is at or after the loop duration; it never fires.")
		elseif burst.time >= config.duration.min then
			issue(issues, label, label .. " fires only in longer loops.")
		end
	end

	return config, issues
end

function Schema.copy(config: Config): Config
	return assert((Schema.validate(config)), "Spawn configuration is not supported.")
end

function Schema.read(instance: Instance): (Config?, { Issue })
	local version = instance:GetAttribute("RTFXSpawn")
	if version == nil then
		return nil, {}
	end

	local raw: any = {
		version = version,
		rate = instance:GetAttribute("RTFXRate"),
		loop = instance:GetAttribute("RTFXLoop"),
		loopCount = instance:GetAttribute("RTFXLoopCount"),
		duration = instance:GetAttribute("RTFXLoopDuration"),
		delay = instance:GetAttribute("RTFXStartDelay"),
		onFinish = instance:GetAttribute("RTFXOnFinish"),
		bursts = {},
	}

	local count = instance:GetAttribute("RTFXBurstCount")
	local missing: { Issue } = {}

	if count == nil then
		count = 0

		for i = 1, 8 do
			if
				instance:GetAttribute("RTFXBurst" .. i .. "Time") ~= nil
				or instance:GetAttribute("RTFXBurst" .. i .. "Count") ~= nil
			then
				count = i
			end
		end

		if count > 0 then
			issue(
				missing,
				"Bursts",
				"Legacy burst list has no explicit count; original preserved until editing."
			)
		end
	end

	local n = number(count, 0, 0, 8, "Burst count", missing, true)
	for i = 1, n do
		local prefix = "RTFXBurst" .. i
		local time, amount = instance:GetAttribute(prefix .. "Time"), instance:GetAttribute(prefix .. "Count")
		local broken = time == nil or amount == nil
		if broken then
			issue(
				missing,
				"Burst " .. i,
				"Incomplete burst " .. i .. " is disabled; later bursts are preserved."
			)
		end

		raw.bursts[i] = {
			time = time or 0,
			count = if broken then 0 else amount,
			chance = instance:GetAttribute(prefix .. "Chance"),
			firstLoop = instance:GetAttribute(prefix .. "FirstLoop"),
		}
	end

	local config, issues = Schema.validate(raw)

	for _, entry in missing do
		table.insert(issues, entry)
	end

	return config, issues
end

function Schema.attributes(config: Config): { [string]: any }
	local attributes: { [string]: any } = {
		RTFXSpawn = 1,
		RTFXRate = NumberRange.new(config.rate.min, config.rate.max),
		RTFXLoop = config.loop,
		RTFXLoopCount = config.loopCount,
		RTFXLoopDuration = NumberRange.new(config.duration.min, config.duration.max),
		RTFXStartDelay = NumberRange.new(config.delay.min, config.delay.max),
		RTFXOnFinish = config.onFinish,
		RTFXBurstCount = #config.bursts,
	}

	for i, burst in config.bursts do
		local prefix = "RTFXBurst" .. i
		attributes[prefix .. "Time"] = burst.time
		attributes[prefix .. "Count"] = NumberRange.new(burst.count.min, burst.count.max)

		if burst.chance ~= 1 then
			attributes[prefix .. "Chance"] = burst.chance
		end

		if burst.firstLoop then
			attributes[prefix .. "FirstLoop"] = true
		end
	end

	return attributes
end

-- Legacy functions above remain the exact v1 path. The runtime uses that path
-- until an author actually converts the emitter; viewing/migration is pure.
local modes = { Forever = true, Once = true, Repeat = true }

local function value(
	raw: any,
	fallback: number,
	maximum: number,
	label: string,
	issues: { Issue },
	integer: boolean?
): Value
	if type(raw) == "number" then
		raw = { kind = "Fixed", a = raw }
	end

	if typeof(raw) == "NumberRange" then
		raw = if raw.Min == raw.Max
			then { kind = "Fixed", a = raw.Min }
			else { kind = "Between", min = raw.Min, max = raw.Max }
	end

	local data: any = if type(raw) == "table" then raw else {}

	if raw ~= nil and type(raw) ~= "table" then
		issue(issues, label, label .. " must be a value; using its default.")
	end

	if data.kind == "Between" then
		local a = number(data.min, fallback, 0, maximum, label, issues, integer)
		local b = number(data.max, fallback, 0, maximum, label, issues, integer)
		local bounds = NumberRange.new(math.min(a, b), math.max(a, b))
		local left, right = if data.flip == true then b else a, if data.flip == true then a else b

		return {
			kind = "Between",
			min = bounds.Min,
			max = bounds.Max,
			flip = if left > right then true else nil,
		}
	elseif data.kind == "Either" then
		local a = number(data.a, fallback, 0, maximum, label, issues, integer)
		local b = number(data.b, fallback, 0, maximum, label, issues, integer)
		local pick = number(data.pick, 50, 0, 100, label .. " chance", issues)
		local native = Vector3.new(a, b, pick)

		return { kind = "Either", a = native.X, b = native.Y, pick = native.Z }
	end

	if data.kind ~= nil and data.kind ~= "Fixed" then
		issue(issues, label, label .. " has an unsupported value mode; using Fixed.")
	end

	return {
		kind = "Fixed",
		a = NumberRange.new(number(data.a, fallback, 0, maximum, label, issues, integer)).Min,
	}
end

function Schema.validateV2(raw: any): (ConfigV2?, { Issue })
	local issues: { Issue } = {}

	if type(raw) ~= "table" then
		return nil, { { field = "Config", message = "Spawn settings must be a table." } }
	end

	if raw.version ~= nil and raw.version ~= 2 then
		return nil,
			{
				{
					field = "Version",
					message = if type(raw.version) == "number" and raw.version > 2
						then "Spawn data version "
							.. tostring(raw.version)
							.. " is newer than this plugin; original preserved."
						else "Unsupported spawn data version; original preserved.",
				},
			}
	end

	local config: ConfigV2 = {
		version = 2,
		bursts = {},
		onFinish = choice(raw.onFinish, "Complete", { Complete = true, Kill = true }, "On finish", issues),
	}

	local function readStream(s: any, label: string): Stream
		local prefix = if label == "" then "" else label .. " "

		return {
			rate = value(s.rate, 10, 400, prefix .. "Spawn rate", issues),
			hold = number(s.hold, 0.25, 0.05, 5, prefix .. "New pick every", issues),
			mode = choice(
				s.mode,
				"Forever",
				modes,
				if label == "" then "Stream mode" else label .. " mode",
				issues
			),
			forTime = number(s.forTime, 1, 0.05, 3600, prefix .. "For", issues),
			times = number(
				s.times,
				3,
				1,
				10000,
				if label == "" then "Stream times" else label .. " times",
				issues,
				true
			),
			endless = if s.endless == true then true else nil,
			on = number(s.on, 0.5, 0.05, 3600, prefix .. "On", issues),
			pause = number(s.pause, 1, 0, 3600, prefix .. "Pause", issues),
			start = number(
				s.start,
				0,
				0,
				3600,
				if label == "" then "Stream start" else label .. " start",
				issues
			),
		}
	end

	if raw.stream ~= nil and raw.stream ~= false then
		if type(raw.stream) ~= "table" then
			issue(issues, "Stream", "Stream must be a track; using its defaults.")
		end

		config.stream = readStream(if type(raw.stream) == "table" then raw.stream else {}, "")
	end

	if raw.moreStreams ~= nil then
		local list: any = if type(raw.moreStreams) == "table" then raw.moreStreams else {}

		if type(raw.moreStreams) ~= "table" then
			issue(issues, "Streams", "Extra streams must be a list.")
		end

		if #list > Schema.maxStreams - 1 then
			issue(issues, "Streams", "Only " .. Schema.maxStreams .. " streams are supported.")
		end

		local extra: { Stream } = {}

		for i = 1, math.min(Schema.maxStreams - 1, #list) do
			local item: any = if type(list[i]) == "table" then list[i] else {}
			table.insert(extra, readStream(item, "Stream " .. (i + 1)))
		end

		if #extra > 0 then
			if not config.stream then
				-- Stream 1 is the anchor: promote the first extra stream.
				config.stream = table.remove(extra, 1)
			end

			config.moreStreams = if #extra > 0 then extra else nil
		end
	end

	local bursts: any = if type(raw.bursts) == "table" then raw.bursts else {}
	if raw.bursts ~= nil and type(raw.bursts) ~= "table" then
		issue(issues, "Bursts", "Bursts must be a list.")
	end

	if #bursts > 8 then
		issue(issues, "Bursts", "Only eight bursts are supported.")
	end

	for i = 1, math.min(8, #bursts) do
		local b: any = if type(bursts[i]) == "table" then bursts[i] else {}
		local label = "Burst " .. i
		table.insert(config.bursts, {
			count = value(b.count, 30, 1000, label .. " count", issues, true),
			mode = choice(b.mode, "Once", modes, label, issues),
			times = number(b.times, 3, 1, 10000, label .. " times", issues, true),
			every = number(b.every, 2, 0.05, 3600, label .. " every", issues),
			start = number(b.start, 0, 0, 3600, label .. " start", issues),
		})
	end

	if raw.lifeEither ~= nil then
		local life: any = if type(raw.lifeEither) == "table" then table.clone(raw.lifeEither) else {}
		life.kind = "Either"
		local normalized = value(life, 2, 20, "Particle life", issues)
		if normalized.kind == "Either" then
			config.lifeEither = { a = normalized.a, b = normalized.b, pick = normalized.pick }
		end
	end

	if config.onFinish == "Kill" and raw.vanishAt ~= nil then
		config.vanishAt = number(raw.vanishAt, 1, 0.05, 3600, "Vanish", issues)
	end

	return config, issues
end

function Schema.copyV2(config: ConfigV2): ConfigV2
	return assert((Schema.validateV2(config)), "Spawn configuration is not supported.")
end

local function packValue(attributes: { [string]: any }, key: string, either: string, item: Value)
	if item.kind == "Fixed" then
		attributes[key] = NumberRange.new(item.a)
	elseif item.kind == "Between" then
		attributes[key] = NumberRange.new(math.min(item.min, item.max), math.max(item.min, item.max))

		if item.min == item.max then
			attributes[key .. "Mode"] = "Between"
		end

		if item.flip then
			attributes[key .. "Flip"] = true
		end
	else
		attributes[key] = NumberRange.new(math.min(item.a, item.b), math.max(item.a, item.b))
		attributes[either] = Vector3.new(item.a, item.b, item.pick)
	end
end

function Schema.attributesV2(config: ConfigV2): { [string]: any }
	local c = Schema.copyV2(config)
	local attributes: { [string]: any } =
		{ PFXSpawn = 2, PFXStream = c.stream ~= nil, PFXBurstCount = #c.bursts, PFXOnFinish = c.onFinish }

	local s = c.stream

	if c.moreStreams then
		attributes.PFXStreamExtra = #c.moreStreams

		for i, extra in c.moreStreams do
			local prefix = "PFXStream" .. (i + 1)
			packValue(attributes, prefix .. "Rate", prefix .. "RateEither", extra.rate)
			attributes[prefix .. "Hold"], attributes[prefix .. "Mode"] = extra.hold, extra.mode
			attributes[prefix .. "For"], attributes[prefix .. "Times"] = extra.forTime, extra.times
			attributes[prefix .. "On"], attributes[prefix .. "Pause"] = extra.on, extra.pause
			attributes[prefix .. "Start"] = extra.start
			attributes[prefix .. "Endless"] = if extra.endless then true else nil
		end
	end

	if s then
		packValue(attributes, "PFXRate", "PFXRateEither", s.rate)
		attributes.PFXRateHold = s.hold
		attributes.PFXStreamMode, attributes.PFXStreamFor, attributes.PFXStreamTimes =
			s.mode, s.forTime, s.times
		attributes.PFXStreamOn, attributes.PFXStreamPause, attributes.PFXStreamStart = s.on, s.pause, s.start
		attributes.PFXStreamEndless = if s.endless then true else nil
	end

	for i, b in c.bursts do
		local prefix = "PFXBurst" .. i
		packValue(attributes, prefix .. "Count", prefix .. "Either", b.count)
		attributes[prefix .. "Mode"], attributes[prefix .. "Times"] = b.mode, b.times
		attributes[prefix .. "Every"], attributes[prefix .. "Start"] = b.every, b.start
	end

	if c.lifeEither then
		attributes.PFXLifeEither = Vector3.new(c.lifeEither.a, c.lifeEither.b, c.lifeEither.pick)
	end

	if c.onFinish == "Kill" then
		attributes.PFXVanishAt = c.vanishAt
	end

	return attributes
end

local function readValue(
	instance: Instance,
	key: string,
	either: string,
	label: string,
	issues: { Issue }
): any
	local alternative = instance:GetAttribute(either)
	if typeof(alternative) == "Vector3" then
		return { kind = "Either", a = alternative.X, b = alternative.Y, pick = alternative.Z }
	end

	if alternative ~= nil then
		issue(issues, label, label .. " Either data is invalid; using its range.")
	end

	local bounds = instance:GetAttribute(key)
	if typeof(bounds) == "NumberRange" then
		return if bounds.Min == bounds.Max and instance:GetAttribute(key .. "Mode") ~= "Between"
			then { kind = "Fixed", a = bounds.Min }
			else {
				kind = "Between",
				min = bounds.Min,
				max = bounds.Max,
				flip = if instance:GetAttribute(key .. "Flip") == true then true else nil,
			}
	end

	if bounds ~= nil then
		issue(issues, label, label .. " range is invalid; using its default.")
	end

	return nil
end

function Schema.migrate(legacy: Config): (ConfigV2, { Issue })
	local c = Schema.copy(legacy)
	local issues: { Issue } = {}
	local function warn(field: string, code: string, message: string, approximate: boolean?)
		table.insert(
			issues,
			{ field = field, code = code, message = message, approximate = approximate == true }
		)
	end

	local duration, start = c.duration.max, c.delay.max
	if c.duration.min ~= duration then
		warn("Interval", "IntervalMaximum", "Interval range uses its maximum.", true)
	end

	if c.delay.min ~= start then
		warn("Start delay", "DelayMaximum", "Start delay range uses its maximum.", true)
	end

	local raw: any = { version = 2, bursts = {}, onFinish = c.onFinish }

	if c.rate.max > 0 then
		raw.stream = {
			rate = if c.rate.min == c.rate.max
				then { kind = "Fixed", a = c.rate.min }
				else { kind = "Between", min = c.rate.min, max = c.rate.max },
			mode = if c.loop == "Infinite" then "Forever" else if c.loop == "Once" then "Once" else "Repeat",
			start = start,
			forTime = duration,
			times = c.loopCount,
			on = duration,
			pause = 0,
		}
	end

	for i, b in c.bursts do
		local label = "Burst " .. i

		if b.time >= duration then
			warn(label, "UnreachableBurst", label .. " never fired and was removed.")
			continue
		end

		local count: any = if b.count.min == b.count.max
			then { kind = "Fixed", a = b.count.min }
			else { kind = "Between", min = b.count.min, max = b.count.max }

		if b.chance < 1 then
			local amount = math.round((b.count.min + b.count.max) / 2)
			count = if amount == 0
				then { kind = "Fixed", a = 0 }
				else { kind = "Either", a = amount, b = 0, pick = b.chance * 100 }
			if b.count.min ~= b.count.max then
				warn(
					label,
					"CountRangeMean",
					label .. ": chance with a count range became Either " .. amount .. " or 0.",
					true
				)
			end
		end

		if start + b.time > 3600 then
			warn(
				label .. " start",
				"BurstStartLimited",
				label .. " start changed from " .. tostring(start + b.time) .. " s to 3600 s.",
				true
			)
		end

		table.insert(raw.bursts, {
			count = count,
			mode = if c.loop == "Once" or b.firstLoop
				then "Once"
				else if c.loop == "Infinite" then "Forever" else "Repeat",
			times = c.loopCount,
			every = duration,
			start = start + b.time,
		})
	end

	if c.onFinish == "Kill" and c.loop ~= "Infinite" then
		local ending = start + (if c.loop == "Once" then 1 else c.loopCount) * duration
		raw.vanishAt = ending

		if ending > 3600 then
			warn(
				"Vanish",
				"VanishLimited",
				"Vanish was limited to 3600 s; the previous schedule ended at " .. tostring(ending) .. " s.",
				true
			)
		end
	end

	local config, validation = Schema.validateV2(raw)
	assert(config, "Legacy spawn conversion is invalid")

	for _, entry in validation do
		table.insert(issues, entry)
	end

	return config, issues
end

function Schema.readV2(instance: Instance, authoredRate: number?): (ConfigV2?, { Issue }, Config?)
	local version, legacyVersion = instance:GetAttribute("PFXSpawn"), instance:GetAttribute("RTFXSpawn")
	local schedule = instance:GetAttribute(Schema.scheduleKey)
	local timed = instance:HasTag(Schema.durationTag)
	if timed or schedule ~= nil then
		local attrs = instance:GetAttributes()
		local mixed = (timed and schedule ~= nil) or instance:HasTag(Schema.burstTag)

		for name in attrs do
			local storedTimes = not timed
				and schedule ~= nil
				and (name == "PFXStreamTimes" or string.match(name, "^PFXStream[2-8]Times$") ~= nil)
			mixed = mixed or (not storedTimes and name ~= Schema.scheduleKey and owned[name] == true)
		end

		if mixed then
			return nil,
				{
					{
						field = "Config",
						message = "Conflicting spawn formats. Keep the intended format before editing.",
					},
				},
				nil
		end

		if timed then
			local duration = attrs.EmitDuration
			if
				not instance:IsA("ParticleEmitter")
				or type(duration) ~= "number"
				or not (duration >= 0.05 and duration <= 3600)
			then
				return nil,
					{
						{
							field = "EmitDuration",
							message = "EmitDuration must be between 0.05 and 3600 seconds.",
						},
					},
					nil
			end

			local config, issues = Schema.validateV2({
				stream = { mode = "Once", rate = authoredRate or instance.Rate, forTime = duration },
			})

			return config, issues, nil
		end

		local raw, problems = ScheduleText.parse(schedule)
		if #problems > 0 then
			return nil, problems :: { Issue }, nil
		end

		local remembered = attrs.PFXStreamTimes
		if remembered ~= nil then
			if
				not raw.stream
				or not raw.stream.endless
				or typeof(remembered) ~= "number"
				or not (remembered >= 1 and remembered <= 10000)
				or remembered % 1 ~= 0
			then
				return nil,
					{
						{
							field = "Stream times",
							message = "Conflicting or invalid remembered Stream times.",
						},
					},
					nil
			end

			raw.stream.times = remembered
		end

		for i = 2, Schema.maxStreams do
			local extraRemembered = attrs["PFXStream" .. i .. "Times"]
			if extraRemembered ~= nil then
				local extra = if raw.moreStreams then raw.moreStreams[i - 1] else nil
				if
					not extra
					or not extra.endless
					or typeof(extraRemembered) ~= "number"
					or not (extraRemembered >= 1 and extraRemembered <= 10000)
					or extraRemembered % 1 ~= 0
				then
					return nil,
						{
							{
								field = "Stream " .. i .. " times",
								message = "Conflicting or invalid remembered Stream " .. i .. " times.",
							},
						},
						nil
				end

				extra.times = extraRemembered
			end
		end

		local config, issues = Schema.validateV2(raw)
		return config, issues, nil
	end

	if instance:HasTag(Schema.burstTag) then
		local attrs = instance:GetAttributes()
		for name in attrs do
			if owned[name] then
				return nil,
					{
						{
							field = "Burst",
							message = "Conflicting portable and extended burst data; original preserved.",
						},
					},
					nil
			end
		end

		local count, delay = attrs.EmitCount, attrs.EmitDelay
		if
			version ~= nil
			or legacyVersion ~= nil
			or typeof(count) ~= "number"
			or count % 1 ~= 0
			or count < 0
			or count > 1000
			or (delay ~= nil and (typeof(delay) ~= "number" or not (delay >= 0 and delay <= 3600)))
		then
			return nil,
				{ { field = "Burst", message = "Invalid portable burst fields; original preserved." } },
				nil
		end

		local config, issues = Schema.validateV2({ bursts = { { count = count, start = delay } } })
		return config, issues, nil
	end

	local ownsV2 = Schema.hasV2(instance)
	if ownsV2 and legacyVersion ~= nil then
		return nil,
			{ { field = "Config", message = "Conflicting PFX and legacy spawn data; originals preserved." } },
			nil
	end

	if version == nil then
		if ownsV2 then
			return nil,
				{ { field = "Version", message = "PFX spawn data has no version; original preserved." } },
				nil
		end

		local legacy, issues = Schema.read(instance)
		if not legacy then
			return nil, issues, nil
		end

		local converted, conversion = Schema.migrate(legacy)
		for _, entry in conversion do
			table.insert(issues, entry)
		end

		return converted, issues, legacy
	end

	if version ~= 2 then
		local _, issues = Schema.validateV2({ version = version })
		return nil, issues, nil
	end

	local issues: { Issue } = {}
	local enabled = instance:GetAttribute("PFXStream")
	if type(enabled) ~= "boolean" then
		return nil,
			{ { field = "Stream", message = "PFX stream presence is invalid; original preserved." } },
			nil
	end

	local raw: any = {
		version = 2,
		bursts = {},
		onFinish = instance:GetAttribute("PFXOnFinish"),
		vanishAt = instance:GetAttribute("PFXVanishAt"),
	}

	if enabled then
		raw.stream = {
			rate = readValue(instance, "PFXRate", "PFXRateEither", "Spawn rate", issues),
			hold = instance:GetAttribute("PFXRateHold"),
			mode = instance:GetAttribute("PFXStreamMode"),
			forTime = instance:GetAttribute("PFXStreamFor"),
			times = instance:GetAttribute("PFXStreamTimes"),
			endless = instance:GetAttribute("PFXStreamEndless") == true,
			on = instance:GetAttribute("PFXStreamOn"),
			pause = instance:GetAttribute("PFXStreamPause"),
			start = instance:GetAttribute("PFXStreamStart"),
		}
	end

	local extraCount = instance:GetAttribute("PFXStreamExtra")
	if extraCount ~= nil then
		if
			type(extraCount) ~= "number"
			or extraCount % 1 ~= 0
			or extraCount < 0
			or extraCount > Schema.maxStreams - 1
			or not enabled
		then
			return nil,
				{ { field = "Streams", message = "PFX extra stream count is invalid; original preserved." } },
				nil
		end

		raw.moreStreams = {}

		for i = 2, extraCount + 1 do
			local prefix = "PFXStream" .. i
			raw.moreStreams[i - 1] = {
				rate = readValue(
					instance,
					prefix .. "Rate",
					prefix .. "RateEither",
					"Stream " .. i .. " rate",
					issues
				),
				hold = instance:GetAttribute(prefix .. "Hold"),
				mode = instance:GetAttribute(prefix .. "Mode"),
				forTime = instance:GetAttribute(prefix .. "For"),
				times = instance:GetAttribute(prefix .. "Times"),
				endless = instance:GetAttribute(prefix .. "Endless") == true,
				on = instance:GetAttribute(prefix .. "On"),
				pause = instance:GetAttribute(prefix .. "Pause"),
				start = instance:GetAttribute(prefix .. "Start"),
			}
		end
	end

	local count = instance:GetAttribute("PFXBurstCount")
	if type(count) ~= "number" or count ~= count or count % 1 ~= 0 or count < 0 or count > 8 then
		return nil,
			{
				{
					field = "Burst count",
					message = "PFX burst count is missing or unsupported; original preserved.",
				},
			},
			nil
	end

	for i = 1, count do
		local prefix = "PFXBurst" .. i
		local amount =
			readValue(instance, prefix .. "Count", prefix .. "Either", "Burst " .. i .. " count", issues)
		if not amount then
			issue(
				issues,
				"Burst " .. i,
				"Incomplete burst " .. i .. " is disabled; later bursts are preserved."
			)
		end

		raw.bursts[i] = {
			count = amount or { kind = "Fixed", a = 0 },
			mode = instance:GetAttribute(prefix .. "Mode"),
			times = instance:GetAttribute(prefix .. "Times"),
			every = instance:GetAttribute(prefix .. "Every"),
			start = instance:GetAttribute(prefix .. "Start"),
		}
	end

	local life = instance:GetAttribute("PFXLifeEither")
	if typeof(life) == "Vector3" then
		raw.lifeEither = { a = life.X, b = life.Y, pick = life.Z }
	elseif life ~= nil then
		return nil,
			{
				{
					field = "Particle life",
					message = "Particle life Either data is invalid; original preserved.",
				},
			},
			nil
	end

	local config, validation = Schema.validateV2(raw)
	for _, entry in validation do
		table.insert(issues, entry)
	end

	return config, issues, nil
end

export type PlaybackConfig = Config | ConfigV2

-- Playback must retain v1 random timing/range semantics until the author makes
-- an actual edit. readV2 is the editor's conversion candidate, not this API.
function Schema.readRuntime(instance: Instance, authoredRate: number?): (PlaybackConfig?, { Issue })
	if Schema.hasV2(instance) then
		local config, issues = Schema.readV2(instance, authoredRate)
		return config, issues
	end

	return Schema.read(instance)
end

return Schema
