--!strict
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Sources = require(script.Parent.Parent.Shared.curves.ValueSource)

local Constraint = {}

export type Witness = { left: number, right: number, t: number, bound: string }

export type Certificate = {
	status: string,
	work: number,
	message: string?,
	witness: Witness?,
	intervals: { { number } }?,
}

export type Result = {
	limited: boolean,
	fraction: number,
	witness: Witness?,
	contacts: { Witness }?,
	message: string?,
	unchangedRequest: boolean?,
}

type Interval = { number }

local function intervals(source: Types.ValueSource, definition: Types.PropertyDefinition): { Interval }
	local cuts = { definition.domain.min, definition.domain.max }

	for _, curve in source.channels do
		for _, key in curve.keys do
			table.insert(cuts, key.t)
		end
	end

	table.sort(cuts)
	local result: { Interval } = {}

	for i = 1, #cuts - 1 do
		if cuts[i] < cuts[i + 1] then
			table.insert(result, { cuts[i], cuts[i + 1] })
		end
	end

	return result
end

local function polynomialBounds(p: { number }, left: number, right: number): (number, number, number, number)
	local low, high, atLow, atHigh = math.huge, -math.huge, left, right
	local candidates = { 0, 0.5 }

	for _, u in Curve.roots(3 * p[4], 2 * p[3], p[2]) do
		if u > 0 and u < 0.5 then
			table.insert(candidates, u)
		end
	end

	for _, u in candidates do
		local value = Curve.polynomial(p, u)
		if value < low then
			low, atLow = value, left + (right - left) * u
		end

		if value > high then
			high, atHigh = value, left + (right - left) * u
		end
	end

	return low, high, atLow, atHigh
end

