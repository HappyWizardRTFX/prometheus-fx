--!strict
local Types = require(script.Parent.Parent.Types)
local Curve = require(script.Parent.ScalarCurve)
local ValueRange = require(script.Parent.Parent.ValueRange)

local Stats = {}

export type Extent = { bottom: number, top: number, centerMin: number, centerMax: number, limited: boolean }

function Stats.bounds(
	source: Types.ValueSource,
	left: number,
	right: number,
	definition: Types.PropertyDefinition?
): Extent
	if left == right then
		local value, spread = ValueRange.raw(source, left)

		if definition then
			local low, high = ValueRange.limits(definition)
			value, spread = ValueRange.clamp(value, spread, low, high)
		end

		return {
			bottom = value - spread,
			top = value + spread,
			centerMin = value,
			centerMax = value,
			limited = false,
		}
	end

	local v, e = source.channels.value, source.channels.envelope
	local centerMin, centerMax = source.constant or 0, source.constant or 0

	if v then
		centerMin, centerMax = Curve.range(v, left, right)
	end

	local weighted = false

	for _, c in source.channels do
		for i = 1, #c.keys - 1 do
			weighted = weighted or Curve.weighted(c, i)
		end
	end

	local cuts = { left, right }

	for _, c in { v, e } do
		if c then
			for _, k in c.keys do
				if k.t > left and k.t < right then
					table.insert(cuts, k.t)
				end
			end
		end
	end

	table.sort(cuts)
	local bottom, top = math.huge, -math.huge
	local sampleLow, sampleHigh = math.huge, -math.huge
	local stack = {}

	for i = 1, #cuts - 1 do
		if cuts[i] < cuts[i + 1] then
			table.insert(stack, { cuts[i], cuts[i + 1] })
		end
	end

	local count, limited = 0, false

	while #stack > 0 do
		local interval = table.remove(stack) :: { number }
		local a, b = interval[1], interval[2]
		count += 1

		local low, high
		local exact = not weighted

		if not weighted then
			local p = if v then Curve.interval(v, a, b) else { source.constant or 0, 0, 0, 0 }
			local ep = if e then Curve.interval(e, a, b) else { 0, 0, 0, 0 }
			local minus, plus = {}, {}

			for j = 1, 4 do
				minus[j] = p[j] - ep[j]
				plus[j] = p[j] + ep[j]
			end

			low = Curve.polynomialRange(minus)
			local _, max = Curve.polynomialRange(plus)
			high = max
		else
			low, high, exact = Curve.bandRange(v, e, source.constant or 0, a, b)
		end

		for _, t in { a, (a + b) / 2, b } do
			local value = if v then Curve.evaluate(v, t) else source.constant or 0
			local envelope = if e then Curve.evaluate(e, t) else 0
			sampleLow, sampleHigh =
				math.min(sampleLow, value - envelope), math.max(sampleHigh, value + envelope)
		end

		local epsilon = math.max(1e-7, math.abs(sampleHigh) * 1e-5)
		if
			weighted
			and not exact
			and (low < sampleLow - epsilon or high > sampleHigh + epsilon)
			and b - a > 1e-12
			and count < 16384
		then
			local mid = (a + b) / 2
			table.insert(stack, { a, mid })
			table.insert(stack, { mid, b })
		else
			limited = limited or count >= 16384
			bottom, top = math.min(bottom, low), math.max(top, high)
		end
	end

	bottom, top = math.min(bottom, sampleLow), math.max(top, sampleHigh)

	if definition and ValueRange.active(definition) then
		local minimum, maximum = ValueRange.limits(definition)
		local low, high = minimum or -math.huge, maximum or math.huge
		local projectedLow = ValueRange.bounds(source, left, right, definition, -1)
		local _, projectedHigh = ValueRange.bounds(source, left, right, definition, 1)

		bottom = math.max(projectedLow, math.clamp(bottom, low, high))
		top = math.min(projectedHigh, math.clamp(top, low, high))
		centerMin, centerMax = math.clamp(centerMin, low, high), math.clamp(centerMax, low, high)
	end

	return {
		bottom = bottom,
		top = top,
		centerMin = centerMin,
		centerMax = centerMax,
		limited = limited,
	}
end

return Stats
