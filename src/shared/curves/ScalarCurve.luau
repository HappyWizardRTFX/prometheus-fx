--!strict
local Types = require(script.Parent.Parent.Types)
local Weights = require(script.Parent.TangentWeights)

type Curve = Types.ScalarCurve
type Key = Types.Key

local ScalarCurve = {}

function ScalarCurve.finite(n: number): boolean
	return n == n and math.abs(n) < math.huge
end

function ScalarCurve.copy(curve: Curve): Curve
	local keys = {}
	for _, key in curve.keys do
		table.insert(keys, table.clone(key))
	end

	return { id = curve.id, domain = table.clone(curve.domain), keys = keys }
end

function ScalarCurve.validate(curve: Curve, limit: number): string?
	local d = curve.domain
	if not ScalarCurve.finite(d.min) or not ScalarCurve.finite(d.max) or d.min >= d.max then
		return "Invalid time domain"
	end

	if #curve.keys < 1 or #curve.keys > limit then
		return "Author key count must be 1.." .. limit
	end

	local ids: { [string]: boolean } = {}
	local previous = -math.huge

	for _, k in curve.keys do
		if k.id == "" or ids[k.id] then
			return "Duplicate or empty key ID"
		end

		ids[k.id] = true

		if not ScalarCurve.finite(k.t) or k.t <= previous or k.t < d.min or k.t > d.max then
			return "Key times must increase within the declared domain"
		end

		previous = k.t

		if
			not ScalarCurve.finite(k.value)
			or not ScalarCurve.finite(k.inSlope)
			or not ScalarCurve.finite(k.outSlope)
		then
			return "Non-finite key or tangent"
		end

		if k.interpolation ~= "Linear" and k.interpolation ~= "Cubic" and k.interpolation ~= "Constant" then
			return "Unsupported interpolation"
		end

		if k.tangent ~= "Auto" and k.tangent ~= "User" and k.tangent ~= "Broken" then
			return "Unsupported tangent mode"
		end

		if k.weighted ~= nil and type(k.weighted) ~= "boolean" then
			return "Invalid weighted tangent flag"
		end

		local inWeight, outWeight = k.inWeight or 1 / 3, k.outWeight or 1 / 3
		if
			not ScalarCurve.finite(inWeight)
			or inWeight < 0
			or inWeight > Weights.maximum
			or not ScalarCurve.finite(outWeight)
			or outWeight < 0
			or outWeight > Weights.maximum
		then
			return "Tangent weight must be 0..4/3"
		end
	end

	for i = 1, #curve.keys - 1 do
		local a, b = curve.keys[i], curve.keys[i + 1]
		local w0 = if a.weighted then a.outWeight or 1 / 3 else 1 / 3
		local w1 = if b.weighted then b.inWeight or 1 / 3 else 1 / 3
		if a.interpolation == "Cubic" and not Weights.valid(w0, w1) then
			return "Tangent weights reverse time"
		end
	end

	return nil
end

local function secant(a: Key, b: Key): number
	return (b.value - a.value) / (b.t - a.t)
end

-- PCHIP slopes preserve monotonicity, including the one-sided endpoint limiter.
function ScalarCurve.autoSlope(curve: Curve, i: number): number
	local keys = curve.keys
	local n = #keys
	if n == 1 then
		return 0
	end

	if n == 2 then
		return secant(keys[1], keys[2])
	end

	if i == 1 or i == n then
		local a, b, c =
			if i == 1 then keys[1] else keys[n],
			if i == 1 then keys[2] else keys[n - 1],
			if i == 1 then keys[3] else keys[n - 2]
		local h1, h2 = math.abs(b.t - a.t), math.abs(c.t - b.t)
		local d1, d2 = secant(a, b), secant(b, c)
		local m = ((2 * h1 + h2) * d1 - h1 * d2) / (h1 + h2)

		if m * d1 <= 0 then
			return 0
		elseif d1 * d2 < 0 and math.abs(m) > 3 * math.abs(d1) then
			return 3 * d1
		end

		return m
	end

	local a, b, c = keys[i - 1], keys[i], keys[i + 1]
	local left, right = secant(a, b), secant(b, c)
	if left * right <= 0 then
		return 0
	end

	local h1, h2 = b.t - a.t, c.t - b.t
	local w1, w2 = 2 * h2 + h1, h2 + 2 * h1
	return (w1 + w2) / (w1 / left + w2 / right)
end

function ScalarCurve.slope(curve: Curve, i: number, outgoing: boolean): number
	local k = curve.keys[i]
	return if k.tangent == "Auto"
		then ScalarCurve.autoSlope(curve, i)
		else if outgoing then k.outSlope else k.inSlope
