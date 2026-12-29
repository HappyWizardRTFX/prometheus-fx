--!strict
local Types = require(script.Parent.Parent.Types)
local Curve = require(script.Parent.Parent.curves.ScalarCurve)
local Proof = require(script.Parent.BoundedProof)
local ValueRange = require(script.Parent.Parent.ValueRange)

local Compiler = {}
local EPSILON = 1e-8
local MAX_KEYS = 20
local floatBuffer = buffer.create(4)

-- Model the float32 storage of native NumberSequence components before proving
-- error. Very close authored times must not silently collapse in the engine.
local function nativeFloat(n: number): number?
	if not Curve.finite(n) then
		return nil
	end

	if math.abs(n) > 3.4028234663852886e38 then
		return nil
	end

	if n == 0 then
		return 0
	end

	-- Use the host's actual float32 conversion. Native probes observed both
	-- preserved and flushed subnormals; an unconditional zero is not a valid
	-- model of every native context. The buffer pair has no yield/engine object.
	buffer.writef32(floatBuffer, 0, n)
	return buffer.readf32(floatBuffer, 0)
end

local function sortedUnion(a: { number }, b: { number }): { number }
	local all = table.clone(a)

	for _, t in b do
		table.insert(all, t)
	end

	table.sort(all)
	local result = {}

	for _, t in all do
		if #result == 0 or t ~= result[#result] then
			table.insert(result, t)
		end
	end

	return result
end

local function point(
	source: Types.ValueSource,
	t: number,
	definition: Types.PropertyDefinition
): Types.NativePoint
	return ValueRange.sample(source, t, definition)
end

local function sourcePolynomial(source: Types.ValueSource, a: number, b: number, sign: number): { number }
	local p = if source.kind == "Constant"
		then { source.constant or 0, 0, 0, 0 }
		else Curve.interval(source.channels.value, a, b)

	local envelope = source.channels.envelope
	if envelope and sign ~= 0 then
		local e = Curve.interval(envelope, a, b)

		for i = 1, 4 do
			p[i] += sign * e[i]
		end
	end

	return p
end

local function nativeAt(points: { Types.NativePoint }, t: number, sign: number): number
	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		if t <= b.t or i == #points - 1 then
			local u = (t - a.t) / (b.t - a.t)
			return a.value + sign * a.envelope + u * (b.value - a.value + sign * (b.envelope - a.envelope))
		end
	end

	return 0
end

Compiler.nativeFloat = nativeFloat

local function adjacentFloat(value: number, up: boolean): number
	if value == 0 then
		buffer.writeu32(floatBuffer, 0, if up then 1 else 0x80000001)
	else
		buffer.writef32(floatBuffer, 0, value)
		local bits = buffer.readu32(floatBuffer, 0)
		buffer.writeu32(floatBuffer, 0, bits + (if (value > 0) == up then 1 else -1))
	end

	return buffer.readf32(floatBuffer, 0)
end

local function previousFloat(t: number): number
	local rounded = nativeFloat(t)
	return if rounded and rounded > 0 then math.max(0, adjacentFloat(rounded, false)) else 0
end

Compiler.previousFloat = previousFloat

local function storeComponents(
	destination: Types.NativePoint?,
	t: number,
	value: number,
	envelope: number
): Types.NativePoint
	if destination then
		destination.t, destination.value, destination.envelope = t, value, envelope
		return destination
	end

	return { t = t, value = value, envelope = envelope }
end

function Compiler.storedComponents(
	time: number,
	value: number,
	inputEnvelope: number,
	definition: Types.PropertyDefinition,
	destination: Types.NativePoint?
): Types.NativePoint?
	local t, v, envelope = nativeFloat(time), nativeFloat(value), nativeFloat(inputEnvelope)
	if not t or not v or not envelope or inputEnvelope < 0 then
		return nil
	end

	local low, high = ValueRange.limits(definition)
	if v - envelope >= (low or -math.huge) and v + envelope <= (high or math.huge) then
		return storeComponents(destination, t, v, envelope)
	end

	if low and v < low then
		v = adjacentFloat(v, true)
	end

	if high and v > high then
		v = adjacentFloat(v, false)
	end

	local radius = math.min(inputEnvelope, v - (low or -math.huge), (high or math.huge) - v)
	local e = nativeFloat(math.max(0, radius))
	if not e then
		return nil
	end

	if (low and v - e < low) or (high and v + e > high) then
		e = adjacentFloat(e, false)
	end

	if e < 0 or v - e < (low or -math.huge) or v + e > (high or math.huge) then
		return nil
	end

	return storeComponents(destination, t, v, e)
