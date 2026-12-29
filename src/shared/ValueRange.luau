--!strict
-- Shared authoring/output projection. Documents and tangent data remain immutable.
local Types = require(script.Parent.Types)
local Curve = require(script.Parent.curves.ScalarCurve)
local Polynomials = require(script.Parent.curves.CurvePolynomials)

local Range = {}
function Range.limits(definition: Types.PropertyDefinition, keepInRange: boolean?): (number?, number?)
	local keep = if keepInRange == nil then definition.keepInRange ~= false else keepInRange
	if not keep then
		return nil, nil
	end

	return definition.minimum, definition.maximum
end

function Range.minimum(definition: Types.PropertyDefinition): number?
	local low = Range.limits(definition)
	return low
end

function Range.maximum(definition: Types.PropertyDefinition): number?
	local _, high = Range.limits(definition)
	return high
end

function Range.active(definition: Types.PropertyDefinition): boolean
	local low, high = Range.limits(definition)
	return definition.valueType == "Scalar" and (low ~= nil or high ~= nil)
end

function Range.clamp(value: number, envelope: number, low: number?, high: number?): (number, number)
	local center = math.clamp(value, low or -math.huge, high or math.huge)
	local radius = math.max(0, math.min(envelope, center - (low or -math.huge), (high or math.huge) - center))
	return center, radius
end

function Range.raw(source: Types.ValueSource, t: number): (number, number)
	return if source.kind == "Constant"
		then source.constant or 0
		else Curve.evaluate(source.channels.value, t),
		if source.channels.envelope then Curve.evaluate(source.channels.envelope, t) else 0
end

function Range.sample(
	source: Types.ValueSource,
	t: number,
	definition: Types.PropertyDefinition
): Types.NativePoint
	local value, envelope = Range.raw(source, t)
	local low, high = Range.limits(definition)
	local center, radius = Range.clamp(value, envelope, low, high)

	return { t = t, value = center, envelope = radius }
end

local function constant(p: { number }): boolean
	return p[2] == 0 and p[3] == 0 and p[4] == 0
end

function Range.rawPolynomials(
	source: Types.ValueSource,
	a: number,
	b: number,
	centerOnly: boolean?
): ({ number }, { number }, { number }?)
	local x, y = Polynomials.interval(source.channels.value, a, b)

	if source.kind == "Constant" then
		y = { source.constant or 0, 0, 0, 0 }
	end

	local envelope = source.channels.envelope
	if centerOnly or not envelope then
		return x, y, { 0, 0, 0, 0 }
	end

	local ex, ey = Polynomials.interval(envelope, a, b)

	if constant(y) then
		return ex, y, ey
	end

	local _, aligned = Polynomials.combine(x, { 0, 0, 0, 0 }, ex, ey, 1)
	return x, y, aligned
end

-- Caller splits at contact/switch roots first. On each open piece the projection
-- is one of the original cubics or a constant; weighted time remains parametric.
function Range.polynomial(
	source: Types.ValueSource,
	a: number,
	b: number,
	definition: Types.PropertyDefinition,
	sign: number
): ({ number }?, { number }?)
	local x, center, envelope = Range.rawPolynomials(source, a, b, sign == 0)
	if not envelope then
		return nil, nil
	end

	local low, high = Range.limits(definition)
	local at = Curve.polynomial(center, 0.5)
	if low and at < low then
		center = { low, 0, 0, 0 }
	elseif high and at > high then
		center = { high, 0, 0, 0 }
	end

	if sign == 0 then
		return x, center
	end

	local radius = table.clone(envelope)
	local smallest = Curve.polynomial(radius, 0.5)
	local function choose(candidate: { number })
		local value = Curve.polynomial(candidate, 0.5)
		if value < smallest then
			radius, smallest = candidate, value
		end
	end

	if low then
		local distance = table.clone(center)
		distance[1] -= low
		choose(distance)
	end

	if high then
		local distance = {}

		for i = 1, 4 do
			distance[i] = -center[i]
		end

		distance[1] += high
		choose(distance)
	end

	if smallest < 0 then
		radius = { 0, 0, 0, 0 }
	end

	local result = table.clone(center)

	for i = 1, 4 do
		result[i] += sign * radius[i]
	end

	return x, result