end

-- Polynomial on u=(t-left.t)/(right.t-left.t), with coefficients in ascending order.
function ScalarCurve.coefficients(curve: Curve, i: number): { number }
	local a, b = curve.keys[i], curve.keys[i + 1]
	if a.interpolation == "Constant" then
		return { a.value, 0, 0, 0 }
	end

	if a.interpolation == "Linear" then
		return { a.value, b.value - a.value, 0, 0 }
	end

	local h = b.t - a.t
	local m0, m1 = ScalarCurve.slope(curve, i, true) * h, ScalarCurve.slope(curve, i + 1, false) * h
	return { a.value, m0, 3 * (b.value - a.value) - 2 * m0 - m1, 2 * (a.value - b.value) + m0 + m1 }
end

function ScalarCurve.weighted(curve: Curve, i: number): boolean
	local a, b = curve.keys[i], curve.keys[i + 1]
	return b ~= nil and a.interpolation == "Cubic" and (a.weighted == true or b.weighted == true)
end

local function controls(a: number, b: number, c: number, d: number): { number }
	return { a, 3 * (b - a), 3 * (a - 2 * b + c), d - a + 3 * (b - c) }
end

-- Time is a monotone cubic in u; values remain cubic in u even with weights.
function ScalarCurve.parametric(curve: Curve, i: number): ({ number }, { number })
	local a, b = curve.keys[i], curve.keys[i + 1]
	local h = b.t - a.t
	local w0 = if a.weighted then a.outWeight or 1 / 3 else 1 / 3
	local w1 = if b.weighted then b.inWeight or 1 / 3 else 1 / 3

	return controls(0, w0, 1 - w1, 1),
		controls(
			a.value,
			a.value + ScalarCurve.slope(curve, i, true) * h * w0,
			b.value - ScalarCurve.slope(curve, i + 1, false) * h * w1,
			b.value
		)
end

local function twoSum(a: number, b: number): (number, number)
	local sum = a + b
	local recovered = sum - a
	return sum, (a - (sum - recovered)) + (b - recovered)
end

local function twoProduct(a: number, b: number): (number, number)
	local product = a * b

	-- Normalized time coefficients and u are bounded, so splitting cannot overflow.
	local splitA, splitB = 134217729 * a, 134217729 * b
	local highA, highB = splitA - (splitA - a), splitB - (splitB - b)
	local lowA, lowB = a - highA, b - highB

	return product, ((highA * highB - product) + highA * lowB + lowA * highB) + lowA * lowB
end

local function preciseTimeResidual(p: { number }, u: number, target: number): number
	local ordinary = ((p[4] * u + p[3]) * u + p[2]) * u + p[1] - target
	if math.abs(ordinary) > 1e-12 then
		return ordinary
	end

	local high, low = p[4], 0

	for j = 3, 1, -1 do
		local product, productError = twoProduct(high, u)
		local sum, sumError = twoSum(product, p[j])
		low = low * u + (productError + sumError)
		high = sum
	end

	local difference, error = twoSum(high, -target)
	return difference + (low + error)
end

local function illConditionedTime(x: { number }): boolean
	if x[2] <= 1e-6 or x[2] + 2 * x[3] + 3 * x[4] <= 1e-6 then
		return true
	end

	if x[4] > 0 then
		local u = -x[3] / (3 * x[4])
		return u > 0 and u < 1 and x[2] + 2 * x[3] * u + 3 * x[4] * u * u <= 1e-6
	end

	return false
end

local function preciseParameter(x: { number }, target: number): number
	local low, high, u = 0, 1, target

	for _ = 1, 8 do
		local residual = preciseTimeResidual(x, u, target)
		if residual < 0 then
			low = u
		else
			high = u
		end

		local l, r = math.max(0, u - 1e-14), math.min(1, u + 1e-14)
		if preciseTimeResidual(x, l, target) <= 0 and preciseTimeResidual(x, r, target) >= 0 then
			return (l + r) / 2
		end

		local derivative = x[2] + 2 * x[3] * u + 3 * x[4] * u * u
		local nextU = if derivative > 1e-14 then u - residual / derivative else (low + high) / 2
		u = if nextU > low and nextU < high then nextU else (low + high) / 2
	end

	for _ = 1, 48 do
		local mid = (low + high) / 2
		if preciseTimeResidual(x, mid, target) < 0 then
			low = mid
		else
			high = mid
		end
	end

	return (low + high) / 2
end