-- Build both orientations from endpoint values/slopes, rather than reversing
-- the expanded polynomial. This preserves tiny violations near a zero endpoint.
local function oriented(
	curve: Types.ScalarCurve?,
	constant: number,
	a: number,
	b: number,
	reverse: boolean
): { number }
	if not curve or #curve.keys == 1 then
		return { if curve then curve.keys[1].value else constant, 0, 0, 0 }
	end

	local keys = curve.keys
	if b <= keys[1].t or a >= keys[#keys].t then
		return { Curve.evaluate(curve, (a + b) / 2), 0, 0, 0 }
	end

	local i = Curve.segment(curve, (a + b) / 2)
	local l, r = keys[i], keys[i + 1]
	if l.interpolation == "Constant" then
		return { l.value, 0, 0, 0 }
	end

	local first, last = if reverse then r.value else l.value, if reverse then l.value else r.value
	local h = r.t - l.t
	local start = if reverse then (r.t - b) / h else (a - l.t) / h
	local length = (b - a) / h

	if l.interpolation == "Linear" then
		return { first + (last - first) * start, (last - first) * length, 0, 0 }
	end

	local m0 = (if reverse then -Curve.slope(curve, i + 1, false) else Curve.slope(curve, i, true)) * h
	local m1 = (if reverse then -Curve.slope(curve, i, true) else Curve.slope(curve, i + 1, false)) * h
	local p = { first, m0, 3 * (last - first) - 2 * m0 - m1, 2 * (first - last) + m0 + m1 }

	return {
		Curve.polynomial(p, start),
		length * (p[2] + 2 * p[3] * start + 3 * p[4] * start * start),
		length * length * (p[3] + 3 * p[4] * start),
		length ^ 3 * p[4],
	}
end

-- Extrema/interval enclosures certify acceptance. Samples only establish
-- counterexamples; a failed proof budget never means a physical limit.
function Constraint.certify(
	source: Types.ValueSource,
	definition: Types.PropertyDefinition,
	checkpoint: (() -> ())?,
	ranges: { Interval }?
): Certificate
	-- Property bounds project the output; raw tangents may overshoot. The raw
	-- certificate still proves finite values and a nonnegative Envelope.
	definition = table.clone(definition)
	definition.keepInRange = false
	local stack: { Interval } = if ranges then table.clone(ranges) else intervals(source, definition)
	local fullIntervals = if ranges == nil then table.clone(stack) else nil
	local center, envelope = source.channels.value, source.channels.envelope
	local work = 0
	local function invalid(a: number, b: number, t: number, bound: string): Certificate
		return { status = "Invalid", work = work, witness = { left = a, right = b, t = t, bound = bound } }
	end

	while #stack > 0 do
		if checkpoint then
			checkpoint()
		end

		work += 1
		if work > 16384 then
			return {
				status = "Unproven",
				work = work,
				message = "Envelope bounds could not be verified within the work budget.",
			}
		end

		local interval = table.remove(stack) :: Interval
		local a, b = interval[1], interval[2]
		local weighted = false

		for _, curve in { center, envelope } do
			if curve and #curve.keys > 1 then
				weighted = weighted or Curve.weighted(curve, Curve.segment(curve, (a + b) / 2))
			end
		end

		for _, t in { a, (a + b) / 2, b } do
			local value = if center then Curve.evaluate(center, t) else source.constant or 0
			local amount = if envelope then Curve.evaluate(envelope, t) else 0
			if not Curve.finite(value) or not Curve.finite(amount) then
				return {
					status = "Unproven",
					work = work,
					message = "Envelope verification exceeded the numeric range.",
				}
			end

			if amount < 0 then
				return invalid(a, b, t, "Envelope")
			end

			if value - amount < (ValueRange.minimum(definition) or -math.huge) then
				return invalid(a, b, t, "Minimum")
			end

			if value + amount > (ValueRange.maximum(definition) or math.huge) then
				return invalid(a, b, t, "Maximum")
			end
		end

		local low, high, atLow, atHigh, envLow, exact

		if not weighted then
			low, high, envLow, atLow, atHigh = math.huge, -math.huge, math.huge, a, a

			for _, reverse in { false, true } do
				local v = oriented(center, source.constant or 0, a, b, reverse)
				local e = oriented(envelope, 0, a, b, reverse)
				local minus, plus = {}, {}

				for j = 1, 4 do
					minus[j], plus[j] = v[j] - e[j], v[j] + e[j]
				end

				local start, finish = if reverse then b else a, if reverse then a else b
				local lowerValue, _lowerHigh, lowerAt = polynomialBounds(minus, start, finish)
				local _upperLow, upper, _upperAt, atUpper = polynomialBounds(plus, start, finish)

				if lowerValue < low then
					low, atLow = lowerValue, lowerAt
				end

				if upper > high then
					high, atHigh = upper, atUpper
				end

				envLow = math.min(envLow, polynomialBounds(e, start, finish))
			end

			exact = true
		else
			low, high, exact = Curve.bandRange(center, envelope, source.constant or 0, a, b)
			envLow = if envelope then Curve.errorRange(envelope, a, b, 0, 0) else 0
			atLow, atHigh = (a + b) / 2, (a + b) / 2
		end

		if not Curve.finite(low) or not Curve.finite(high) or not Curve.finite(envLow) then
			return {
				status = "Unproven",
				work = work,
				message = "Envelope verification exceeded the numeric range.",
			}
		end

		if envLow < 0 then
			return invalid(a, b, (a + b) / 2, "Envelope")
		end

		local below = low < (ValueRange.minimum(definition) or -math.huge)
		local above = high > (ValueRange.maximum(definition) or math.huge)
		if (below or above) and exact then
			return invalid(a, b, if below then atLow else atHigh, if below then "Minimum" else "Maximum")
		end

		if below or above then
			if b - a < 1e-13 then
				return {
					status = "Unproven",
					work = work,
					message = "Envelope bounds could not be certified near a time boundary.",
				}
			end

			local mid = (a + b) / 2
			table.insert(stack, { a, mid })
			table.insert(stack, { mid, b })
		end
	end

	return { status = "Valid", work = work, intervals = fullIntervals }
end

-- Feedback inspects only a proven accepted result. It does not certify data.
-- A stationary boundary is ignored unless the requested edit pushed across it.
local function contacts(
	accepted: Types.ValueSource,
	requested: Types.ValueSource,
	definition: Types.PropertyDefinition,
	precision: number?,
	checkpoint: (() -> ())?,
	ranges: { Interval }?,
	fallback: Witness?,
	second: Witness?
): { Witness }
	local best: { [string]: { gap: number, witness: Witness } } = {}
	local v, e = accepted.channels.value, accepted.channels.envelope

	local function values(source: Types.ValueSource, t: number): (number, number)
		return if source.channels.value
			then Curve.evaluate(source.channels.value, t)
			else source.constant or 0,
			if source.channels.envelope then Curve.evaluate(source.channels.envelope, t) else 0
	end

	local function inspect(a: number, b: number, t: number)
		local value, amount = values(accepted, t)
		local wanted, wantedAmount = values(requested, t)

		for _, bound in { "Minimum", "Maximum", "Envelope" } do
			local gap = if bound == "Minimum"
				then value - amount - (ValueRange.minimum(definition) or -math.huge)
				else if bound == "Maximum"
					then (ValueRange.maximum(definition) or math.huge) - value - amount
					else amount

			local pushed = if bound == "Minimum"
				then wanted - wantedAmount - (ValueRange.minimum(definition) or -math.huge)
				else if bound == "Maximum"
					then (ValueRange.maximum(definition) or math.huge) - wanted - wantedAmount
					else wantedAmount

			local tolerance =
				math.max((precision or 1e-6) * 4, 1e-10 * math.max(1, math.abs(value), math.abs(amount)))
			if
				pushed < 0
				and gap >= -tolerance
				and gap <= tolerance
				and (not best[bound] or gap < best[bound].gap)
			then
				best[bound] = { gap = gap, witness = { left = a, right = b, t = t, bound = bound } }
			end
		end
	end

	local spans: { Interval } = ranges or intervals(accepted, definition)
	for _, interval in spans do
		if checkpoint then
			checkpoint()
		end

		local a, b = interval[1], interval[2]
		inspect(a, b, a)
		inspect(a, b, (a + b) / 2)
		inspect(a, b, b)

		local weighted = (v and #v.keys > 1 and Curve.weighted(v, Curve.segment(v, (a + b) / 2)))
			or (e and #e.keys > 1 and Curve.weighted(e, Curve.segment(e, (a + b) / 2)))
		if not weighted then
			for _, reverse in { false, true } do
				local p, q = oriented(v, accepted.constant or 0, a, b, reverse), oriented(e, 0, a, b, reverse)

				for _, sign in { -1, 1 } do
					local band =
						{ p[1] + sign * q[1], p[2] + sign * q[2], p[3] + sign * q[3], p[4] + sign * q[4] }

					local _, _, atLow, atHigh =
						polynomialBounds(band, if reverse then b else a, if reverse then a else b)
					inspect(a, b, atLow)
					inspect(a, b, atHigh)
				end
			end
		elseif v and e then
			local low, high = Curve.bandRange(v, e, accepted.constant or 0, a, b)
			for _, baseline in
				{ low - math.max(1, math.abs(low) * 1e-6), high + math.max(1, math.abs(high) * 1e-6) }
			do
				for _, sign in { -1, 1 } do
					local _, _, at = Curve.pairRange(v, e, a, b, baseline, baseline, sign)
					if at then
						inspect(a, b, at)
					end
				end
			end
		end
	end

	if fallback then
		inspect(fallback.left, fallback.right, fallback.t)
	end

	if second then
		inspect(second.left, second.right, second.t)
	end

	local result: { Witness } = {}

	for _, bound in { "Minimum", "Maximum", "Envelope" } do
		if best[bound] and #result < 2 then
			table.insert(result, best[bound].witness)
		end
	end

	if #result == 0 and fallback then
		table.insert(result, fallback)
	end

	return result
end

local function affected(
	base: Types.Document,
	requested: Types.Document,
	definition: Types.PropertyDefinition,
	knownIntervals: { Interval }?
): { Interval }?
	local oldValue, value = base.source.channels.value, requested.source.channels.value
	local oldEnvelope, envelope = base.source.channels.envelope, requested.source.channels.envelope

	-- solve already proved the centre unchanged, or rebuilt base with this
	-- exact centre before clamping Envelope. Its private interval scan reuses that proof.
	if not oldValue or not value or not envelope then
		return nil
	end

	if oldEnvelope and #oldEnvelope.keys ~= #envelope.keys then
		return nil
	end

	local spans = {}

	for i, key in envelope.keys do
		local old = if oldEnvelope then oldEnvelope.keys[i] else nil
		if old and (old.id ~= key.id or old.t ~= key.t) then
			return nil
		end

		if
			not old
			or key.value ~= old.value
			or key.inSlope ~= old.inSlope
			or key.outSlope ~= old.outSlope
			or key.tangent ~= old.tangent
			or key.interpolation ~= old.interpolation
			or key.weighted ~= old.weighted
			or key.inWeight ~= old.inWeight
			or key.outWeight ~= old.outWeight
		then
			-- Auto slopes at both neighboring keys depend on this value. Their
			-- incident intervals, including one-sided endpoint slopes, all belong.
			table.insert(spans, {
				if i <= 2 then definition.domain.min else envelope.keys[math.max(1, i - 2)].t,
				if i >= #envelope.keys - 1
					then definition.domain.max
					else envelope.keys[math.min(#envelope.keys, i + 2)].t,
			})
		end
	end

	local result: { Interval } = {}

	-- Equal centre and matching Envelope times above prove the same interval grid.
	for _, interval in knownIntervals or intervals(requested.source, definition) do
		for _, span in spans do
			if interval[2] >= span[1] and interval[1] <= span[2] then
				table.insert(result, interval)
				break
			end
		end
	end

	return result
end

-- Freeze the other sides of Auto tangents before repairing an invalid span.
-- Nonnegative Bezier ordinates certify both weighted and unweighted spans.
function Constraint.repairEnvelope(envelope: Types.ScalarCurve, first: number?, last: number?): boolean
	local keys = envelope.keys
	for i = first or 1, last or #keys - 1 do
		local left, right = keys[i], keys[i + 1]
		if
			left.interpolation == "Cubic"
			and left.value >= 0
			and right.value >= 0
			and Curve.errorRange(envelope, left.t, right.t, 0, 0) < 0
		then
			local leftIn, rightOut = Curve.slope(envelope, i, false), Curve.slope(envelope, i + 1, true)
			local leftOut, rightIn = Curve.slope(envelope, i, true), Curve.slope(envelope, i + 1, false)
			left.tangent, left.inSlope, left.outSlope = "Broken", leftIn, math.max(0, leftOut)
			right.tangent, right.inSlope, right.outSlope = "Broken", math.min(0, rightIn), rightOut
		end
	end

	for _, key in keys do
		if key.value < 0 then
			return false
		end
	end

	return true
end

local function sameTimes(center: Types.ScalarCurve, envelope: Types.ScalarCurve): boolean
	if #center.keys ~= #envelope.keys then
		return false
	end

	for i, key in center.keys do
		if key.id ~= envelope.keys[i].id or key.t ~= envelope.keys[i].t then
			return false
		end
	end

	return true
end

-- Tells whether anything other than the Envelope values and slopes was edited.
local function shapeChanged(
	base: Types.ValueSource,
	center: Types.ScalarCurve,
	envelope: Types.ScalarCurve
): boolean
	local shaped = not Sources.same(
		{ kind = "Curve", channels = { value = base.channels.value } },
		{ kind = "Curve", channels = { value = center } }
	)

	local oldBand = base.channels.envelope
	if oldBand then
		for i, key in envelope.keys do
			local old = oldBand.keys[i]
			shaped = shaped
				or not old
				or key.id ~= old.id
				or key.t ~= old.t
				or key.interpolation ~= old.interpolation
				or key.tangent ~= old.tangent
				or key.weighted ~= old.weighted
				or key.inWeight ~= old.inWeight
				or key.outWeight ~= old.outWeight
		end
	end

	return shaped or (oldBand ~= nil and #oldBand.keys ~= #envelope.keys)
end

function Constraint.solve(
	base: Types.Document,
	requested: Types.Document,
	definition: Types.PropertyDefinition,
	checkpoint: (() -> ())?,
	precision: number?,
	baseline: Certificate?
): (Types.Document?, Result)
	local candidate = Sources.copyDocument(requested)
	local center, envelope = candidate.source.channels.value, candidate.source.channels.envelope
	if not center or not envelope then
		return nil,
			{ limited = false, fraction = 0, message = "Envelope verification requires scalar channels." }
	end

	if not sameTimes(center, envelope) then
		return nil, { limited = false, fraction = 0, message = "Scalar channels use different key grids." }
	end

	local shaped = shapeChanged(base.source, center, envelope)
	local oldEnvelope = base.source.channels.envelope
	local oldKeys: { [string]: Types.Key } = {}

	if oldEnvelope then
		for _, key in oldEnvelope.keys do
			oldKeys[key.id] = key
		end
	end

	local propertyLow, propertyHigh = ValueRange.limits(definition)
	local magnitude, coarse = 0, false
	local coarseWitness: Witness? = nil

	for i, key in envelope.keys do
		local value = center.keys[i]
		local oldKey = oldKeys[key.id]
		local old = if oldKey
			then oldKey.value
			else if oldEnvelope then Curve.evaluate(oldEnvelope, key.t) else 0

		local maximum = math.max(
			0,
			math.min(value.value - (propertyLow or -math.huge), (propertyHigh or math.huge) - value.value)
		)
		local applied = if key.value ~= old then math.clamp(key.value, 0, maximum) else key.value
		coarse = coarse or applied ~= key.value

		if applied ~= key.value then
			coarseWitness = {
				left = key.t,
				right = key.t,
				t = key.t,
				bound = if key.value < 0
					then "Envelope"
					else if value.value - (propertyLow or -math.huge)
							<= (propertyHigh or math.huge) - value.value
						then "Minimum"
						else "Maximum",
			}
		end

		key.value = applied
		magnitude = math.max(
			magnitude,
			math.abs(key.value - old),
			math.abs(key.inSlope - (if oldKey then oldKey.inSlope else 0))
				* (definition.domain.max - definition.domain.min),
			math.abs(key.outSlope - (if oldKey then oldKey.outSlope else 0))
				* (definition.domain.max - definition.domain.min)
		)
	end

	local baseProof = if shaped
		then nil
		else baseline or Constraint.certify(base.source, definition, checkpoint)

	local ranges = if baseProof and baseProof.status == "Valid"
		then affected(base, candidate, definition, baseProof.intervals)
		else nil
	local wanted = Constraint.certify(candidate.source, definition, checkpoint, ranges)
	if wanted.status == "Valid" then
		if not shaped and not oldEnvelope and magnitude == 0 then
			candidate = Sources.copyDocument(base)
		end

		return candidate,
			{
				limited = coarse,
				fraction = 1,
				unchangedRequest = not coarse and not (not shaped and not oldEnvelope and magnitude == 0),
				witness = coarseWitness,
				contacts = if coarse
					then contacts(
						candidate.source,
						requested.source,
						definition,
						precision,
						checkpoint,
						ranges,
						coarseWitness
					)
					else nil,
			}
	end

	if wanted.status == "Unproven" then
		return nil, { limited = false, fraction = 0, message = wanted.message }
	end

	if shaped then
		if
			Constraint.repairEnvelope(envelope)
			and Constraint.certify(candidate.source, definition, checkpoint).status == "Valid"
		then
			return candidate, { limited = true, fraction = 1, witness = wanted.witness }
		end

		return nil, { limited = false, fraction = 0, message = "The shaped Envelope could not be certified." }
	end

	if not baseProof or baseProof.status ~= "Valid" then
		return nil,
			{
				limited = false,
				fraction = 0,
				message = "The starting Envelope is outside its bounds; a valid repair is required.",
			}
	end

	local lower, upper = 0, 1
	local best = Sources.copyDocument(base)
	local witness = wanted.witness
	local rejected = candidate

	for _ = 1, 24 do
		if checkpoint then
			checkpoint()
		end

		if (upper - lower) * magnitude <= (precision or 1e-6) then
			break
		end

		local alpha = (lower + upper) / 2
		local trial = Sources.copyDocument(candidate)
		for _, key in trial.source.channels.envelope.keys do
			local oldValue, oldIn, oldOut = 0, 0, 0
			local oldKey = oldKeys[key.id]
			if oldKey then
				oldValue, oldIn, oldOut = oldKey.value, oldKey.inSlope, oldKey.outSlope
			elseif oldEnvelope then
				oldValue = Curve.evaluate(oldEnvelope, key.t)
			end

			key.value = oldValue + (key.value - oldValue) * alpha
			key.inSlope = oldIn + (key.inSlope - oldIn) * alpha
			key.outSlope = oldOut + (key.outSlope - oldOut) * alpha
		end

		local proof = Constraint.certify(trial.source, definition, checkpoint, ranges)
		if proof.status == "Valid" then
			lower, best = alpha, trial
		elseif proof.status == "Unproven" then
			return nil, { limited = false, fraction = lower, message = proof.message }
		else
			upper, witness, rejected = alpha, proof.witness, trial
		end
	end

	local second: Witness? = nil

	if witness and propertyLow ~= nil and propertyHigh ~= nil then
		local other = table.clone(definition)

		if witness.bound == "Minimum" then
			other.minimum = nil
		elseif witness.bound == "Maximum" then
			other.maximum = nil
		end

		if witness.bound == "Minimum" or witness.bound == "Maximum" then
			-- Inspect the nearest rejected trial with the first boundary omitted.
			-- This locates a simultaneous second boundary even when the channels
			-- use different weighted time parameterizations. Acceptance above is unchanged.
			local proof = Constraint.certify(rejected.source, other, checkpoint, ranges)
			if proof.status == "Invalid" and proof.witness and proof.witness.bound ~= witness.bound then
				second = proof.witness
			end
		end
	end

	return best,
		{
			limited = true,
			fraction = lower,
			witness = witness,
			contacts = contacts(
				best.source,
				requested.source,
				definition,
				precision,
				checkpoint,
				ranges,
				witness,
				second
			),
		}
end

return Constraint
