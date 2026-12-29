--!strict
-- Display precision never becomes storage or edit precision.
local Format = {}

local function trimFraction(text: string): string
	if string.find(text, ".", 1, true) then
		text = string.gsub(string.gsub(text, "0+$", ""), "%.$", "")
	end

	return if text == "-0" then "0" else text
end

local function compact(n: number, digits: number, places: number, threshold: number): string
	if n ~= n then
		return "NaN"
	elseif math.abs(n) == math.huge then
		return if n > 0 then "inf" else "-inf"
	end

	local a = math.abs(n)
	if a < threshold then
		return "0"
	end

	local d = if a >= 1e6 then 0 else math.clamp(digits - 1 - math.floor(math.log10(a)), 0, places)
	local scale = 10 ^ d
	local rounded = math.round(n * scale) / scale

	return trimFraction(string.format("%." .. d .. "f", rounded))
end

function Format.display(n: number): string
	return compact(n, 4, 4, 0.00005)
end

function Format.short(n: number): string
	return compact(n, 3, 3, 0.0005)
end

-- Recover the shortest decimal with the exact same native float32 value.
-- This is for native authoring operands, never rounded display text. Values
-- that are not native float32 (including precise typed doubles) stay exact.
function Format.native(n: number): number
	if n % 1 == 0 then
		return n
	end

	for digits = 1, 9 do
		local candidate = tonumber(string.format("%." .. digits .. "g", n))
		if candidate and NumberRange.new(candidate).Min == n then
			return candidate
		end
	end

	return n
end

function Format.edit(n: number): string
	if n == 0 then
		return "0"
	end

	local text = string.format("%.17g", n)

	for precision = 1, 16 do
		local candidate = string.format("%." .. precision .. "g", n)
		if tonumber(candidate) == n then
			text = candidate
			break
		end
	end

	local mantissa, exponent = string.match(text, "^(.-)[eE]([+-]?%d+)$")
	if not mantissa or not exponent then
		return trimFraction(text)
	end

	local sign = if string.sub(mantissa, 1, 1) == "-" then "-" else ""
	if sign ~= "" then
		mantissa = string.sub(mantissa, 2)
	end

	local dot = string.find(mantissa, ".", 1, true) or (#mantissa + 1)
	local digits = string.gsub(mantissa, "%.", "")
	local position = dot - 1 + (tonumber(exponent) or 0)
	if position <= 0 then
		text = "0." .. string.rep("0", -position) .. digits
	elseif position >= #digits then
		text = digits .. string.rep("0", position - #digits)
	else
		text = string.sub(digits, 1, position) .. "." .. string.sub(digits, position + 1)
	end

	return trimFraction(sign .. text)
end

-- A focused field is a presentation. Unchanged text never replaces its exact
-- numeric base; serialization and code generation continue to use edit().
function Format.focus(n: number, quantum: number?): string
	if n ~= n or math.abs(n) == math.huge then
		return Format.display(n)
	end

	local step = math.min(0.001, if quantum and quantum > 0 then quantum else 0.001)
	local places = math.clamp(math.ceil(-math.log10(step) - 1e-10), 3, 15)

	if math.abs(n) >= 1e15 then
		return Format.edit(n)
	end

	local text = trimFraction(string.format("%." .. places .. "f", n))
	return if n ~= 0 and tonumber(text) == 0 then Format.edit(n) else text
end

return Format