function ScalarCurve.parameter(curve: Curve, i: number, t: number, timeCoefficients: { number }?): number
	local a, b = curve.keys[i], curve.keys[i + 1]
	local target = math.clamp((t - a.t) / (b.t - a.t), 0, 1)
	if target == 0 or target == 1 then
		return target
	end

	local x = timeCoefficients or ScalarCurve.parametric(curve, i)

	-- Near a stationary time derivative, rounded Horner equality can conceal a
	-- wide parameter error. Keep the ordinary path for well-conditioned segments.
	if illConditionedTime(x) then
		return preciseParameter(x, target)
	end

	local low, high = 0, 1
	local u = target

	for _ = 1, 8 do
		local value = ScalarCurve.polynomial(x, u)
		if value < target then
			low = u
		else
			high = u
		end

		-- A narrow confirmed bracket permits the fast exit; degenerate handles
		-- keep the original bounded bisection fallback below.
		local l, r = math.max(0, u - 1e-14), math.min(1, u + 1e-14)
		if ScalarCurve.polynomial(x, l) <= target and ScalarCurve.polynomial(x, r) >= target then
			return (l + r) / 2
		end

		local derivative = x[2] + 2 * x[3] * u + 3 * x[4] * u * u
		local nextU = if derivative > 1e-14 then u - (value - target) / derivative else (low + high) / 2
		u = if nextU > low and nextU < high then nextU else (low + high) / 2
	end

	for _ = 1, 48 do
		local mid = (low + high) / 2
		if ScalarCurve.polynomial(x, mid) < target then
			low = mid
		else
			high = mid
		end
	end

	return (low + high) / 2
end

function ScalarCurve.polynomial(p: { number }, u: number): number
	return ((p[4] * u + p[3]) * u + p[2]) * u + p[1]
end

function ScalarCurve.rootPair(a: number, b: number, c: number): (number?, number?)
	-- Root locations do not depend on a common coefficient scale. An absolute
	-- epsilon lost extrema on tiny authored curves, and squared huge values
	-- could overflow the discriminant. Normalize before the stable formula.
	local scale = math.max(math.abs(a), math.abs(b), math.abs(c))
	if scale == 0 then
		return nil, nil
	end

	a, b, c = a / scale, b / scale, c / scale
	if math.abs(a) < 1e-14 then
		return if math.abs(b) < 1e-14 then nil else -c / b, nil
	end

	local discriminant = b * b - 4 * a * c
	if discriminant < 0 then
		return nil, nil
	end

	-- Stable quadratic formula avoids losing a narrow extremum to cancellation.
	local q = -0.5 * (b + (if b >= 0 then 1 else -1) * math.sqrt(discriminant))
	if q == 0 then
		return -b / (2 * a), nil
	end

	return q / a, c / q
end

function ScalarCurve.roots(a: number, b: number, c: number): { number }
	local first, second = ScalarCurve.rootPair(a, b, c)
	return if first == nil then {} else if second == nil then { first } else { first, second }
end

function ScalarCurve.segment(curve: Curve, t: number): number
	local keys = curve.keys
	local low, high = 1, #keys - 1
	while low < high do
		local mid = math.floor((low + high + 1) / 2)
		if keys[mid].t <= t then
			low = mid
		else
			high = mid - 1
		end
	end

	return low
end

