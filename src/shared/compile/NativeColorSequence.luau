--!strict
local Types = require(script.Parent.Parent.Types)
local Gradient = require(script.Parent.Parent.curves.ColorGradient)
local Numeric = require(script.Parent.NativeNumberSequence)

local Compiler = {}

local function distance(a: Types.ColorPoint, b: Types.ColorPoint): number
	return math.max(math.abs(a.r - b.r), math.abs(a.g - b.g), math.abs(a.b - b.b))
end

local function emptyArtifact(definition: Types.PropertyDefinition, revision: number): Types.CompiledArtifact
	return {
		status = "Rejected",
		backend = "NativeColorSequence",
		revision = revision,
		error = 0,
		tolerance = math.max(definition.absoluteTolerance, definition.relativeTolerance),
		randomnessChanged = false,
		requiresAcceptance = false,
		diagnostics = {},
		work = 0,
	}
end

type Point = Types.ColorPoint

export type SparseFit = {
	budget: number,
	preferred: { [number]: boolean },
	accurate: { [number]: number },
	verify: ((number, string, Point) -> boolean)?,
}

local function shortestFit(
	points: { Point },
	pinned: { [number]: boolean },
	budgets: { number },
	checkpoint: (() -> ())?
): ({ Point }?, number)
	local count = #points
	local direct = { points[1] }
	local start = 1
	local directWork = 0

	for finish = 2, count do
		if not pinned[finish] and finish ~= count then
			continue
		end

		local a, b = points[start], points[finish]

		for i = start + 1, finish - 1 do
			if checkpoint then
				checkpoint()
			end

			directWork += 1
			local p = points[i]
			local u = (p.t - a.t) / (b.t - a.t)
			local error = math.max(
				math.abs(p.r - (a.r + (b.r - a.r) * u)),
				math.abs(p.g - (a.g + (b.g - a.g) * u)),
				math.abs(p.b - (a.b + (b.b - a.b) * u))
			)

			if error > budgets[i] then
				direct = {}
				break
			end
		end

		if #direct == 0 or #direct == 20 then
			direct = {}
			break
		end

		table.insert(direct, b)
		start = finish
	end

	if #direct > 0 then
		return direct, directWork
	end

	local nextKey: { [number]: number } = {}
	local costs: { [number]: number } = { [count] = 1 }
	local work = directWork

	for i = count - 1, 1, -1 do
		local first = points[i]
		local lowR, highR = -math.huge, math.huge
		local lowG, highG = -math.huge, math.huge
		local lowB, highB = -math.huge, math.huge
		local best = 21

		-- Intersect the allowed slopes of all skipped samples. This certifies
		-- the chord at every reference knot without rescanning each interval.
		for j = i + 1, count do
			if checkpoint then
				checkpoint()
			end

			work += 1
			local last = points[j]
			local span = last.t - first.t
			local cost = (costs[j] or 21) + 1

			if span == 0 then
				if j == i + 1 and cost < best then
					best, nextKey[i] = cost, j
				end

				break
			end

			local r, g, b = (last.r - first.r) / span, (last.g - first.g) / span, (last.b - first.b) / span
			if
				cost <= best
				and cost <= 20
				and r >= lowR
				and r <= highR
				and g >= lowG
				and g <= highG
				and b >= lowB
				and b <= highB
			then
				best, nextKey[i] = cost, j

				if best == 2 then
					break
				end
			end

			if pinned[j] then
				break
			end

			local slack = budgets[j] / span
			lowR, highR = math.max(lowR, r - slack), math.min(highR, r + slack)
			lowG, highG = math.max(lowG, g - slack), math.min(highG, g + slack)
			lowB, highB = math.max(lowB, b - slack), math.min(highB, b + slack)
			if lowR > highR or lowG > highG or lowB > highB then
				break
			end
		end

		costs[i] = best
	end

	if (costs[1] or 21) > 20 then
		return nil, work
	end

	local result = {}
	local index: number? = 1
	while index do
		table.insert(result, points[index])
		index = nextKey[index]
	end

	return result, work
end

