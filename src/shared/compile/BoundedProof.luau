--!strict
local Types = require(script.Parent.Parent.Types)
local Curve = require(script.Parent.Parent.curves.ScalarCurve)
local ValueRange = require(script.Parent.Parent.ValueRange)

local Proof = {}

export type Zone = { left: number, right: number }

local LIMIT = 16384

local function values(source: Types.ValueSource, t: number): (number, number)
	return if source.kind == "Constant"
		then source.constant or 0
		else Curve.evaluate(source.channels.value, t),
		if source.channels.envelope then Curve.evaluate(source.channels.envelope, t) else 0
end

function Proof.hasWeighted(source: Types.ValueSource): boolean
	for _, curve in source.channels do
		for i = 1, #curve.keys - 1 do
			if Curve.weighted(curve, i) then
				return true
			end
		end
	end

	return false
end

local function range(
	source: Types.ValueSource,
	channel: string,
	a: number,
	b: number,
	n0: number,
	n1: number
): (number, number)
	local c = source.channels[channel]
	if c then
		return Curve.errorRange(c, a, b, n0, n1)
	end

	local value = if channel == "value" then source.constant or 0 else 0
	return math.min(value - n0, value - n1), math.max(value - n0, value - n1)
end

-- Validity is certified by interval enclosures, not by the samples used to find
-- counterexamples. Subdivision resolves differing time parameterizations.
function Proof.validate(
	source: Types.ValueSource,
	cuts: { number },
	definition: Types.PropertyDefinition,
	checkpoint: (() -> ())?
): (number?, number, string?)
	local stack = {}

	for i = 1, #cuts - 1 do
		table.insert(stack, { cuts[i], cuts[i + 1] })
	end

	local maximum, work = 0, 0

	while #stack > 0 do
		work += 1
		if work > LIMIT then
			return nil, work, "Weighted range proof exceeded its work budget"
		end

		if checkpoint and work % 16 == 0 then
			checkpoint()
		end

		local interval = table.remove(stack) :: { number }
		local a, b = interval[1], interval[2]
		local el, eh = range(source, "envelope", a, b, 0, 0)

		local lower, upper =
			Curve.bandRange(source.channels.value, source.channels.envelope, source.constant or 0, a, b)
		if
			not Curve.finite(lower)
			or not Curve.finite(upper)
			or not Curve.finite(el)
			or not Curve.finite(eh)
		then
			return nil, work, "Curve exceeds the numeric range"
		end

		if el < -1e-8 then
			return nil, work, "Envelope becomes negative between keys"
		end

		for _, t in { a, (a + b) / 2, b } do
			local p = ValueRange.sample(source, t, definition)
			maximum = math.max(maximum, p.value + p.envelope)
		end
	end

	-- A sampled lower bound on the actual maximum makes the tolerance stricter,
	-- never looser, while validity/error themselves use certified enclosures.
	return maximum, work, nil
end

-- Interval proof for a projected curve with independent weighted channels.
-- Known branches use correlated endpoint-line errors; uncertain contacts use
-- conservative projected ranges and are subdivided under the same work limit.
function Proof.measureClipped(
	source: Types.ValueSource,
	cuts: { number },
	nativeAt: (number, number) -> number,
	checkpoint: (() -> ())?,
	zones: { Zone }?,
	precision: number,
	definition: Types.PropertyDefinition
): (number, number, number, boolean)
	local stack = {}

	for i = 1, #cuts - 1 do
		table.insert(stack, { cuts[i], cuts[i + 1] })
	end

	local worst, at, work, lower = 0, 0, 0, 0

	while #stack > 0 do
		work += 1
		if work > LIMIT then
			return math.huge, at, work, false
		end

		if checkpoint and work % 16 == 0 then
			checkpoint()
		end

		local interval = table.remove(stack) :: { number }
		local a, b = interval[1], interval[2]
		local skip = false

		if zones then
			for _, z in zones do
				if a >= z.left and b <= z.right then
					skip = true
					break
				end
			end
		end

		if skip then
			continue
		end

		local bound = 0

		for _, sign in { -1, 0, 1 } do
			local n0, n1 = nativeAt(a, sign), nativeAt(b, sign)
			local low, high = ValueRange.errorBounds(source, a, b, definition, sign, n0, n1)
			bound = math.max(bound, math.abs(low), math.abs(high))
		end

		for _, t in { a, (a + b) / 2, b } do
			local p = ValueRange.sample(source, t, definition)

			for _, sign in { -1, 0, 1 } do
				local err = math.abs(p.value + sign * p.envelope - nativeAt(t, sign))
				if err > lower then
					lower, at = err, t
				end
			end
		end

		if bound > lower + precision and b - a > 1e-13 then
			local mid = (a + b) / 2
			table.insert(stack, { a, mid })
			table.insert(stack, { mid, b })
		else
			worst = math.max(worst, bound)
		end
	end

	return math.max(worst, lower), at, work, true
end

function Proof.measure(
	source: Types.ValueSource,
	cuts: { number },
	nativeAt: (number, number) -> number,
	checkpoint: (() -> ())?,
	zones: { Zone }?,
	precision: number
): (number, number, number, boolean)
	local stack = {}

	for i = 1, #cuts - 1 do
		table.insert(stack, { cuts[i], cuts[i + 1] })
	end

	local worst, at, work, lower = 0, 0, 0, 0

	while #stack > 0 do
		work += 1
		if checkpoint and work % 16 == 0 then
			checkpoint()
		end

		local interval = table.remove(stack) :: { number }
		local a, b = interval[1], interval[2]
		local skip = false

		if zones then
			for _, zone in zones do
				if a >= zone.left and b <= zone.right then
					skip = true
					break
				end
			end
		end

		if skip then
			continue
		end

		local n0, n1 = nativeAt(a, 0), nativeAt(b, 0)
		local e0, e1 = nativeAt(a, 1) - n0, nativeAt(b, 1) - n1
		local vl, vh = range(source, "value", a, b, n0, n1)
		local el, eh = range(source, "envelope", a, b, e0, e1)
		local bound = math.max(
			math.abs(vl),
			math.abs(vh),
			math.abs(vl - el),
			math.abs(vh - eh),
			math.abs(vl + el),
			math.abs(vh + eh),
			math.abs(vl - eh),
			math.abs(vh - el)
		)

		if source.channels.value and source.channels.envelope then
			local pl, ph = Curve.pairRange(
				source.channels.value,
				source.channels.envelope,
				a,
				b,
				nativeAt(a, 1),
				nativeAt(b, 1),
				1
			)

			local ml, mh = Curve.pairRange(
				source.channels.value,
				source.channels.envelope,
				a,
				b,
				nativeAt(a, -1),
				nativeAt(b, -1),
				-1
			)

			if pl and ph and ml and mh then
				bound = math.max(
					math.abs(vl),
					math.abs(vh),
					math.abs(pl),
					math.abs(ph),
					math.abs(ml),
					math.abs(mh)
				)
			end
		end

		for _, t in { a, (a + b) / 2, b } do
			local v, e = values(source, t)

			for _, sign in { -1, 0, 1 } do
				local err = math.abs(v + sign * e - nativeAt(t, sign))
				if err > lower then
					lower, at = err, t
				end
			end
		end

		if bound > lower + precision and b - a > 1e-13 then
			if work >= LIMIT then
				return math.huge, at, work, false
			end

			local mid = (a + b) / 2
			table.insert(stack, { a, mid })
			table.insert(stack, { mid, b })
		else
			worst = math.max(worst, bound)
		end
	end

	return math.max(worst, lower), at, work, true
end

return Proof