end

function Range.bounds(
	source: Types.ValueSource,
	a: number,
	b: number,
	definition: Types.PropertyDefinition,
	sign: number
): (number, number)
	local value, envelope = source.channels.value, source.channels.envelope
	local vl, vh

	if source.kind == "Constant" then
		vl, vh = source.constant or 0, source.constant or 0
	else
		vl, vh = Curve.range(value, a, b)
	end

	local el, eh = 0, 0

	if envelope then
		el, eh = Curve.range(envelope, a, b)
	end

	if not Curve.finite(vl) or not Curve.finite(vh) or not Curve.finite(el) or not Curve.finite(eh) then
		return -math.huge, math.huge
	end

	local low, high = Range.limits(definition)
	vl = math.clamp(vl, low or -math.huge, high or math.huge)
	vh = math.clamp(vh, low or -math.huge, high or math.huge)
	el = math.max(0, math.min(el, vl - (low or -math.huge), (high or math.huge) - vh))
	eh = math.max(0, math.min(eh, vh - (low or -math.huge), (high or math.huge) - vl))

	local first, last = vl, vh

	if sign == 1 then
		first, last = vl + el, vh + eh
	elseif sign == -1 then
		first, last = vl - eh, vh - el
	end

	return math.clamp(first, low or -math.huge, high or math.huge),
		math.clamp(last, low or -math.huge, high or math.huge)
end

-- Error against each channel's own endpoint line retains correlation even when
-- the two weighted time parameterizations differ.
function Range.channelError(
	source: Types.ValueSource,
	channel: string,
	a: number,
	b: number,
	n0: number,
	n1: number
): (number, number)
	local curve = source.channels[channel]
	if curve then
		return Curve.errorRange(curve, a, b, n0, n1)
	end

	local value = if channel == "value" then source.constant or 0 else 0
	return math.min(value - n0, value - n1), math.max(value - n0, value - n1)
end

function Range.rawBandBounds(source: Types.ValueSource, a: number, b: number, sign: number): (number, number)
	local _, y, e = Range.rawPolynomials(source, a, b, sign == 0)
	if e then
		local p = table.clone(y)

		for i = 1, 4 do
			p[i] += sign * e[i]
		end

		local low, high = math.huge, -math.huge

		for _, u in Curve.extrema(p) do
			local v = Curve.polynomial(p, u)
			low, high = math.min(low, v), math.max(high, v)
		end

		return low, high
	end

	local v0, e0 = Range.raw(source, a)
	local v1, e1 = Range.raw(source, b)
	local vl, vh = Range.channelError(source, "value", a, b, v0, v1)
	local el, eh = Range.channelError(source, "envelope", a, b, e0, e1)
	local first, last = v0 + sign * e0, v1 + sign * e1

	return math.min(first, last) + vl + math.min(sign * el, sign * eh),
		math.max(first, last) + vh + math.max(sign * el, sign * eh)
end

-- A proved affine branch of the symmetric projection. nil means subdivide;
-- midpoint samples alone are never used to certify an independent time curve.
function Range.affine(
	source: Types.ValueSource,
	a: number,
	b: number,
	definition: Types.PropertyDefinition,
	sign: number
): (number?, number?, number?)
	local low, high = Range.limits(definition)
	local vl, vh = Range.rawBandBounds(source, a, b, 0)
	if low and vh <= low then
		return 0, 0, low
	end

	if high and vl >= high then
		return 0, 0, high
	end

	if vl < (low or -math.huge) or vh > (high or math.huge) then
		return nil, nil, nil
	end

	if sign == 0 then
		return 1, 0, 0
	end

	local el, eh = 0, 0

	if source.channels.envelope then
		el, eh = Curve.range(source.channels.envelope, a, b)
	end

	if eh <= 0 then
		return 1, 0, 0
	end

	local ml, mh = Range.rawBandBounds(source, a, b, -1)
	local pl, ph = Range.rawBandBounds(source, a, b, 1)
	if el >= 0 and ml >= (low or -math.huge) and ph <= (high or math.huge) then
		return 1, sign, 0
	end

	if low and mh <= low and (not high or vh <= (low + high) / 2) then
		return 1 + sign, 0, -sign * low
	end

	if high and pl >= high and (not low or vl >= (low + high) / 2) then
		return 1 - sign, 0, sign * high
	end

	return nil, nil, nil
