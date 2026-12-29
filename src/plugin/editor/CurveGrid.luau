--!strict
-- Exact restriction of authored polynomials/parametric cubics to a shared grid.
-- This changes no shape to preserve an Envelope with different author times.
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)

local Grid = {}

local function derivative(p: { number }, u: number): number
	return p[2] + 2 * p[3] * u + 3 * p[4] * u * u
end

function Grid.refine(
	curve: Types.ScalarCurve,
	times: { number },
	ids: { string }
): (Types.ScalarCurve?, string?)
	local unchanged = #curve.keys == #times

	for i, key in curve.keys do
		unchanged = unchanged and key.t == times[i]
	end

	if unchanged then
		local result = Curve.copy(curve)
		for i, key in result.keys do
			key.id = ids[i]
		end

		return result, nil
	end

	local keys: { Types.Key } = {}

	for i, t in times do
		table.insert(keys, {
			id = ids[i],
			t = t,
			value = Curve.evaluate(curve, t),
			interpolation = "Linear",
			tangent = "Broken",
			inSlope = 0,
			outSlope = 0,
		})
	end

	for i = 1, #times - 1 do
		local a, b, left, right = keys[i], keys[i + 1], times[i], times[i + 1]
		if #curve.keys < 2 or right <= curve.keys[1].t or left >= curve.keys[#curve.keys].t then
			a.interpolation = "Constant"
			continue
		end

		local segment = Curve.segment(curve, (left + right) / 2)
		local start, finish = curve.keys[segment], curve.keys[segment + 1]
		a.interpolation = start.interpolation

		if start.interpolation ~= "Cubic" then
			local slope = if start.interpolation == "Linear" then (b.value - a.value) / (right - left) else 0
			a.outSlope, b.inSlope = slope, slope
			continue
		end

		local x, y = Curve.parametric(curve, segment)
		local u, v = Curve.parameter(curve, segment, left, x), Curve.parameter(curve, segment, right, x)
		local span, h = v - u, finish.t - start.t
		local dx0, dx1 = derivative(x, u) * span * h / 3, derivative(x, v) * span * h / 3
		local dy0, dy1 = derivative(y, u) * span / 3, derivative(y, v) * span / 3
		if (dx0 == 0 and dy0 ~= 0) or (dx1 == 0 and dy1 ~= 0) then
			return nil, "Cannot represent a vertical split tangent without changing the curve"
		end

		a.outSlope, b.inSlope = if dx0 == 0 then 0 else dy0 / dx0, if dx1 == 0 then 0 else dy1 / dx1
		a.weighted, b.weighted = true, true
		a.outWeight, b.inWeight = dx0 / (right - left), dx1 / (right - left)
	end

	local result = { id = curve.id, domain = table.clone(curve.domain), keys = keys }
	return result, Curve.validate(result, 256)
end

return Grid