end

function Compiler.storedPoint(p: Types.NativePoint, definition: Types.PropertyDefinition): Types.NativePoint?
	return Compiler.storedComponents(p.t, p.value, p.envelope, definition)
end

local function transitions(source: Types.ValueSource): { Proof.Zone }
	local zones = {}

	for _, curve in source.channels do
		for i = 1, #curve.keys - 1 do
			local a, b = curve.keys[i], curve.keys[i + 1]
			if a.interpolation == "Constant" and a.value ~= b.value then
				local nativeTime = nativeFloat(b.t)
				if nativeTime and nativeTime > 0 then
					table.insert(
						zones,
						{ left = previousFloat(nativeTime), right = math.max(b.t, nativeTime) }
					)
				end
			end
		end
	end

	return zones
end

-- Proof of maximum error: split at every authored/output knot, solve derivative
-- of the cubic-minus-linear polynomial. No sampling grid is used as evidence.
function Compiler.measure(
	source: Types.ValueSource,
	knots: { number },
	output: { Types.NativePoint },
	checkpoint: (() -> ())?,
	ignoreTransitions: boolean?,
	precision: number?,
	definition: Types.PropertyDefinition?
): (number, number, number)
	local times = {}

	for _, p in output do
		table.insert(times, p.t)
	end

	local zones = if ignoreTransitions then transitions(source) else nil
	if zones then
		for _, zone in zones do
			table.insert(times, zone.left)
			table.insert(times, zone.right)
		end
	end

	local cuts = sortedUnion(knots, times)

	if definition and (ValueRange.active(definition) or source.kind == "Constant") then
		local worst, at, work, exact = 0, 0, 0, true

		for j = 1, #cuts - 1 do
			if checkpoint and j % 16 == 0 then
				checkpoint()
			end

			local a, b = cuts[j], cuts[j + 1]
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

			for _, sign in { -1, 0, 1 } do
				local x, y = ValueRange.polynomial(source, a, b, definition, sign)
				if not x or not y then
					exact = false
					break
				end

				local n0, n1 = nativeAt(output, a, sign), nativeAt(output, b, sign)
				local slope = (n1 - n0) / (b - a)
				y[1] -= n0 - slope * a

				for k = 1, 4 do
					y[k] -= slope * x[k]
				end

				for _, u in Curve.extrema(y) do
					work += 1
					local err = math.abs(Curve.polynomial(y, u))
					if err > worst then
						worst, at = err, Curve.polynomial(x, u)
					end
				end
			end

			if not exact then
				break
			end
		end

		if exact then
			return worst, at, work
		end

		local err, fallbackAt, fallbackWork = Proof.measureClipped(source, cuts, function(t, sign)
			return nativeAt(output, t, sign)
		end, checkpoint, zones, precision or 1e-5, definition)

		return err, fallbackAt, work + fallbackWork
	end

	if Proof.hasWeighted(source) then
		-- Shared weighted controls / linear Envelope have exact cubic extrema.
		-- Use those extrema directly rather than repeatedly sampling/bisecting
		-- merely to locate an already-known analytic maximum.
		local worst, at, work, exact = 0, 0, 0, true

		for i = 1, #cuts - 1 do
			if checkpoint and i % 16 == 0 then
				checkpoint()
			end

			local a, b = cuts[i], cuts[i + 1]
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

			for _, sign in { 0, 1, -1 } do
				local low: number?
				local high: number?
				local t: number?

				if sign == 0 or not source.channels.envelope then
					low, high, t = Curve.errorRange(
						source.channels.value,
						a,
						b,
						nativeAt(output, a, sign),
						nativeAt(output, b, sign)
					)
				else
					low, high, t = Curve.pairRange(
						source.channels.value,
						source.channels.envelope,
						a,
						b,
						nativeAt(output, a, sign),
						nativeAt(output, b, sign),
						sign
					)
				end

				if not low or not high or not t then
					exact = false
					break
				end

				work += 1
				local err = math.max(math.abs(low), math.abs(high))
				if err > worst then
					worst, at = err, t
				end
			end

			if not exact then
				break
			end
		end

		if exact then
			return worst, at, work
		end

		local err, fallbackAt, fallbackWork = Proof.measure(source, cuts, function(t, sign)
			return nativeAt(output, t, sign)
		end, checkpoint, zones, precision or 1e-5)

		return err, fallbackAt, work + fallbackWork
	end

	local worst, at, work = 0, 0, 0

	for i = 1, #cuts - 1 do
		if checkpoint and i % 16 == 0 then
			checkpoint()
		end

		local a, b = cuts[i], cuts[i + 1]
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

		for _, sign in { -1, 0, 1 } do
			local p = sourcePolynomial(source, a, b, sign)
			local n0, n1 = nativeAt(output, a, sign), nativeAt(output, b, sign)
			p[1] -= n0
			p[2] -= n1 - n0

			for _, u in Curve.extrema(p) do
				work += 1
				local e = math.abs(Curve.polynomial(p, u))
				if e > worst then
					worst, at = e, a + (b - a) * u
				end
			end
		end
	end

	return worst, at, work
