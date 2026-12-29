--!strict
local Arithmetic = require(script.Parent.Arithmetic)

local RangeText = {}

export type Range = { min: number, max: number }

function RangeText.evaluate(
	text: string,
	current: Range,
	low: number,
	high: number,
	integer: boolean?,
	side: number?,
	preserveOrder: boolean?
): (Range?, string?, boolean)
	if string.find(text, "..", 1, true) then
		return nil, "Separate a range with ~, for example 2~5.", false
	end

	local split = string.find(text, "~", 1, true)
	local a: number? = nil
	local b: number? = nil
	local message: string? = nil

	if split then
		if string.find(text, "~", split + 1, true) then
			return nil, "Enter exactly two range bounds.", true
		end

		a, message = Arithmetic.evaluate(text:sub(1, split - 1), current.min)
		if a == nil then
			return nil, message, true
		end

		b, message = Arithmetic.evaluate(text:sub(split + 1), current.max)
	else
		local value
		value, message = Arithmetic.evaluate(text, if side == 2 then current.max else current.min)

		if side == 1 then
			a, b = value, current.max
		elseif side == 2 then
			a, b = current.min, value
		else
			a, b = value, value
		end
	end

	if a == nil or b == nil then
		return nil, message or "Enter a number.", split ~= nil
	end

	if integer then
		a, b = math.round(a), math.round(b)
	end

	a, b = math.clamp(a, low, high), math.clamp(b, low, high)
	if a > b and not preserveOrder then
		a, b = b, a
		message = "Min and Max were swapped."
	end

	return { min = a, max = b }, message, split ~= nil
end

function RangeText.shift(current: Range, delta: number, low: number, high: number, integer: boolean?): Range?
	local minimum, maximum =
		low - math.min(current.min, current.max), high - math.max(current.min, current.max)
	if minimum > maximum or delta ~= delta or math.abs(delta) == math.huge then
		return nil
	end

	local d = math.clamp(if integer then math.round(delta) else delta, minimum, maximum)

	return {
		min = Arithmetic.cleanStep(current.min + d, current.min, d),
		max = Arithmetic.cleanStep(current.max + d, current.max, d),
	}
end

return RangeText