function ScalarCurve.evaluate(curve: Curve, t: number): number
	local keys = curve.keys
	if t <= keys[1].t then
		return keys[1].value
	end

	if t >= keys[#keys].t then
		return keys[#keys].value
	end

	local i = ScalarCurve.segment(curve, t)
	if ScalarCurve.weighted(curve, i) then
		local x, y = ScalarCurve.parametric(curve, i)
		return ScalarCurve.polynomial(y, ScalarCurve.parameter(curve, i, t, x))
	end

	return ScalarCurve.polynomial(
		ScalarCurve.coefficients(curve, i),
		(t - keys[i].t) / (keys[i + 1].t - keys[i].t)
	)
end

function ScalarCurve.polynomialRange(p: { number }, a: number?, b: number?): (number, number, number)
	local left, right = a or 0, b or 1
	local low, high = math.huge, -math.huge
	local worst, at = -1, left
	local first, second = ScalarCurve.rootPair(3 * p[4], 2 * p[3], p[2])

	-- Preserve endpoint/root order and strict tie handling without temporary lists.
	for index = 1, 4 do
		local u = if index == 1
			then left
			else if index == 2 then right else if index == 3 then first else second
		if u == nil then
			continue
		end

		if index > 2 and not (u > left and u < right) then
			continue
		end

		local value = ScalarCurve.polynomial(p, u)
		low, high = math.min(low, value), math.max(high, value)

		if math.abs(value) > worst then
			worst, at = math.abs(value), u
		end
	end

	return low, high, at
end

-- Bezier time substitution leaves a cubic polynomial, so extrema stay analytic.
function ScalarCurve.errorRange(
	curve: Curve,
	left: number,
	right: number,
	n0: number,
	n1: number
): (number, number, number)
	local keys = curve.keys
	if left == right or #keys == 1 or right <= keys[1].t or left >= keys[#keys].t then
		local v = ScalarCurve.evaluate(curve, (left + right) / 2)
		return math.min(v - n0, v - n1),
			math.max(v - n0, v - n1),
			if math.abs(v - n0) >= math.abs(v - n1) then left else right
	end

	local i = ScalarCurve.segment(curve, (left + right) / 2)
	if ScalarCurve.weighted(curve, i) then
		local x, y = ScalarCurve.parametric(curve, i)
		local m, h = (n1 - n0) / (right - left), keys[i + 1].t - keys[i].t
		y[1] -= n0 + m * (keys[i].t - left)

		for j = 2, 4 do
			y[j] -= m * h * x[j]
		end

		local low, high, u = ScalarCurve.polynomialRange(
			y,
			ScalarCurve.parameter(curve, i, left, x),
			ScalarCurve.parameter(curve, i, right, x)
		)

		return low, high, keys[i].t + h * ScalarCurve.polynomial(x, u)
	end

	local p = ScalarCurve.interval(curve, left, right, i)
	p[1] -= n0
	p[2] -= n1 - n0

	local low, high, u = ScalarCurve.polynomialRange(p)
	return low, high, left + (right - left) * u
end

function ScalarCurve.pairRange(
	value: Curve,
	envelope: Curve,
	left: number,
	right: number,
	n0: number,
	n1: number,
	sign: number
): (number?, number?, number?)
	if left == right then
		local sample = ScalarCurve.evaluate(value, left) + sign * ScalarCurve.evaluate(envelope, left)
		return math.min(sample - n0, sample - n1), math.max(sample - n0, sample - n1), left
	end

	if #value.keys < 2 or #envelope.keys < 2 then
		return nil, nil, nil
	end

	local vi, ei =
		ScalarCurve.segment(value, (left + right) / 2), ScalarCurve.segment(envelope, (left + right) / 2)
	local va, vb, ea, eb = value.keys[vi], value.keys[vi + 1], envelope.keys[ei], envelope.keys[ei + 1]
	if not vb or not eb or va.t ~= ea.t or vb.t ~= eb.t or left < va.t or right > vb.t then
		return nil, nil, nil
	end

	local vx: { number }
	local vy: { number }

	if va.interpolation == "Cubic" then
		vx, vy = ScalarCurve.parametric(value, vi)
	else
		vx, vy = { 0, 1, 0, 0 }, ScalarCurve.coefficients(value, vi)
	end

	local ex: { number }
	local ey: { number }

	if ea.interpolation == "Cubic" then
		ex, ey = ScalarCurve.parametric(envelope, ei)
	else
		ex, ey = { 0, 1, 0, 0 }, ScalarCurve.coefficients(envelope, ei)
	end

	-- An Envelope linear in normalized time is also cubic in weighted time.
	-- This includes constant Envelope and avoids interval subdivision while
	-- retaining an exact analytic error maximum and its time.
	local shared = true

	for j = 1, 4 do
		if vx[j] ~= ex[j] then
			shared = false
		end
	end

	if
		not shared
		and ex[1] == 0
		and ex[2] == 1
		and ex[3] == 0
		and ex[4] == 0
		and ey[3] == 0
		and ey[4] == 0
	then
		ey = { ey[1] + ey[2] * vx[1], ey[2] * vx[2], ey[2] * vx[3], ey[2] * vx[4] }
		ex = vx
	end

	for j = 1, 4 do
		if vx[j] ~= ex[j] then
			return nil, nil, nil
		end
	end

	local p = {}

	for j = 1, 4 do
		p[j] = vy[j] + sign * ey[j]
	end

	local slope = (n1 - n0) / (right - left)
	p[1] -= n0 + slope * (va.t - left)

	for j = 2, 4 do
		p[j] -= slope * (vb.t - va.t) * vx[j]
	end

	local a = if ScalarCurve.weighted(value, vi)
		then ScalarCurve.parameter(value, vi, left)
		else (left - va.t) / (vb.t - va.t)

	local b = if ScalarCurve.weighted(value, vi)
		then ScalarCurve.parameter(value, vi, right)
		else (right - va.t) / (vb.t - va.t)
	local low, high, u = ScalarCurve.polynomialRange(p, a, b)

	return low, high, va.t + (vb.t - va.t) * ScalarCurve.polynomial(vx, u)
end

function ScalarCurve.bandRange(
	value: Curve?,
	envelope: Curve?,
	constant: number,
	left: number,
	right: number
): (number, number, boolean)
	local v0, v1 =
		if value then ScalarCurve.evaluate(value, left) else constant,
		if value then ScalarCurve.evaluate(value, right) else constant

	local e0, e1 =
		if envelope then ScalarCurve.evaluate(envelope, left) else 0,
		if envelope then ScalarCurve.evaluate(envelope, right) else 0

	local vl, vh, el, eh = 0, 0, 0, 0

	if value then
		vl, vh = ScalarCurve.errorRange(value, left, right, v0, v1)
	end

	if envelope then
		el, eh = ScalarCurve.errorRange(envelope, left, right, e0, e1)
	end

	local low = math.min(v0 - e0, v1 - e1) + vl - eh
	local high = math.max(v0 + e0, v1 + e1) + vh + eh
	local exact = vl == 0 and vh == 0 and el == 0 and eh == 0

	if value and envelope then
		local pairedLow = ScalarCurve.pairRange(value, envelope, left, right, 0, 0, -1)
		local _, pairedHigh = ScalarCurve.pairRange(value, envelope, left, right, 0, 0, 1)
		if pairedLow and pairedHigh then
			low, high, exact = pairedLow, pairedHigh, true
		end

		local emin, emax = ScalarCurve.errorRange(envelope, left, right, 0, 0)
		if emin == emax then
			local vmin, vmax = ScalarCurve.errorRange(value, left, right, 0, 0)
			low, high, exact = vmin - emax, vmax + emax, true
		end
	end

	return math.min(low, v0 - e0, v1 - e1), math.max(high, v0 + e0, v1 + e1), exact
end

function ScalarCurve.range(curve: Curve, left: number, right: number): (number, number)
	if left == right then
		local value = ScalarCurve.evaluate(curve, left)
		return value, value
	end

	local low, high =
		math.min(ScalarCurve.evaluate(curve, left), ScalarCurve.evaluate(curve, right)),
		math.max(ScalarCurve.evaluate(curve, left), ScalarCurve.evaluate(curve, right))

	local cuts = { left }

	for _, key in curve.keys do
		if key.t > left and key.t < right then
			table.insert(cuts, key.t)
		end
	end

	table.insert(cuts, right)

	for i = 1, #cuts - 1 do
		local a, b = ScalarCurve.errorRange(curve, cuts[i], cuts[i + 1], 0, 0)
		low, high = math.min(low, a), math.max(high, b)
	end

	return low, high
end

-- Reparameterize any subinterval as u=0..1. Includes constant extrapolation.
function ScalarCurve.interval(curve: Curve, left: number, right: number, hint: number?): { number }
	local keys = curve.keys
	if #keys == 1 then
		return { keys[1].value, 0, 0, 0 }
	end

	if right <= keys[1].t then
		return { keys[1].value, 0, 0, 0 }
	end

	if left >= keys[#keys].t then
		return { keys[#keys].value, 0, 0, 0 }
	end

	local middle = (left + right) * 0.5
	local i: number

	if hint and keys[hint] and keys[hint + 1] and middle >= keys[hint].t and middle < keys[hint + 1].t then
		i = hint
	else
		i = ScalarCurve.segment(curve, middle)
	end

	local p = ScalarCurve.coefficients(curve, i)
	local h = keys[i + 1].t - keys[i].t
	if left == keys[i].t and right == keys[i + 1].t and ScalarCurve.finite(h) and h > 0 then
		local finite = true

		for j = 1, 4 do
			finite = finite and ScalarCurve.finite(p[j])
		end

		if finite then
			return p
		end
	end

	local a, b = (left - keys[i].t) / h, (right - left) / h

	return {
		ScalarCurve.polynomial(p, a),
		b * (p[2] + 2 * p[3] * a + 3 * p[4] * a * a),
		b * b * (p[3] + 3 * p[4] * a),
		b * b * b * p[4],
	}
end

function ScalarCurve.extrema(p: { number }): { number }
	local values = { 0, 1 }

	for _, u in ScalarCurve.roots(3 * p[4], 2 * p[3], p[2]) do
		if u > 0 and u < 1 then
			table.insert(values, u)
		end
	end

	return values
end

return ScalarCurve