local function sparseFit(
	raw: { Point },
	candidates: { Point },
	policy: SparseFit,
	checkpoint: (() -> ())?
): ({ Point }?, number)
	local required, preferred, budgets = {}, {}, {}

	for i, p in raw do
		local step = (i > 1 and raw[i - 1].t == p.t) or (i < #raw and raw[i + 1].t == p.t)
		required[i] = step
		preferred[i] = step or policy.preferred[p.t] == true
		budgets[i] = math.min(policy.accurate[p.t] or policy.budget, policy.budget)
	end

	local points, work = shortestFit(candidates, preferred, budgets, checkpoint)
	if not points then
		local retry, extraWork = shortestFit(candidates, required, budgets, checkpoint)
		return retry, work + extraWork
	end

	return points, work
end

function Compiler.fit(
	raw: { Types.ColorPoint },
	definition: Types.PropertyDefinition,
	revision: number,
	keepKnots: boolean,
	checkpoint: (() -> ())?,
	sparse: SparseFit?
): Types.CompiledArtifact
	local result = emptyArtifact(definition, revision)

	if raw[1].t < 0 or raw[#raw].t > 1 then
		result.diagnostics = { "Color time is outside the native domain" }
		return result
	end

	if raw[1].t > 0 or raw[#raw].t < 1 then
		raw = table.clone(raw)
	end

	if raw[1].t > 0 then
		local p = table.clone(raw[1])
		p.t = 0
		table.insert(raw, 1, p)
	end

	if raw[#raw].t < 1 then
		local p = table.clone(raw[#raw])
		p.t = 1
		table.insert(raw, p)
	end

	local candidates = {}
	local zones: { { left: number, right: number } } = {}

	for i, p in raw do
		local t = Numeric.nativeFloat(p.t) or p.t
		if i > 1 and p.t > raw[i - 1].t and t <= candidates[i - 1].t then
			result.diagnostics = { "Distinct color times collapse in native storage" }
			return result
		end

		table.insert(candidates, {
			t = t,
			r = Numeric.nativeFloat(p.r) or p.r,
			g = Numeric.nativeFloat(p.g) or p.g,
			b = Numeric.nativeFloat(p.b) or p.b,
		})

		if i > 1 and p.t == raw[i - 1].t and t ~= p.t and distance(p, raw[i - 1]) > 0 then
			table.insert(zones, { left = math.min(t, p.t), right = math.max(t, p.t) })
		end
	end

	local points: { Point }

	if sparse then
		local fitted, work = sparseFit(raw, candidates, sparse, checkpoint)
		result.work = work

		if not fitted then
			result.diagnostics =
				{ "Brightness exceeds the native Color key budget at the current tolerance." }

			return result
		end

		points = fitted
	else
		local selected: { [number]: boolean } = { [1] = true, [#candidates] = true }
		local count = if #candidates == 1 then 1 else 2

		if keepKnots and #candidates <= 20 then
			for i = 1, #candidates do
				selected[i] = true
			end

			count = #candidates
		else
			for i = 2, #candidates do
				if
					candidates[i].t == candidates[i - 1].t
					and distance(candidates[i], candidates[i - 1]) > 0
				then
					for _, j in { i - 1, i } do
						if not selected[j] then
							selected[j] = true
							count += 1
						end
					end
				end
			end
		end

		if count > 20 then
			result.diagnostics = {
				"Native preview held: hard transitions exceed 20 keys. Last valid color and author draft retained.",
			}

			return result
		end

		local function output(): { Types.ColorPoint }
			local knots = {}

			for i, p in candidates do
				if selected[i] then
					table.insert(knots, p)
				end
			end

			return knots
		end

		points = output()

		while count < 20 do
			if checkpoint then
				checkpoint()
			end

			local worst, index = 0, nil :: number?

			-- Candidates and selected knots are already ordered. A forward cursor
			-- gives the same right-hand sample (including coincident stops) without
			-- a fresh binary search or temporary RGB table for every candidate.
			local sampleIndex = 1

			for i, p in candidates do
				if selected[i] then
					continue
				end

				while sampleIndex < #points and points[sampleIndex + 1].t <= p.t do
					sampleIndex += 1
				end

				local a, b = points[sampleIndex], points[math.min(sampleIndex + 1, #points)]
				local u = if b.t > a.t then math.clamp((p.t - a.t) / (b.t - a.t), 0, 1) else 0
				local e = math.max(
					math.abs(p.r - (a.r + (b.r - a.r) * u)),
					math.abs(p.g - (a.g + (b.g - a.g) * u)),
					math.abs(p.b - (a.b + (b.b - a.b) * u))
				)

				result.work += 1

				if e > worst then
					worst, index = e, i
				end
			end

			if not index or worst < 1e-7 then
				break
			end

			selected[index] = true
			count += 1
			points = output()
		end
	end

	-- Differences of piecewise linear RGB functions reach extrema at their
	-- joint knots, considering both limits at every discontinuity.
	local times = {}

	for _, p in raw do
		table.insert(times, p.t)
	end

	for _, p in points do
		table.insert(times, p.t)
	end

	local error, fullError = 0, 0
	local verify = if sparse then sparse.verify else nil
	local verified = true
	-- The same joint knots certify any stricter bound on a linear subinterval.
	-- At a quantized step, use the matched sides of its bounded time zone.
	local function errorAt(t: number, side: string, quantized: boolean): number
		local actual = Gradient.sample(points, t, side)
		if verify and not quantized and not verify(t, side, actual) then
			verified = false
		end

		return distance(Gradient.sample(raw, t, side), actual)
	end

	for _, t in times do
		if checkpoint then
			checkpoint()
		end

		local quantized = false

		for _, z in zones do
			if t >= z.left and t <= z.right then
				quantized = true
				break
			end
		end

		for _, side in { "left", "right" } do
			local e = errorAt(t, side, quantized)
			fullError = math.max(fullError, e)

			if not quantized then
				error = math.max(error, e)
			end

			result.work += 1
		end
	end

	local width = 0

	for _, z in zones do
		error = math.max(error, errorAt(z.left, "left", false), errorAt(z.right, "right", false))
		width = math.max(width, z.right - z.left)
	end

	result.error = fullError
	result.continuousError = error

	if not verified then
		result.diagnostics = { "Native Color would change the tint at normal brightness" }
		return result
	end

	if #zones > 0 then
		result.stepTransitions = true
		result.transitionWidth = width
		result.diagnostics = {
			"Step times quantized to native float32; continuous error excludes only those bounded time intervals",
		}
	end

	result.status = if error < 1e-7 and #zones == 0 then "Exact" else "Approximate"
	result.colorPoints = points
	return result
end

function Compiler.compile(
	doc: Types.Document,
	definition: Types.PropertyDefinition,
	revision: number
): Types.CompiledArtifact
	if doc.source.kind ~= "ColorGradient" then
		local result = emptyArtifact(definition, revision)
		result.status = "Unsupported"
		result.diagnostics = { "Color backend requires a gradient" }

		return result
	end

	local err = Gradient.validate(doc.source, definition.maxAuthorKeys)
	if err then
		local result = emptyArtifact(definition, revision)
		result.diagnostics = { err }
		return result
	end

	return Compiler.fit(Gradient.points(doc.source), definition, revision, #doc.source.channels.r.keys > 1)
end

return Compiler