end

function Compiler.compile(
	doc: Types.Document,
	definition: Types.PropertyDefinition,
	revision: number,
	checkpoint: (() -> ())?
): Types.CompiledArtifact
	local result: Types.CompiledArtifact = {
		status = "Rejected",
		backend = "NativeNumberSequence",
		revision = revision,
		points = nil,
		error = 0,
		tolerance = definition.absoluteTolerance,
		randomnessChanged = false,
		requiresAcceptance = false,
		diagnostics = {},
		work = 0,
	}

	local function reject(message: string, unsupported: boolean?): Types.CompiledArtifact
		result.status = if unsupported then "Unsupported" else "Rejected"
		table.insert(result.diagnostics, message)
		return result
	end

	if (doc.schema ~= 1 and doc.schema ~= 2) or doc.property ~= definition.id then
		return reject("Incompatible document")
	end

	if
		definition.domain.kind ~= "ParticleAge01"
		or definition.domain.min ~= 0
		or definition.domain.max ~= 1
	then
		return reject("Native backend requires normalized particle age", true)
	end

	if definition.errorMetric ~= "MaxCenterAndEnvelopeBounds" or definition.valueType ~= "Scalar" then
		return reject("Unsupported error metric or value type", true)
	end

	local source = doc.source
	if source.kind ~= "Constant" and source.kind ~= "Curve" and source.kind ~= "NativeEnvelope" then
		return reject("Source semantics are unsupported by this backend", true)
	end

	if source.kind == "Constant" and (not source.constant or not Curve.finite(source.constant)) then
		return reject("Invalid constant")
	end

	if source.kind ~= "Constant" and not source.channels.value then
		return reject("Missing value channel")
	end

	local knots = { 0, 1 }
	local authorTimes: { number } = {}
	local linear = true

	for name, curve in source.channels do
		if name ~= "value" and name ~= "envelope" then
			return reject("Unsupported scalar channel", true)
		end

		local invalid = Curve.validate(curve, definition.maxAuthorKeys)
		if invalid then
			return reject(invalid)
		end

		local d = curve.domain
		if
			d.kind ~= definition.domain.kind
			or d.min ~= definition.domain.min
			or d.max ~= definition.domain.max
		then
			return reject("Channel domain mismatch")
		end

		local times = {}
		local previousNative = -math.huge

		for _, k in curve.keys do
			local stored = nativeFloat(k.t)
			if not stored or stored <= previousNative then
				return reject("Authored times collapse in native float32 storage")
			end

			previousNative = stored
			table.insert(times, k.t)

			if k.interpolation ~= "Linear" then
				linear = false
			end
		end

		knots = sortedUnion(knots, times)

		if name == "value" then
			authorTimes = times
		end
	end

	if source.kind == "NativeEnvelope" then
		local v, e = source.channels.value, source.channels.envelope
		if not e or #v.keys ~= #e.keys then
			return reject("Native Envelope requires a shared key grid")
		end

		for i, k in v.keys do
			if k.id ~= e.keys[i].id or k.t ~= e.keys[i].t then
				return reject("Native Envelope channel grid mismatch")
			end
		end
	end

	if
		source.channels.value
		and #source.channels.value.keys == 1
		and (not source.channels.envelope or #source.channels.envelope.keys == 1)
	then
		knots = { 0, 1 }
	end

	local zones = transitions(source)

	-- Interval polynomials describe a Constant segment's left limit. Its final
	-- key (and the opposite side of every jump) must be checked independently.
	for _, t in knots do
		local value, envelope = ValueRange.raw(source, t)
		if not Curve.finite(value) or not Curve.finite(envelope) then
			return reject("Curve exceeds the numeric range")
		end

		if envelope < 0 then
			return reject("Envelope becomes negative at a key")
		end
	end

	local stepKnots = {}

	for _, zone in zones do
		table.insert(stepKnots, zone.left)
		table.insert(stepKnots, zone.right)
	end

	knots = sortedUnion(knots, stepKnots)
	local maximumUpper, nonzeroEnvelope = 0, false
	local weighted = Proof.hasWeighted(source)
	if weighted then
		local maximum, work, invalid = Proof.validate(source, knots, definition, checkpoint)
		result.work += work

		if not maximum then
			return reject(invalid or "Cannot certify weighted curve")
		end

		maximumUpper = maximum
		local envelope = source.channels.envelope
		if envelope then
			local _, high = Curve.range(envelope, 0, 1)
			nonzeroEnvelope = high > EPSILON
		end
	end

	for i = 1, if weighted then 0 else #knots - 1 do
		if checkpoint and i % 16 == 0 then
			checkpoint()
		end

		local a, b = knots[i], knots[i + 1]

		for _, sign in { -1, 0, 1 } do
			local p = sourcePolynomial(source, a, b, sign)
			for _, coefficient in p do
				if not Curve.finite(coefficient) then
					return reject("Curve polynomial exceeds the numeric range")
				end
			end

			for _, u in Curve.extrema(p) do
				local value = Curve.polynomial(p, u)

				if sign ~= 0 then
					maximumUpper = math.max(maximumUpper, math.abs(value))
				end
			end
		end

		if source.channels.envelope then
			local p = Curve.interval(source.channels.envelope, a, b)
			for _, u in Curve.extrema(p) do
				local value = Curve.polynomial(p, u)
				if value < -EPSILON then
					return reject("Envelope becomes negative between keys")
				end

				if value > EPSILON then
					nonzeroEnvelope = true
				end
			end
		end
	end

	local partition = ValueRange.partition(source, knots, definition, checkpoint, revision)
	result.work += partition.work

	if partition.problem then
		return reject(partition.problem)
	end

	local projectedDefinition = if partition.identity and source.kind ~= "Constant" then nil else definition
	local authorKnots = knots
	knots = partition.cuts

	if ValueRange.active(definition) and not partition.identity then
		maximumUpper = 0

		for j = 1, #knots - 1 do
			for _, sign in { -1, 1 } do
				local x, y = ValueRange.polynomial(source, knots[j], knots[j + 1], definition, sign)
				if x and y then
					for _, u in Curve.extrema(y) do
						maximumUpper = math.max(maximumUpper, math.abs(Curve.polynomial(y, u)))
					end
				else
					for _, t in { knots[j], (knots[j] + knots[j + 1]) / 2, knots[j + 1] } do
						local p = point(source, t, definition)
						maximumUpper = math.max(maximumUpper, math.abs(p.value + sign * p.envelope))
					end
				end
			end
		end
	end

	result.tolerance = math.max(definition.absoluteTolerance, definition.relativeTolerance * maximumUpper)
	local required = sortedUnion({ 0, 1 }, partition.mandatory)
	if #required > MAX_KEYS then
		return reject("Native approximation exceeds tolerance: limit contacts exceed the native key budget")
	end

	local candidates = sortedUnion(authorKnots, required)
	if #candidates > MAX_KEYS then
		candidates = required

		for _, t in stepKnots do
			local expanded = sortedUnion(candidates, { t })
			if #expanded <= MAX_KEYS then
				candidates = expanded
			end
		end
	end

	local output: { Types.NativePoint } = {}

	for _, t in candidates do
		table.insert(output, point(source, t, definition))
	end

	-- Proof cuts include authored and native step boundaries. Several auxiliary
	-- cuts may share a stored float32 time; retain one right-hand output value.
	table.sort(output, function(a, b)
		return a.t < b.t
	end)

	local unique: { Types.NativePoint } = {}

	for _, p in output do
		local last = unique[#unique]
		if last and nativeFloat(last.t) == nativeFloat(p.t) then
			unique[#unique] = p
		else
			table.insert(unique, p)
		end
	end

	output = unique

	while true do
		local err, at, work = Compiler.measure(
			source,
			knots,
			output,
			checkpoint,
			true,
			result.tolerance * 0.01,
			projectedDefinition
		)

		if not Curve.finite(err) then
			return reject("Weighted error proof exceeded its work budget")
		end

		result.error = err
		result.work += work
		if
			(err <= result.tolerance and (not linear or #knots <= MAX_KEYS))
			or err < EPSILON
			or #output >= MAX_KEYS
		then
			break
		end

		local duplicate = false

		for _, p in output do
			if nativeFloat(p.t) == nativeFloat(at) then
				duplicate = true
			end
		end

		if duplicate then
			break
		end

		table.insert(output, point(source, at, definition))
		table.sort(output, function(a, b)
			return a.t < b.t
		end)
	end

	local quantizationChanged = false

	for i, p in output do
		local stored = Compiler.storedPoint(p, definition)
		if not stored then
			return reject("Native float32 range exceeded")
		end

		if stored.t ~= p.t or stored.value ~= p.value or stored.envelope ~= p.envelope then
			quantizationChanged = true
		end

		output[i] = stored

		if i > 1 and stored.t <= output[i - 1].t then
			return reject("Authored times collapse in native float32 storage")
		end
	end

	local finalError, _, finalWork = Compiler.measure(
		source,
		knots,
		output,
		checkpoint,
		true,
		result.tolerance * 0.01,
		projectedDefinition
	)

	if not Curve.finite(finalError) then
		return reject("Cannot certify native approximation")
	end

	result.error = finalError
	result.continuousError = finalError
	result.work += finalWork
	result.stepTransitions = #zones > 0
	result.transitionWidth = 0

	for _, zone in zones do
		result.transitionWidth = math.max(result.transitionWidth or 0, zone.right - zone.left)
	end

	if #zones > 0 then
		local full, _, work = Compiler.measure(
			source,
			knots,
			output,
			checkpoint,
			false,
			result.tolerance * 0.01,
			projectedDefinition
		)

		if not Curve.finite(full) then
			return reject("Cannot certify native step approximation")
		end

		result.error = full
		result.work += work
	end

	local sameGrid = #output == #authorTimes

	for i, t in authorTimes do
		if not output[i] or output[i].t ~= nativeFloat(t) then
			sameGrid = false
		end
	end

	result.randomnessChanged = nonzeroEnvelope and not sameGrid
	result.points = output
	result.status = if result.error < EPSILON
			and not result.randomnessChanged
			and not quantizationChanged
			and #zones == 0
		then "Exact"
		else "Approximate"

	result.requiresAcceptance = finalError > result.tolerance + EPSILON
		or result.randomnessChanged
		or #zones > 0
	if finalError > result.tolerance + EPSILON then
		table.insert(
			result.diagnostics,
			"Native approximation exceeds tolerance (key budget or float32 precision); acceptance required"
		)
	end

	if #zones > 0 then
		table.insert(
			result.diagnostics,
			"Constant steps use short native transitions; one-time approval required"
		)
	end

	if result.randomnessChanged then
		table.insert(
			result.diagnostics,
			"Resampling native Envelope may change random behavior; explicit acceptance required"
		)
	end

	return result
end

return Compiler