end

function Range.errorBounds(
	source: Types.ValueSource,
	a: number,
	b: number,
	definition: Types.PropertyDefinition,
	sign: number,
	n0: number,
	n1: number
): (number, number)
	local alpha, beta, gamma = Range.affine(source, a, b, definition, sign)
	if alpha and beta and gamma then
		local v0, e0 = Range.raw(source, a)
		local v1, e1 = Range.raw(source, b)
		local vl, vh = Range.channelError(source, "value", a, b, v0, v1)
		local el, eh = Range.channelError(source, "envelope", a, b, e0, e1)
		local first, last = alpha * v0 + beta * e0 + gamma - n0, alpha * v1 + beta * e1 + gamma - n1

		return math.min(first, last) + math.min(alpha * vl, alpha * vh) + math.min(beta * el, beta * eh),
			math.max(first, last) + math.max(alpha * vl, alpha * vh) + math.max(beta * el, beta * eh)
	end

	local low, high = Range.bounds(source, a, b, definition, sign)
	return low - math.max(n0, n1), high - math.min(n0, n1)
end

function Range.outsideKeys(
	doc: Types.Document,
	definition: Types.PropertyDefinition
): (number, { [string]: boolean })
	local low, high = Range.limits(definition, true)
	local found: { [string]: boolean } = {}
	local count = 0

	if low == nil and high == nil then
		return count, found
	end

	local function outside(value: number, envelope: number): boolean
		return envelope < 0
			or value - envelope < (low or -math.huge)
			or value + envelope > (high or math.huge)
	end

	if doc.source.kind == "Constant" and outside(doc.source.constant or 0, 0) then
		found.constant = true
		count += 1
	end

	local values: { [number]: number } = {}
	local envelopes: { [number]: number } = {}

	for name, curve in doc.source.channels do
		local known = if name == "value" then values else if name == "envelope" then envelopes else nil
		if known then
			for _, key in curve.keys do
				known[key.t] = key.value
			end
		end
	end

	for _, curve in doc.source.channels do
		for _, key in curve.keys do
			local value = if doc.source.kind == "Constant" then doc.source.constant or 0 else values[key.t]
			if value == nil then
				value = Curve.evaluate(doc.source.channels.value, key.t)
				values[key.t] = value
			end

			local envelope = envelopes[key.t]
			if envelope == nil then
				envelope = if doc.source.channels.envelope
					then Curve.evaluate(doc.source.channels.envelope, key.t)
					else 0
				envelopes[key.t] = envelope
			end

			if outside(value, envelope) and not found[key.id] then
				found[key.id] = true
				count += 1
			end
		end
	end

	return count, found
end

function Range.moveKeys(doc: Types.Document, definition: Types.PropertyDefinition): Types.Document
	local low, high = Range.limits(definition, true)
	if low == nil and high == nil then
		return doc
	end

	local moved = table.clone(doc)
	local source = table.clone(doc.source)
	moved.source = source
	source.channels = table.clone(source.channels)
	for name, curve in source.channels do
		local copy = table.clone(curve)
		copy.keys = {}

		for _, key in curve.keys do
			table.insert(copy.keys, table.clone(key))
		end

		source.channels[name] = copy
	end

	if source.kind == "Constant" then
		source.constant = math.clamp(source.constant or 0, low or -math.huge, high or math.huge)
	end

	local values = source.channels.value
	if values then
		for _, key in values.keys do
			key.value = math.clamp(key.value, low or -math.huge, high or math.huge)
		end
	end

	local envelope = source.channels.envelope
	if envelope then
		for _, key in envelope.keys do
			local value = if source.kind == "Constant"
				then source.constant or 0
				else Curve.evaluate(values, key.t)
			local _, radius = Range.clamp(value, key.value, low, high)
			key.value = radius
		end
	end

	return moved
