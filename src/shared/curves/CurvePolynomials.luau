--!strict
local Types = require(script.Parent.Parent.Types)
local Curve = require(script.Parent.ScalarCurve)

local Polynomials = {}
function Polynomials.restrict(p: { number }, a: number, b: number): { number }
	local h = b - a

	return {
		Curve.polynomial(p, a),
		h * (p[2] + 2 * p[3] * a + 3 * p[4] * a * a),
		h * h * (p[3] + 3 * p[4] * a),
		h * h * h * p[4],
	}
end

function Polynomials.interval(
	c: Types.ScalarCurve?,
	a: number,
	b: number,
	hint: number?
): ({ number }, { number })
	local x = { a, b - a, 0, 0 }

	if not c then
		return x, { 0, 0, 0, 0 }
	end

	if #c.keys < 2 or b <= c.keys[1].t or a >= c.keys[#c.keys].t then
		return x, { Curve.evaluate(c, (a + b) / 2), 0, 0, 0 }
	end

	local middle = (a + b) / 2
	local i: number

	if
		hint
		and c.keys[hint]
		and c.keys[hint + 1]
		and middle >= c.keys[hint].t
		and middle < c.keys[hint + 1].t
	then
		i = hint
	else
		i = Curve.segment(c, middle)
	end

	local whole = a == c.keys[i].t and b == c.keys[i + 1].t and Curve.finite(b - a) and b > a

	if not Curve.weighted(c, i) then
		if whole then
			local coefficients = Curve.coefficients(c, i)
			local finite = true

			for j = 1, 4 do
				finite = finite and Curve.finite(coefficients[j])
			end

			if finite then
				return x, coefficients
			end
		end

		return x, Curve.interval(c, a, b)
	end

	local px, py = Curve.parametric(c, i)
	local u0 = if whole then 0 else Curve.parameter(c, i, a, px)
	local u1 = if whole then 1 else Curve.parameter(c, i, b, px)
	local t0, h = c.keys[i].t, c.keys[i + 1].t - c.keys[i].t
	px[1] = t0 + px[1] * h

	for j = 2, 4 do
		px[j] *= h
	end

	if whole then
		local finite = true

		for j = 1, 4 do
			finite = finite and Curve.finite(px[j]) and Curve.finite(py[j])
		end

		if finite then
			return px, py
		end
	end

	return Polynomials.restrict(px, u0, u1), Polynomials.restrict(py, u0, u1)
end

-- Two parametric cubics with equal time controls add exactly. A constant or
-- linear-in-time Envelope also composes exactly with weighted Bezier time.
function Polynomials.combine(
	x: { number },
	y: { number },
	ex: { number },
	ey: { number },
	sign: number
): ({ number }?, { number }?)
	local same = true

	for i = 1, 4 do
		if math.abs(x[i] - ex[i]) > 1e-13 then
			same = false
		end
	end

	local result = table.clone(y)

	if same then
		for i = 1, 4 do
			result[i] += sign * ey[i]
		end

		return x, result
	end

	if ex[3] == 0 and ex[4] == 0 and ey[3] == 0 and ey[4] == 0 then
		local slope = ey[2] / ex[2]
		result[1] += sign * (ey[1] + slope * (x[1] - ex[1]))

		for i = 2, 4 do
			result[i] += sign * slope * x[i]
		end

		return x, result
	end

	if ey[2] == 0 and ey[3] == 0 and ey[4] == 0 then
		result[1] += sign * ey[1]
		return x, result
	end

	return nil, nil
end

return Polynomials
