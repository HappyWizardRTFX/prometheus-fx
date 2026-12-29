--!strict
local Schedule = {}

type Problem = { field: string, message: string, code: string?, approximate: boolean? }
type Token = { text: string, at: number }

local function numeric(n: number): string
	local shortest = tostring(n)
	return if tonumber(shortest) == n then shortest else string.format("%.17g", n)
end

-- Range and choice values are stored as native float32. Prefer the shortest
-- user-readable decimal that recovers the same engine value.
local function floatText(n: number): string
	if n % 1 == 0 then
		return tostring(n)
	end

	for digits = 1, 9 do
		local candidate = string.format("%." .. digits .. "g", n)
		if NumberRange.new(tonumber(candidate) :: number).Min == n then
			return candidate
		end
	end

	return numeric(n)
end

local function valueText(v: any): string
	if v.kind == "Between" then
		return floatText(if v.flip then v.max else v.min)
			.. ".."
			.. floatText(if v.flip then v.min else v.max)
	elseif v.kind == "Either" then
		return floatText(v.a) .. " or " .. floatText(v.b) .. " (" .. floatText(v.pick) .. "%)"
	end

	return floatText(v.a)
end

local function startTime(start: number): string
	return if start > 0 then " at " .. numeric(start) .. "s" else ""
end

function Schedule.encode(config: any): string
	local parts = {}
	local streams = { config.stream }

	for _, extra in config.moreStreams or {} do
		table.insert(streams, extra)
	end

	for _, stream in streams do
		local text = "stream " .. valueText(stream.rate) .. "/s"
		local hold = stream.hold or 0.25
		if stream.rate.kind ~= "Fixed" and hold ~= 0.25 then
			text ..= " hold " .. numeric(hold) .. "s"
		end

		text ..= startTime(stream.start)

		if stream.mode == "Once" then
			text ..= " for " .. numeric(stream.forTime) .. "s"
		elseif stream.mode == "Repeat" then
			text ..= " on " .. numeric(stream.on) .. "s off " .. numeric(stream.pause) .. "s" .. (if stream.endless
				then " forever"
				else " x" .. numeric(stream.times))
		end

		table.insert(parts, text)
	end

	for _, burst in config.bursts do
		local text = "burst " .. valueText(burst.count) .. startTime(burst.start)

		if burst.mode ~= "Once" then
			text ..= " every " .. numeric(burst.every) .. "s " .. (if burst.mode == "Forever"
				then "forever"
				else "x" .. numeric(burst.times))
		end

		table.insert(parts, text)
	end

	if config.lifeEither then
		local life = config.lifeEither
		table.insert(
			parts,
			"life "
				.. floatText(life.a)
				.. " or "
				.. floatText(life.b)
				.. " ("
				.. floatText(life.pick)
				.. "%)"
		)
	end

	if config.onFinish == "Kill" then
		table.insert(
			parts,
			"end vanish" .. (if config.vanishAt then " " .. numeric(config.vanishAt) .. "s" else "")
		)
	elseif #parts == 0 then
		table.insert(parts, "end complete")
	end

	return table.concat(parts, "; ")
end