end

export type Contact = { t: number, value: number, side: string, sign: number, right: number? }

export type Partition = {
	cuts: { number },
	mandatory: { number },
	contacts: { Contact },
	work: number,
	problem: string?,
	identity: boolean?,
	cacheHit: boolean?,
	identityCuts: { number }?,
	identityIntervals: { [number]: boolean }?,
}

local function unique(values: { number }): { number }
	table.sort(values)
	local out: { number } = {}

	for _, value in values do
		if #out == 0 or value ~= out[#out] then
			table.insert(out, value)
		end
	end

	return out
end

-- The derivative partitions a cubic into monotone intervals. Bisection then
-- isolates every crossing to 1e-9 in its parameter; exact tangent contacts stay.
function Range.roots(p: { number }, level: number, checkpoint: (() -> ())?): ({ number }, number)
	local cuts = unique(Curve.extrema(p))
	local roots: { number } = {}
	local work = 0
	local function at(u: number): number
		work += 1
		if checkpoint and work % 16 == 0 then
			checkpoint()
		end

		return Curve.polynomial(p, u) - level
	end

	local function add(u: number)
		if u > 0 and u < 1 then
			table.insert(roots, u)
		end
	end

	for i = 1, #cuts - 1 do
		local a, b = cuts[i], cuts[i + 1]
		local fa, fb = at(a), at(b)
		if fa == 0 then
			add(a)
		end

		if fb == 0 then
			add(b)
		end

		if (fa < 0 and fb > 0) or (fa > 0 and fb < 0) then
			local left, right = a, b

			for _ = 1, 40 do
				local mid = (left + right) / 2
				local fm = at(mid)
				if fm == 0 then
					left, right = mid, mid
					break
				end

				if (fa < 0 and fm < 0) or (fa > 0 and fm > 0) then
					left, fa = mid, fm
				else
					right = mid
				end

				if right - left <= 1e-9 then
					break
				end
			end

			add((left + right) / 2)
		end
	end

	return unique(roots), work
end

-- A cubic stays in the convex hull of its Bernstein controls. If the entire
-- symmetric band is inside the limits, projection is exactly the raw curve;
-- no interior contact or branch switch can be hidden by this shortcut.
local function insideBand(center: { number }, envelope: { number }, low: number?, high: number?): boolean
	local function controls(p: { number }): { number }
		return { p[1], p[1] + p[2] / 3, p[1] + (2 * p[2] + p[3]) / 3, Curve.polynomial(p, 1) }
	end

	local c, e = controls(center), controls(envelope)

	for i = 1, 4 do
		if
			not Curve.finite(c[i])
			or not Curve.finite(e[i])
			or e[i] < 0
			or c[i] - e[i] < (low or -math.huge)
			or c[i] + e[i] > (high or math.huge)
		then
			return false
		end
	end

	return true
end

local function insideIndependent(
	center: { number },
	envelope: { number },
	low: number?,
	high: number?
): boolean
	local function hull(p: { number }): (number, number)
		local a, b, c, d = p[1], p[1] + p[2] / 3, p[1] + (2 * p[2] + p[3]) / 3, Curve.polynomial(p, 1)
		if not Curve.finite(a) or not Curve.finite(b) or not Curve.finite(c) or not Curve.finite(d) then
			return -math.huge, math.huge
		end

		return math.min(a, b, c, d), math.max(a, b, c, d)
	end

	local vl, vh = hull(center)
	local el, eh = hull(envelope)

	return Curve.finite(vl)
		and Curve.finite(vh)
		and Curve.finite(eh)
		and el >= 0
		and vl - eh >= (low or -math.huge)
		and vh + eh <= (high or math.huge)
