--!strict
local Types = require(script.Parent.Parent.Types)
local Gradient = require(script.Parent.Parent.curves.ColorGradient)
local Curve = require(script.Parent.Parent.curves.ScalarCurve)
local Native = require(script.Parent.NativeNumberSequence)
local Color = require(script.Parent.NativeColorSequence)

local Brightness = {}

type Point = Types.ColorPoint
type Scalar = Types.ScalarCurve

local function product(t: number, color: Point, factor: number): Point
	return { t = t, r = color.r * factor, g = color.g * factor, b = color.b * factor }
end

local function cuts(colors: { Point }, curve: Scalar): { number }
	local unique = { [0] = true, [1] = true }

	for _, point in colors do
		unique[point.t] = true
	end

	for _, key in curve.keys do
		unique[key.t] = true
	end

	local times = {}

	for t in unique do
		table.insert(times, t)
	end

	table.sort(times)
	return times
end

local unityEpsilon = 1e-9

-- The normalized budget is too coarse at unit light when the peak is large.
-- Find unity in the scalar parameter, then map weighted segments back to time.
local function unityCrossings(curve: Scalar): { number }
	local times = {}

	for i = 1, #curve.keys - 1 do
		local a, b = curve.keys[i], curve.keys[i + 1]
		local start, finish = a.value - 1, b.value - 1

		if a.interpolation == "Linear" then
			if (start < 0 and finish > 0) or (start > 0 and finish < 0) then
				table.insert(times, a.t + (b.t - a.t) * (-start / (finish - start)))
			end
		elseif a.interpolation == "Cubic" then
			local x: { number }? = nil
			local y

			if Curve.weighted(curve, i) then
				x, y = Curve.parametric(curve, i)
			else
				y = Curve.coefficients(curve, i)
			end

			if y[2] == 0 and y[3] == 0 and y[4] == 0 then
				continue
			end

			y[1] -= 1

			local function add(u: number)
				local t = a.t + (b.t - a.t) * (if x then Curve.polynomial(x, u) else u)
				if t > a.t and t < b.t then
					table.insert(times, t)
				end
			end

			local extrema = Curve.extrema(y)
			table.sort(extrema)
			local u0, v0 = 0, start

			for index = 2, #extrema do
				local u1 = extrema[index]
				local v1 = if u1 == 1 then finish else Curve.polynomial(y, u1)
				if v0 ~= 0 and v1 ~= 0 and (v0 < 0) ~= (v1 < 0) then
					local lo, hi = u0, u1

					for _ = 1, 48 do
						local mid = (lo + hi) / 2
						local v = Curve.polynomial(y, mid)
						if (v < 0) == (v0 < 0) then
							lo = mid
						else
							hi = mid
						end
					end

					add((lo + hi) / 2)
				end

				if math.abs(v1) <= unityEpsilon then
					add(u1)
				end

				u0, v0 = u1, v1
			end
		end
	end

	return times
end

local function leftLimit(curve: Scalar, a: number, b: number): number
	local i = Curve.segment(curve, (a + b) / 2)
	local key = curve.keys[i]
	local nextKey = curve.keys[i + 1]
	if nextKey and b == nextKey.t and key.interpolation == "Constant" then
		return key.value
	end

	return Curve.evaluate(curve, b)
end

