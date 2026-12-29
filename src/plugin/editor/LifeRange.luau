--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)

local Range = {}

local function same(a: Types.Key, b: Types.Key): boolean
	return a.t == b.t
		and a.value == b.value
		and a.interpolation == b.interpolation
		and a.tangent == b.tangent
		and a.inSlope == b.inSlope
		and a.outSlope == b.outSlope
		and a.weighted == b.weighted
		and a.inWeight == b.inWeight
		and a.outWeight == b.outWeight
end

function Range.new(): (Types.ScalarCurve) -> number
	local previous: { Types.Key } = {}
	local maxima: { number } = {}

	return function(curve: Types.ScalarCurve): number
		local keys = curve.keys
		local n = #keys
		if n == 0 or keys[1].t < 0 or keys[n].t > 1 then
			local _, high = Curve.range(curve, 0, 1)
			return high
		end

		local changed: { [number]: boolean } = {}
		local resized = #previous ~= n
		if resized then
			table.clear(previous)
			table.clear(maxima)
		end

		local maximum = keys[1].value

		for i, key in keys do
			maximum = math.max(maximum, key.value)

			if resized or not same(previous[i], key) then
				previous[i] = table.clone(key)

				-- PCHIP uses one neighbour on each side of a segment, including endpoint slopes.
				for segment = math.max(1, i - 2), math.min(n - 1, i + 1) do
					changed[segment] = true
				end
			end
		end

		for i = 1, n - 1 do
			if changed[i] then
				local _, high = Curve.errorRange(curve, keys[i].t, keys[i + 1].t, 0, 0)
				maxima[i] = high
			end

			maximum = math.max(maximum, maxima[i])
		end

		return maximum
	end
end

return Range