local function tokens(part: string, base: number): { Token }
	local result = {}
	local i = 1
	while i <= #part do
		local tail = string.sub(part, i)
		local spaces = string.match(tail, "^%s+")
		if spaces then
			i += #spaces
			continue
		end

		local word = string.match(tail, "^%d+%.%d+")
			or string.match(tail, "^%d+")
			or string.match(tail, "^%.%d+")
		if word then
			word ..= string.match(string.sub(tail, #word + 1), "^[eE][%+%-]?%d+") or ""
		else
			word = string.match(tail, "^%.%.") or string.match(tail, "^%a+") or string.sub(tail, 1, 1)
		end

		local token = word :: string
		table.insert(result, { text = token, at = base + i - 1 })
		i += #token
	end

	table.insert(result, { text = "", at = base + #part })
	return result
end

local function clause(part: string, base: number, raw: any, seen: { [string]: boolean })
	local words = tokens(part, base)
	local i = 1
	local function fail(reason: string)
		local token = words[i]
		error(
			string.format(
				"PFXSchedule at character %d: %s (found %s).",
				token.at,
				reason,
				if token.text == "" then "end of clause" else '"' .. string.sub(token.text, 1, 32) .. '"'
			),
			0
		)
	end

	local function accept(word: string): boolean
		if words[i].text == word then
			i += 1
			return true
		end

		return false
	end

	local function expect(word: string)
		if not accept(word) then
			fail('expected "' .. word .. '"')
		end
	end

	local function number(low: number, high: number, integral: boolean?): number
		local n = tonumber(words[i].text)
		if not n or not (n >= low and n <= high) or (integral and n % 1 ~= 0) then
			fail(
				(if integral then "expected a whole number" else "expected a number")
					.. " from "
					.. low
					.. " to "
					.. high
			)
		end

		i += 1
		return n :: number
	end

	local function seconds(low: number): number
		local n = number(low, 3600)
		expect("s")
		return n
	end

	local function value(max: number, integral: boolean?): any
		local a = number(0, max, integral)

		if accept("..") then
			return { kind = "Between", min = a, max = number(0, max, integral) }
		elseif accept("or") then
			local b = number(0, max, integral)
			expect("(")
			local pick = number(0, 100)

			expect("%")
			expect(")")
			return { kind = "Either", a = a, b = b, pick = pick }
		end

		return { kind = "Fixed", a = a }
	end

	local function finish()
		if words[i].text ~= "" then
			fail("unexpected text")
		end
	end

	local kind = words[i].text
	if seen[kind] and kind ~= "stream" then
		fail("duplicate " .. kind .. " clause")
	end

	if accept("burst") then
		if #raw.bursts >= 8 then
			i = 1
			fail("at most eight bursts are supported")
		end

		local track: any = { count = value(1000, true) }

		if accept("at") then
			track.start = seconds(0)
		end

		if accept("every") then
			track.every = seconds(0.05)

			if accept("forever") then
				track.mode = "Forever"
			else
				expect("x")
				track.mode, track.times = "Repeat", number(1, 10000, true)
			end
		end

		if words[i].text == "hold" then
			fail("hold applies to stream only.")
		end

		finish()
		table.insert(raw.bursts, track)
		return true
	elseif accept("stream") then
		if raw.moreStreams and #raw.moreStreams >= 7 then
			i = 1
			fail("at most eight streams are supported")
		end

		local track: any = { rate = value(400) }
		expect("/")
		expect("s")

		if accept("hold") then
			local negative = accept("-")
			if not negative then
				accept("+")
			end

			local hold = tonumber(words[i].text)
			if not hold or not (hold > -math.huge and hold < math.huge) then
				fail("expected a finite hold in seconds")
			end

			i += 1
			track.hold = (hold :: number) * (if negative then -1 else 1)
			expect("s")
		end

		if accept("at") then
			track.start = seconds(0)
		end

		if accept("for") then
			track.mode, track.forTime = "Once", seconds(0.05)
		elseif accept("on") then
			track.mode, track.on = "Repeat", seconds(0.05)
			expect("off")
			track.pause = seconds(0)

			if accept("forever") then
				track.endless = true
			else
				expect("x")
				track.times = number(1, 10000, true)
			end
		end

		finish()

		if raw.stream then
			-- P499: later stream clauses become Stream 2..8.
			raw.moreStreams = raw.moreStreams or {}
			table.insert(raw.moreStreams, track)
		else
			raw.stream = track
		end
	elseif accept("life") then
		local life = value(20)
		if life.kind ~= "Either" then
			fail("use Lifetime for a fixed value or a range, or give two choices and a percentage")
		end

		finish()
		raw.lifeEither = life
	elseif accept("end") then
		if accept("complete") then
			finish()
		else
			expect("vanish")
			local at = if words[i].text ~= "" then seconds(0.05) else nil
			finish()
			raw.onFinish, raw.vanishAt = "Kill", at
		end
	else
		fail("expected burst, stream, life or end")
	end

	seen[kind] = true
	return true
end

-- Each successful clause is committed separately so Repair can retain it.
function Schedule.parse(text: any): (any, { Problem }, number)
	local raw: any = { version = 2, bursts = {}, onFinish = "Complete" }
	local issues: { Problem } = {}

	if type(text) ~= "string" or #text > 4096 then
		return raw,
			{
				{
					field = "PFXSchedule",
					message = "PFXSchedule at character 1: expected text of at most 4096 characters.",
				},
			},
			0
	end

	local start, good = 1, 0
	local seen = {}

	for _, part in string.split(text, ";") do
		local ok, problem = pcall(clause, part, start, raw, seen)
		if ok then
			good += 1
		else
			table.insert(issues, { field = "PFXSchedule", message = tostring(problem) })
		end

		start += #part + 1
	end

	return raw, issues, good
end

return Schedule