local function sampled(
	colors: { Point },
	curve: Scalar,
	times: { number },
	peak: number,
	limit: number,
	tolerance: number,
	checkpoint: (() -> ())?
): ({ Point }?, number)
	local points: { Point } = {}
	local maximumError, visited = 0, 0

	local function value(x: number): number
		return math.clamp(x, 0, limit)
	end

	local function append(point: Point)
		local last = points[#points]
		if not last or last.t ~= point.t or last.r ~= point.r or last.g ~= point.g or last.b ~= point.b then
			table.insert(points, point)
		end
	end

	local function subdivide(
		a: number,
		b: number,
		c0: Point,
		c1: Point,
		v0: number,
		v1: number,
		depth: number
	): boolean
		visited += 1

		if checkpoint then
			checkpoint()
		end

		local active0, active1 = value(v0), value(v1)
		local low, high = Curve.errorRange(curve, a, b, v0, v1)
		local curveError = math.max(math.abs(low), math.abs(high))
		local clampError = 0

		-- Clamping is nonexpanding. The clamped raw chord and the chord of
		-- clamped endpoints can differ only at the clipping boundaries.
		if v0 ~= v1 then
			for _, edge in { 0, limit } do
				local u = (edge - v0) / (v1 - v0)
				if u > 0 and u < 1 then
					clampError = math.max(clampError, math.abs(edge - (active0 + (active1 - active0) * u)))
				end
			end
		end

		if math.min(v0, v1) + low >= limit or math.max(v0, v1) + high <= 0 then
			curveError, clampError = 0, 0
		end

		local gain0, gain1 = math.sqrt(active0 / peak), math.sqrt(active1 / peak)
		local scalarError = (curveError + clampError) / peak
		local gainError = 0

		if scalarError > 0 then
			-- Bound the square-root difference at the lowest exposure the two
			-- inputs can reach. The derivative only decreases from there.
			local minimum = math.max(0, math.min(active0, active1) / peak - scalarError)
			gainError = scalarError / (math.sqrt(minimum + scalarError) + math.sqrt(minimum))
		end

		local gainDelta = math.abs(gain0 - gain1)
		local gainSum = gain0 + gain1

		-- Maximum sagitta of sqrt on the exposure chord, followed by the
		-- bilinear cross term from multiplying the gain chord by the tint.
		local chordError = if gainSum > 0 then gainDelta * gainDelta / (4 * gainSum) else 0
		local colorDelta = math.max(math.abs(c0.r - c1.r), math.abs(c0.g - c1.g), math.abs(c0.b - c1.b))
		local maxColor = math.max(c0.r, c0.g, c0.b, c1.r, c1.g, c1.b)
		local error = maxColor * (gainError + chordError) + colorDelta * gainDelta / 4
		if error <= tolerance then
			maximumError = math.max(maximumError, error)
			append(product(a, c0, gain0))
			append(product(b, c1, gain1))

			return true
		end

		if depth >= 24 or visited >= 8192 then
			return false
		end

		local t = (a + b) / 2
		local color, brightness = Gradient.sample(colors, t), Curve.evaluate(curve, t)
		return subdivide(a, t, c0, color, v0, brightness, depth + 1)
			and subdivide(t, b, color, c1, brightness, v1, depth + 1)
	end

	append(product(0, Gradient.sample(colors, 0, "left"), math.sqrt(value(Curve.evaluate(curve, 0)) / peak)))

	for i = 1, #times - 1 do
		local a, b = times[i], times[i + 1]
		if
			not subdivide(
				a,
				b,
				Gradient.sample(colors, a, "right"),
				Gradient.sample(colors, b, "left"),
				Curve.evaluate(curve, a),
				leftLimit(curve, a, b),
				0
			)
		then
			return nil, math.huge
		end
	end

	append(product(1, Gradient.sample(colors, 1, "right"), math.sqrt(value(Curve.evaluate(curve, 1)) / peak)))
	return points, maximumError
end

-- Display-only exposure. One is exactly the chosen tint. Above one, the
-- tint gains light toward white without dimming a normally lit sample.
function Brightness.displayColor(t: number, color: Point, value: number): Point
	local light = math.max(color.r, color.g, color.b)
	if value <= 1 or light == 0 then
		return product(t, color, math.sqrt(math.clamp(value, 0, 1)))
	end

	local shine = 1 - (1 + (value - 1) * light) ^ -0.5

	return {
		t = t,
		r = color.r + (1 - color.r) * shine,
		g = color.g + (1 - color.g) * shine,
		b = color.b + (1 - color.b) * shine,
	}
end

local function displayTimes(anchors: { number }, additional: { number }?): { number }
	local present: { [number]: boolean } = {}
	local result = table.clone(anchors)

	for _, time in anchors do
		present[time] = true
	end

	if additional then
		for _, t in additional do
			if not present[t] then
				table.insert(result, t)
				present[t] = true
			end
		end
	end

	for i = 0, 64 do
		local t = i / 64
		if not present[t] then
			table.insert(result, t)
		end
	end

	table.sort(result)
	return result
end

function Brightness.display(
	colors: { Point },
	curve: Scalar,
	anchors: { number }?,
	crossings: { number }?
): { Point }
	local result = {}
	local previous: number? = nil

	for _, t in displayTimes(anchors or cuts(colors, curve), crossings or unityCrossings(curve)) do
		local value = Curve.evaluate(curve, t)
		local right = Brightness.displayColor(t, Gradient.sample(colors, t), value)

		if previous then
			local left =
				Brightness.displayColor(t, Gradient.sample(colors, t, "left"), leftLimit(curve, previous, t))
			if left.r ~= right.r or left.g ~= right.g or left.b ~= right.b then
				table.insert(result, left)
			end
		end

		table.insert(result, right)
		previous = t
	end

	return result
end

-- Reconstruct a held swatch from its last native pair after reopening a
-- draft. Here only the quantized native tint and peak are available.
function Brightness.nativeDisplay(
	colors: { Point },
	baked: { Point },
	peak: number,
	encodedGain: boolean?
): { Point }
	local present: { [number]: boolean } = {}
	local times = {}

	for _, list in { colors, baked } do
		for _, point in list do
			if not present[point.t] then
				present[point.t] = true
				table.insert(times, point.t)
			end
		end
	end

	local function sample(t: number, side: "left" | "right"): Point
		local raw, applied = Gradient.sample(colors, t, side), Gradient.sample(baked, t, side)
		local light = math.max(raw.r, raw.g, raw.b)
		local gain = if light > 0 then math.max(applied.r, applied.g, applied.b) / light else 0

		if encodedGain then
			gain *= gain
		end

		return Brightness.displayColor(t, raw, gain * peak)
	end

	local result = {}

	for _, t in displayTimes(times) do
		local left, right = sample(t, "left"), sample(t, "right")
		if left.r ~= right.r or left.g ~= right.g or left.b ~= right.b then
			table.insert(result, left)
		end

		table.insert(result, right)
	end

	return result
end

-- Whole-segment extrema are in the Bezier parameter even when time is weighted.
-- Use the stored endpoint values so evaluating a polynomial at 1 cannot round
-- an exactly legal 10,000 endpoint above the limit.
function Brightness.nativePeak(curve: Scalar): (number?, string?)
	local maximum = 0.001

	for i, key in curve.keys do
		maximum = math.max(maximum, key.value)

		if key.interpolation == "Cubic" and curve.keys[i + 1] then
			local y

			if Curve.weighted(curve, i) then
				local _, values = Curve.parametric(curve, i)
				y = values
			else
				y = Curve.coefficients(curve, i)
			end

			-- A stationary end key gives a derivative root at 0 or 1 that rounds just
			-- inside; its value is already the stored endpoint, so skip that sliver.
			for _, u in Curve.roots(3 * y[4], 2 * y[3], y[2]) do
				if u > 1e-9 and u < 1 - 1e-9 then
					maximum = math.max(maximum, Curve.polynomial(y, u))
				end
			end
		end
	end

	if maximum > 10000 then
		return nil, "Brightness limit reached (10,000)."
	end

	return Native.nativeFloat(maximum), nil
end

function Brightness.compile(
	gradient: Types.ValueSource,
	curve: Scalar,
	definition: Types.PropertyDefinition,
	revision: number,
	checkpoint: (() -> ())?
): Types.CompiledArtifact
	local problem = Gradient.validate(gradient, definition.maxAuthorKeys)
		or Curve.validate(curve, definition.maxAuthorKeys)

	local tolerance = definition.absoluteTolerance
	local function reject(message: string): Types.CompiledArtifact
		return {
			status = "Rejected",
			backend = "NativeColorSequence",
			revision = revision,
			tolerance = tolerance,
			error = 0,
			randomnessChanged = false,
			requiresAcceptance = false,
			diagnostics = { message },
			work = 0,
		}
	end

	if problem then
		return reject(problem)
	end

	local peak, peakProblem = Brightness.nativePeak(curve)
	if not peak or peak <= 0 then
		return reject(peakProblem or "Brightness peak exceeds the native range.")
	end

	local colors = Gradient.points(gradient)
	local times = cuts(colors, curve)
	local crossings = unityCrossings(curve)
	local rightUnity, leftStep, byNativeTime = {}, {}, {}

	for _, t in times do
		byNativeTime[Native.nativeFloat(t) or t] = t
	end

	local collapsed = {}

	for _, t in crossings do
		rightUnity[t] = true
		local nativeTime = Native.nativeFloat(t) or t
		local existing = byNativeTime[nativeTime]
		if not existing then
			table.insert(times, t)
			byNativeTime[nativeTime] = t
		elseif existing ~= t then
			-- A generated sample must not introduce two distinct knots with the
			-- same float32 time. Still certify the crossing in real time below.
			table.insert(collapsed, t)
		end
	end

	if #crossings > 0 then
		table.sort(times)
	end

	local preferred, accurate = {}, {}

	for _, point in colors do
		preferred[point.t] = true
	end

	-- In this exposure model native Color stores a square-root light
	-- gain. Apply it uniformly to RGB to keep the authored tint, and
	-- verify unit-light events in reconstructed tint space.
	local peakGain = math.sqrt(peak)
	local actualLightPrecision = 1e-5 / peakGain

	for i, key in curve.keys do
		-- A low-light key can still be skipped if the chord preserves its tint.
		if key.value <= 1 then
			accurate[key.t] = actualLightPrecision
		end

		local previous = curve.keys[i - 1]
		if previous and previous.interpolation == "Constant" then
			leftStep[key.t] = previous.value == 1
		end
	end

	local function unit(t: number, side: string): boolean
		local left = leftStep[t]
		if side == "left" and left ~= nil then
			return left
		end

		local right = rightUnity[t]
		if right == nil then
			right = math.abs(Curve.evaluate(curve, t) - 1) <= unityEpsilon
			rightUnity[t] = right
		end

		return right
	end

	for _, t in times do
		if unit(t, "right") or unit(t, "left") then
			accurate[t] = actualLightPrecision
		end
	end

	local function verifyUnity(t: number, side: string, actual: Point): boolean
		if not unit(t, side) then
			return true
		end

		local expected = Gradient.sample(colors, t, side)

		return math.max(
			math.abs(expected.r - actual.r * peakGain),
			math.abs(expected.g - actual.g * peakGain),
			math.abs(expected.b - actual.b * peakGain)
		) <= tolerance
	end

	local last: Types.CompiledArtifact? = nil

	for _, sampleBudget in { tolerance / 4, tolerance / 16 } do
		local source, errorBound = sampled(colors, curve, times, peak, peak, sampleBudget, checkpoint)
		if not source then
			break
		end

		local artifact = Color.fit(source, definition, revision, false, checkpoint, {
			budget = math.max(0, tolerance - errorBound - 1e-6),
			preferred = preferred,
			accurate = accurate,
			verify = verifyUnity,
		})
		local continuous = (artifact.continuousError or artifact.error) + errorBound

		artifact.error += errorBound
		artifact.continuousError = continuous
		local fitted = artifact.colorPoints
		if artifact.status ~= "Rejected" and continuous <= tolerance and fitted then
			local verified = true

			for _, t in collapsed do
				verified = verified and verifyUnity(t, "right", Gradient.sample(fitted, t))
			end

			if verified then
				artifact.brightness = peak
				artifact.displayColors = Brightness.display(colors, curve, times, crossings)
				return artifact
			end
		end

		last = artifact
	end

	local result = reject("Brightness exceeds the native Color key budget at the current tolerance.")

	if last then
		result.work = last.work
		result.error = last.error
		result.continuousError = last.continuousError
	end

	return result
end

return Brightness