end

local function computePartition(
	source: Types.ValueSource,
	inputCuts: { number },
	definition: Types.PropertyDefinition,
	checkpoint: (() -> ())?,
	insideIntervals: { [number]: number }?
): Partition
	local result: Partition = { cuts = table.clone(inputCuts), mandatory = {}, contacts = {}, work = 0 }

	for _, curve in source.channels do
		for _, key in curve.keys do
			table.insert(result.cuts, key.t)
		end
	end

	result.cuts = unique(result.cuts)

	if not Range.active(definition) then
		return result
	end

	local low, high = Range.limits(definition)
	local base = table.clone(result.cuts)
	local authored: { [number]: boolean } = {}

	for _, t in base do
		authored[t] = true
	end

	local contactRoots: { Contact } = {}
	local function addPolynomial(
		x: { number },
		p: { number },
		limit: number,
		accept: ((number) -> boolean)?,
		contactSign: number?
	)
		for _, coefficient in p do
			if not Curve.finite(coefficient) then
				result.problem = "Curve polynomial exceeds the numeric range"
				return
			end
		end

		local roots, work = Range.roots(p, limit, checkpoint)
		result.work += work

		for _, u in roots do
			if not accept or accept(u) then
				local t = Curve.polynomial(x, u)
				table.insert(result.cuts, t)

				if contactSign ~= nil then
					local c, e = Range.raw(source, t)
					local relevant = contactSign == 0
						or (contactSign == -1 and limit == low and c >= (low or -math.huge) - 1e-8 and c <= (high or math.huge) + 1e-8 and (high or math.huge) - c >= e - 1e-8)
						or (
							contactSign == 1
							and limit == high
							and c >= (low or -math.huge) - 1e-8
							and c <= (high or math.huge) + 1e-8
							and c - (low or -math.huge) >= e - 1e-8
						)

					if relevant then
						table.insert(contactRoots, {
							t = t,
							value = limit,
							side = if limit == low then "Minimum" else "Maximum",
							sign = contactSign,
						})
					end
				end
			end
		end
	end

	local safeIntervals: { [number]: boolean } = {}
	result.identityCuts, result.identityIntervals = base, safeIntervals
	local allInside = true

	for i = 1, #base - 1 do
		if checkpoint then
			checkpoint()
		end

		local a, b = base[i], base[i + 1]

		-- NativePreview already proves these same Bernstein controls during validity.
		if insideIntervals and insideIntervals[a] == b then
			safeIntervals[i] = true
			continue
		end

		local x, center, envelope = Range.rawPolynomials(source, a, b)
		local independentInside = false

		if not envelope then
			local _, ey = Polynomials.interval(source.channels.envelope, a, b)
			independentInside = insideIndependent(center, ey, low, high)
		end

		if independentInside or (envelope and insideBand(center, envelope, low, high)) then
			safeIntervals[i] = true
			continue
		end

		allInside = false

		if envelope then
			for _, sign in { -1, 0, 1 } do
				local p = table.clone(center)

				for j = 1, 4 do
					p[j] += sign * envelope[j]
				end

				if low then
					addPolynomial(x, p, low, nil, sign)
				end

				if high then
					addPolynomial(x, p, high, nil, sign)
				end
			end

			if low and high then
				local half = (high - low) / 2
				local _, maximum = Curve.polynomialRange(envelope)
				if maximum >= half then
					addPolynomial(x, center, (low + high) / 2, function(u)
						return Curve.polynomial(envelope, u) >= half
					end)
				end
			end

			addPolynomial(x, envelope, 0)
		else
			-- Independent weighted times have no common polynomial parameter. Exact
			-- component enclosures isolate their contacts; the compiler keeps its own
			-- conservative error proof across these cuts.
			local cx, cy = Range.rawPolynomials(source, a, b, true)

			if low then
				addPolynomial(cx, cy, low, nil, 0)
			end

			if high then
				addPolynomial(cx, cy, high, nil, 0)
			end

			if low and high then
				addPolynomial(cx, cy, (low + high) / 2, function(u)
					local _, e = Range.raw(source, Curve.polynomial(cx, u))
					return e >= (high - low) / 2
				end)
			end

			local value, band = source.channels.value, source.channels.envelope
			local ex, ey = Polynomials.interval(band, a, b)
			addPolynomial(ex, ey, 0)

			local work = 0
			local function isolate(l: number, r: number, sign: number, limit: number, depth: number)
				work += 1
				result.work += 1

				if checkpoint and work % 16 == 0 then
					checkpoint()
				end

				if work > 16384 then
					result.problem = "Native approximation exceeds tolerance (contact proof work budget)"
					return
				end

				local vl, vh = Curve.range(value, l, r)
				local el, eh = Curve.range(band, l, r)
				local first, last =
					if sign == 1 then vl + el else vl - eh, if sign == 1 then vh + eh else vh - el
				if first > limit or last < limit then
					return
				end

				if last - first <= 1e-12 * math.max(1, math.abs(limit)) then
					return
				end

				if r - l <= (b - a) * 1e-9 or depth >= 40 then
					table.insert(result.cuts, (l + r) / 2)
					return
				end

				local mid = (l + r) / 2
				isolate(l, mid, sign, limit, depth + 1)

				if not result.problem then
					isolate(mid, r, sign, limit, depth + 1)
				end
			end

			if low then
				isolate(a, b, -1, low, 0)
			end

			if high and not result.problem then
				isolate(a, b, 1, high, 0)
			end
		end

		if result.problem then
			return result
		end
	end

	if allInside then
		result.identity = true
		return result
	end

	result.cuts = unique(result.cuts)

	type Plateau = { left: number, right: number, sign: number, side: string, value: number }

	local runs: { [string]: Plateau } = {}
	local completed: { Plateau } = {}
	local function finish(key: string)
		local run = runs[key]
		if run then
			table.insert(completed, run)
			runs[key] = nil
		end
	end

	local baseIndex = 1

	for i = 1, #result.cuts - 1 do
		while baseIndex < #base - 1 and base[baseIndex + 1] <= result.cuts[i] do
			baseIndex += 1
		end

		if safeIntervals[baseIndex] then
			continue
		end

		if checkpoint and i % 16 == 0 then
			checkpoint()
		end

		local a, b = result.cuts[i], result.cuts[i + 1]
		local active: { [string]: boolean } = {}

		for _, sign in { -1, 0, 1 } do
			local x, y = Range.polynomial(source, a, b, definition, sign)
			local _rawTime, ry, re = Range.rawPolynomials(source, a, b, sign == 0)
			if x and y and re then
				local raw = table.clone(ry)

				for j = 1, 4 do
					raw[j] += sign * re[j]
				end

				local rawLow, rawHigh = Curve.polynomialRange(raw)

				for _, side in { "Minimum", "Maximum" } do
					local limit = if side == "Minimum" then low else high
					local clipped = if side == "Minimum"
						then (low ~= nil and rawLow < low - 1e-12)
						else (high ~= nil and rawHigh > high + 1e-12)
					if
						limit
						and clipped
						and math.abs(y[1] - limit) <= 1e-10
						and math.abs(y[2]) + math.abs(y[3]) + math.abs(y[4]) <= 1e-10
					then
						local key = tostring(sign) .. side
						active[key] = true
						local run = runs[key]
						if run and run.right == a then
							run.right = b
						else
							finish(key)
							runs[key] = { left = a, right = b, sign = sign, side = side, value = limit }
						end
					end
				end
			else
				-- Independent-time plateaus still have rigorous constant range enclosures.
				for _, side in { "Minimum", "Maximum" } do
					local limit = if side == "Minimum" then low else high
					local l, h = Range.bounds(source, a, b, definition, sign)
					local margin = math.min((b - a) * 1e-6, 1e-8)
					local alpha, beta, gamma = Range.affine(source, a + margin, b - margin, definition, sign)
					if alpha == 0 and beta == 0 and gamma then
						l, h = gamma, gamma
					end

					local rv, re0 = Range.raw(source, (a + b) / 2)
					local raw = rv + sign * re0
					local clipped = limit ~= nil and (if side == "Minimum" then raw < limit else raw > limit)
					if limit and clipped and l == limit and h == limit then
						local key = tostring(sign) .. side
						active[key] = true
						local run = runs[key]
						if run and run.right == a then
							run.right = b
						else
							finish(key)
							runs[key] = { left = a, right = b, sign = sign, side = side, value = limit }
						end
					end
				end
			end
		end

		for key in runs do
			if not active[key] then
				finish(key)
			end
		end
	end

	for key in runs do
		finish(key)
	end

	for _, run in completed do
		table.insert(result.mandatory, run.left)
		table.insert(result.mandatory, run.right)

		table.insert(
			result.contacts,
			{ t = run.left, value = run.value, side = run.side, sign = run.sign, right = run.right }
		)
	end

	-- Every actual piece switch is mandatory too, including an isolated touch.
	-- Comparing derivatives on both sides avoids adding inactive Envelope roots.
	for i = 2, #result.cuts - 1 do
		local t = result.cuts[i]
		if authored[t] then
			continue
		end

		for _, sign in { -1, 0, 1 } do
			local lx, ly = Range.polynomial(source, result.cuts[i - 1], t, definition, sign)
			local rx, ry = Range.polynomial(source, t, result.cuts[i + 1], definition, sign)
			if lx and ly and rx and ry then
				local ld = (ly[2] + 2 * ly[3] + 3 * ly[4]) / (lx[2] + 2 * lx[3] + 3 * lx[4])
				local rd = ry[2] / rx[2]
				if
					Curve.finite(ld)
					and Curve.finite(rd)
					and math.abs(ld - rd) > 1e-7 * math.max(1, math.abs(ld), math.abs(rd))
				then
					table.insert(result.mandatory, t)
					break
				end
			end
		end
	end

	for _, root in contactRoots do
		local inside = false

		for _, run in completed do
			if
				run.sign == root.sign
				and run.side == root.side
				and root.t > run.left
				and root.t < run.right
			then
				inside = true
				break
			end
		end

		if not inside then
			table.insert(result.mandatory, root.t)
		end
	end

	result.mandatory = unique(result.mandatory)
	table.sort(result.contacts, function(a, b)
		if a.t ~= b.t then
			return a.t < b.t
		end

		return math.abs(a.sign) < math.abs(b.sign)
	end)

	return result
