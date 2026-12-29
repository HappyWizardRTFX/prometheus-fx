--!strict
local Types = require(script.Parent.Parent.Types)
local Curve = require(script.Parent.Parent.curves.ScalarCurve)
local Native = require(script.Parent.NativeNumberSequence)
local ValueRange = require(script.Parent.Parent.ValueRange)
local Scratch = require(script.Parent.PreviewScratch)

local Preview = { profileCompile = nil :: (({ [string]: number }) -> ())? }

type Entry = Scratch.Entry
type Polynomial = { x: { number }, y: { number } }

local function controls(p: { number }): (number, number, number, number)
	local last = Curve.polynomial(p, 1)
	return p[1], p[1] + p[2] / 3, last - (p[2] + 2 * p[3] + 3 * p[4]) / 3, last
end

local function scalarControls(
	p0: number,
	p1: number,
	p2: number,
	p3: number
): (number, number, number, number)
	local last = ((p3 + p2) + p1) + p0
	return p0, p0 + p1 / 3, last - (p1 + 2 * p2 + 3 * p3) / 3, last
end

local function validInterval(
	v: Types.ScalarCurve,
	e: Types.ScalarCurve?,
	i: number,
	valuePolynomial: Polynomial?,
	envelopePolynomial: Polynomial?,
	low: number?,
	high: number?
): (boolean, boolean)
	local a, b = v.keys[i], v.keys[i + 1]
	local x, y

	if a.interpolation == "Cubic" then
		if valuePolynomial then
			x, y = valuePolynomial.x, valuePolynomial.y
		else
			x, y = Curve.parametric(v, i)
		end
	else
		x, y = { 0, 1, 0, 0 }, Curve.coefficients(v, i)
	end

	-- Scalar controls avoid four short-lived arrays per aligned linear Envelope.
	-- Coefficient generation and the independent fallback proof are unchanged.
	local ey0, ey1, ey2, ey3 = 0, 0, 0, 0
	local shared = true

	if e then
		local ea, eb = e.keys[i], e.keys[i + 1]
		if not ea or not eb or ea.t ~= a.t or eb.t ~= b.t then
			shared = false
		elseif ea.interpolation == "Linear" or ea.interpolation == "Constant" then
			local delta = if ea.interpolation == "Linear" then eb.value - ea.value else 0
			ey0, ey1, ey2, ey3 = ea.value + delta * x[1], delta * x[2], delta * x[3], delta * x[4]
		else
			local ex, ey

			if envelopePolynomial then
				ex, ey = envelopePolynomial.x, envelopePolynomial.y
			else
				ex, ey = Curve.parametric(e, i)
			end

			ey0, ey1, ey2, ey3 = ey[1], ey[2], ey[3], ey[4]
			if ey1 ~= 0 or ey2 ~= 0 or ey3 ~= 0 then
				for j = 1, 4 do
					if ex[j] ~= x[j] then
						shared = false
					end
				end
			end
		end
	end

	if shared then
		local v0, v1, v2, v3 = controls(y)
		local e0, e1, e2, e3 = scalarControls(ey0, ey1, ey2, ey3)
		local safe = Curve.finite(v0)
			and Curve.finite(e0)
			and e0 >= 0
			and Curve.finite(v1)
			and Curve.finite(e1)
			and e1 >= 0
			and Curve.finite(v2)
			and Curve.finite(e2)
			and e2 >= 0
			and Curve.finite(v3)
			and Curve.finite(e3)
			and e3 >= 0

		if safe then
			local minimum, maximum = low or -math.huge, high or math.huge

			return true,
				v0 - e0 >= minimum
					and v0 + e0 <= maximum
					and v1 - e1 >= minimum
					and v1 + e1 <= maximum
					and v2 - e2 >= minimum
					and v2 + e2 <= maximum
					and v3 - e3 >= minimum
					and v3 + e3 <= maximum
		end
	end

	local lower, upper = Curve.bandRange(v, e, 0, a.t, b.t)
	local el = if e then Curve.errorRange(e, a.t, b.t, 0, 0) else 0
	return Curve.finite(lower) and Curve.finite(upper) and el >= -1e-8, false
end