end

-- The live preview, graph and certified export share analytic contacts for an
-- immutable revision. Exact primitive snapshots also detect legacy callers that
-- mutate a source without advancing its revision; no hash collision is possible.
type CachedPartition = {
	revision: number,
	low: number?,
	high: number?,
	domainMin: number,
	domainMax: number,
	stamp: { any },
	result: Partition,
}

local partitions: { [Types.ValueSource]: CachedPartition } = {}
setmetatable(partitions, { __mode = "k" })

local function sourceStamp(source: Types.ValueSource): { any }
	local stamp: { any } = { source.kind, source.constant or 0 }
	local names = {}

	for name in source.channels do
		table.insert(names, name)
	end

	table.sort(names)

	for _, name in names do
		local c = source.channels[name]
		table.insert(stamp, name)
		table.insert(stamp, c.domain.min)
		table.insert(stamp, c.domain.max)
		table.insert(stamp, #c.keys)

		for _, k in c.keys do
			local offset = #stamp
			stamp[offset + 1], stamp[offset + 2] = k.t, k.value
			stamp[offset + 3], stamp[offset + 4] = k.interpolation, k.tangent
			stamp[offset + 5], stamp[offset + 6] = k.inSlope, k.outSlope
			stamp[offset + 7] = k.weighted == true
			stamp[offset + 8], stamp[offset + 9] = k.inWeight or 1 / 3, k.outWeight or 1 / 3
		end
	end

	return stamp
end

local function sameSource(stamp: { any }, source: Types.ValueSource): boolean
	if stamp[1] ~= source.kind or stamp[2] ~= (source.constant or 0) then
		return false
	end

	local names = {}

	for name in source.channels do
		table.insert(names, name)
	end

	table.sort(names)
	local offset = 2

	for _, name in names do
		local c = source.channels[name]
		if
			stamp[offset + 1] ~= name
			or stamp[offset + 2] ~= c.domain.min
			or stamp[offset + 3] ~= c.domain.max
			or stamp[offset + 4] ~= #c.keys
		then
			return false
		end

		offset += 4

		for _, k in c.keys do
			if
				stamp[offset + 1] ~= k.t
				or stamp[offset + 2] ~= k.value
				or stamp[offset + 3] ~= k.interpolation
				or stamp[offset + 4] ~= k.tangent
				or stamp[offset + 5] ~= k.inSlope
				or stamp[offset + 6] ~= k.outSlope
				or stamp[offset + 7] ~= (k.weighted == true)
				or stamp[offset + 8] ~= (k.inWeight or 1 / 3)
				or stamp[offset + 9] ~= (k.outWeight or 1 / 3)
			then
				return false
			end

			offset += 9
		end
	end

	return offset == #stamp
end

local function mergedCuts(canonical: { number }, input: { number }): { number }
	for i = 2, #input do
		if input[i] < input[i - 1] then
			input = table.clone(input)
			table.sort(input)
			break
		end
	end

	local result: { number } = {}
	local i, j = 1, 1
	while i <= #canonical or j <= #input do
		local a, b = canonical[i] or math.huge, input[j] or math.huge
		local t = math.min(a, b)

		if a <= b then
			i += 1
		end

		if b <= a then
			j += 1
		end

		if #result == 0 or result[#result] ~= t then
			table.insert(result, t)
		end
	end

	return result
end

function Range.partition(
	source: Types.ValueSource,
	inputCuts: { number },
	definition: Types.PropertyDefinition,
	checkpoint: (() -> ())?,
	revision: number?,
	insideIntervals: { [number]: number }?
): Partition
	if revision == nil or not Range.active(definition) then
		return computePartition(source, inputCuts, definition, checkpoint, insideIntervals)
	end

	local low, high = Range.limits(definition)
	local cached = partitions[source]
	local hit = cached ~= nil
		and cached.revision == revision
		and cached.low == low
		and cached.high == high
		and cached.domainMin == definition.domain.min
		and cached.domainMax == definition.domain.max
		and sameSource(cached.stamp, source)

	if not hit then
		local stamp = sourceStamp(source)
		local result = computePartition(
			source,
			{ definition.domain.min, definition.domain.max },
			definition,
			checkpoint,
			insideIntervals
		)

		cached = {
			revision = revision,
			low = low,
			high = high,
			domainMin = definition.domain.min,
			domainMax = definition.domain.max,
			stamp = stamp,
			result = result,
		}

		if not result.problem and (not checkpoint or sameSource(stamp, source)) then
			partitions[source] = cached
		end
	end

	local result = table.clone((cached :: CachedPartition).result)
	result.cacheHit = hit
	result.cuts = mergedCuts(result.cuts, inputCuts)
	result.mandatory = table.clone(result.mandatory)
	result.identityCuts = if result.identityCuts then table.clone(result.identityCuts) else nil
	result.identityIntervals = if result.identityIntervals then table.clone(result.identityIntervals) else nil
	result.contacts = {}

	for _, contact in (cached :: CachedPartition).result.contacts do
		table.insert(result.contacts, table.clone(contact))
	end

	return result
end

return Range