-- A bounded live approximation, not an accuracy certificate. Feature knots
-- include every author key, step guard and cubic extremum. Local decimation
-- uses a heap; the full certified compiler runs once when the gesture ends.
function Preview.compile(
	doc: Types.Document,
	definition: Types.PropertyDefinition,
	revision: number,
	workspace: Scratch.Workspace?
): Types.CompiledArtifact?
	local profile = Preview.profileCompile
	local phases = if profile then {} else nil
	local phaseStarted = if profile then os.clock() else 0
	local source, times = doc.source, { 0, 1 }
	local constantValue = if source.kind == "Constant" then source.constant or 0 else nil
	local v, e = source.channels.value, source.channels.envelope
	if
		not v
		or definition.domain.min ~= 0
		or definition.domain.max ~= 1
		or definition.valueType ~= "Scalar"
	then
		return nil
	end

	-- Extrema discovery and interval validity read the same immutable source
	-- during this synchronous compile. Reuse their exact cubic coefficients;
	-- nothing survives into another revision or replaces a range proof.
	local polynomials: { [string]: { [number]: Polynomial } } = {}

	for name, c in source.channels do
		if Curve.validate(c, definition.maxAuthorKeys) then
			return nil
		end

		local intervals: { [number]: Polynomial } = {}
		polynomials[name] = intervals
		local previous = -1

		for i, k in c.keys do
			local stored = Native.nativeFloat(k.t)
			if not stored or stored <= previous then
				return nil
			end

			previous = stored
			table.insert(times, k.t)
			local nextKey = c.keys[i + 1]
			if nextKey then
				if k.interpolation == "Constant" and k.value ~= nextKey.value then
					table.insert(times, Native.previousFloat(Native.nativeFloat(nextKey.t) or nextKey.t))
				end

				if k.interpolation == "Cubic" then
					-- A held value has no extrema and no dependence on weighted time.
					if
						k.value == nextKey.value
						and Curve.slope(c, i, true) == 0
						and Curve.slope(c, i + 1, false) == 0
					then
						intervals[i] = { x = { 0, 1, 0, 0 }, y = { k.value, 0, 0, 0 } }
						continue
					end

					local x, y = Curve.parametric(c, i)
					intervals[i] = { x = x, y = y }
					local firstRoot, secondRoot = Curve.rootPair(3 * y[4], 2 * y[3], y[2])
					if firstRoot and firstRoot > 0 and firstRoot < 1 then
						table.insert(times, k.t + (nextKey.t - k.t) * Curve.polynomial(x, firstRoot))
					end

					if secondRoot and secondRoot > 0 and secondRoot < 1 then
						table.insert(times, k.t + (nextKey.t - k.t) * Curve.polynomial(x, secondRoot))
					end
				end
			end
		end
	end

	table.sort(times)

	if phases then
		phases.featuresMs = (os.clock() - phaseStarted) * 1000
		phaseStarted = os.clock()
	end

	-- Conservative range enclosures certify validity before any live write.
	-- Ambiguous independent parameterizations defer to the full proof.
	if e and source.kind ~= "NativeEnvelope" then
		return nil
	end

	if e then
		if #e.keys ~= #v.keys then
			return nil
		end

		for i, key in v.keys do
			local envelopeKey = e.keys[i]

			-- The native grid uses float32 times. Keep both authored times for sampling.
			if
				key.id ~= envelopeKey.id
				or (key.t ~= envelopeKey.t and Native.nativeFloat(key.t) ~= Native.nativeFloat(envelopeKey.t))
			then
				return nil
			end
		end
	end

	local low, high = ValueRange.limits(definition)
	local insideIntervals: { [number]: number } = {}

	for i = 1, #v.keys - 1 do
		local valid, inside = validInterval(
			v,
			e,
			i,
			polynomials.value[i],
			if e then polynomials.envelope[i] else nil,
			low,
			high
		)

		if not valid then
			return nil
		end

		if inside and constantValue == nil then
			insideIntervals[v.keys[i].t] = v.keys[i + 1].t
		end
	end

	if phases then
		phases.validityMs = (os.clock() - phaseStarted) * 1000
		phaseStarted = os.clock()
	end

	local partition = ValueRange.partition(source, times, definition, nil, revision, insideIntervals)
	if partition.problem or #partition.mandatory > 20 then
		return nil
	end

	for _, t in partition.mandatory do
		table.insert(times, t)
	end

	table.sort(times)
	local pinned: { [number]: boolean } = {}

	for _, t in partition.mandatory do
		pinned[Native.nativeFloat(t) or t] = true
	end

	if workspace then
		Scratch.begin(workspace)
	end

	local points: { Types.NativePoint } = if workspace then workspace.samples else {}
	local previousTime: number? = nil
	local valueIndex, envelopeIndex = 1, 1

	for _, t in times do
		-- Both channels contribute the same author times. Skip only an exact
		-- duplicate; distinct times sharing a float32 value still keep the last
		-- evaluated point, including the existing step-guard behavior.
		if t == previousTime then
			continue
		end

		previousTime = t

		-- Sorted sample times permit one forward cursor per channel. At an
		-- exact authored knot its value is already known; non-knot extrema,
		-- step guards and distinct times sharing a float32 time still evaluate
		-- normally. All validity/range proofs above remain unchanged.
		while valueIndex < #v.keys and v.keys[valueIndex + 1].t <= t do
			valueIndex += 1
		end

		local rawValue = if constantValue ~= nil
			then constantValue
			else if v.keys[valueIndex].t == t then v.keys[valueIndex].value else Curve.evaluate(v, t)

		local rawEnvelope = 0

		if e then
			while envelopeIndex < #e.keys and e.keys[envelopeIndex + 1].t <= t do
				envelopeIndex += 1
			end

			rawEnvelope = if e.keys[envelopeIndex].t == t
				then e.keys[envelopeIndex].value
				else Curve.evaluate(e, t)
		end

		if rawEnvelope < 0 then
			return nil
		end

		local value, envelope = ValueRange.clamp(rawValue, rawEnvelope, low, high)
		local point = Native.storedComponents(
			t,
			value,
			envelope,
			definition,
			if workspace then Scratch.point(workspace) else nil
		)

		if not point then
			return nil
		end

		local stored = point.t
		if #points > 0 and points[#points].t == stored then
			points[#points] = point
		else
			table.insert(points, point)
		end
	end

	if #points < 2 then
		return nil
	end

	if ValueRange.active(definition) and #points > 20 then
		-- Removing an interior constant sample preserves the exact native band.
		-- Root/plateau contacts and both sides of a step remain pinned.
		local compact: { Types.NativePoint } = {}

		for _, p in points do
			local a, b = compact[#compact - 1], compact[#compact]
			if
				a
				and b
				and not pinned[b.t]
				and a.value == b.value
				and b.value == p.value
				and a.envelope == b.envelope
				and b.envelope == p.envelope
			then
				compact[#compact] = p
			else
				table.insert(compact, p)
			end
		end

		points = compact
	end

	if phases then
		phases.samplesMs = (os.clock() - phaseStarted) * 1000
		phaseStarted = os.clock()
	end

	local before: { number } = if workspace then workspace.before else table.create(#points)
	local after: { number } = if workspace then workspace.after else table.create(#points)
	local versions: { number } = if workspace then workspace.versions else table.create(#points)
	local active: { boolean } = if workspace then workspace.active else table.create(#points)

	for i = 1, #points do
		before[i], after[i], versions[i], active[i] = i - 1, i + 1, 0, true
	end

	local heap: { Entry } = if workspace then workspace.heap else {}
	local free: { Entry } = if workspace then workspace.free else {}
	local function push(i: number)
		local point = points[i]
		if not point or not active[i] or before[i] == 0 or after[i] > #points or pinned[point.t] then
			return
		end

		versions[i] += 1
		local a, b, c = points[before[i]], point, points[after[i]]
		local u = (b.t - a.t) / (c.t - a.t)
		local inverse = 1 - u
		local error = math.max(
			0,
			math.abs(b.value - b.envelope - (a.value - a.envelope) * inverse - (c.value - c.envelope) * u),
			math.abs(b.value - a.value * inverse - c.value * u),
			math.abs(b.value + b.envelope - (a.value + a.envelope) * inverse - (c.value + c.envelope) * u)
		)

		local entry: Entry = table.remove(free)
			or (if workspace then Scratch.entry(workspace) else { index = 0, version = 0, error = 0 })
		entry.index, entry.version, entry.error = i, versions[i], error

		local j = #heap + 1
		heap[j] = entry

		while j > 1 do
			local parent = math.floor(j / 2)
			if heap[parent].error <= entry.error then
				break
			end

			heap[j], heap[parent] = heap[parent], entry
			j = parent
		end
	end

	local function pop(): Entry
		local first = heap[1]
		local last = table.remove(heap) :: Entry

		if #heap > 0 then
			heap[1] = last
			local i = 1
			while i * 2 <= #heap do
				local child = i * 2
				if child < #heap and heap[child + 1].error < heap[child].error then
					child += 1
				end

				if heap[i].error <= heap[child].error then
					break
				end

				heap[i], heap[child] = heap[child], heap[i]
				i = child
			end
		end

		return first
	end

	for i = 2, #points - 1 do
		push(i)
	end

	if phases then
		phases.nodesAndHeapMs = (os.clock() - phaseStarted) * 1000
		phaseStarted = os.clock()
	end

	local count = #points
	while count > 20 and #heap > 0 do
		local entry = pop()
		local index, version = entry.index, entry.version
		table.insert(free, entry)

		if not active[index] or versions[index] ~= version then
			continue
		end

		local left, right = before[index], after[index]
		active[index] = false
		after[left], before[right] = right, left
		count -= 1
		push(left)
		push(right)
	end

	if count > 20 then
		return nil
	end

	if phases then
		phases.decimateMs = (os.clock() - phaseStarted) * 1000
		phaseStarted = os.clock()
	end

	local output = {}

	for i, point in points do
		if active[i] then
			table.insert(
				output,
				if workspace then { t = point.t, value = point.value, envelope = point.envelope } else point
			)
		end
	end

	if workspace then
		Scratch.finish(workspace)
	end

	if profile and phases then
		phases.outputMs = (os.clock() - phaseStarted) * 1000
		phases.nodes = #points
		profile(phases)
	end

	return {
		status = "Approximate",
		backend = "NativeNumberSequence",
		revision = revision,
		points = output,
		error = math.huge,
		tolerance = definition.absoluteTolerance,
		randomnessChanged = e ~= nil,
		requiresAcceptance = false,
		diagnostics = { "Live preview; final accuracy pending" },
		work = #points,
		provisional = true,
	}
end

return Preview
