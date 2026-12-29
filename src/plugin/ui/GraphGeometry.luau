--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Viewport = require(script.Parent.Viewport)
local Pieces = require(script.Parent.CurvePieces)
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)

local Geometry = {}

export type Run = {
	points: { Vector2 },
	left: { Vector2 },
	right: { Vector2 },
	kind: string,
	outside: boolean,
}

export type Hold = { a: Vector2, b: Vector2, outside: boolean, kind: string? }

export type Result = {
	runs: { Run },
	fillRuns: { Run }?,
	limited: boolean,
	points: number,
	holds: { Hold }?,
	holdCapacity: number?,
	contacts: { ValueRange.Contact }?,
}

local Polynomials = require(script.Parent.Parent.Shared.curves.CurvePolynomials)

local interval, combine = Polynomials.interval, Polynomials.combine

function Geometry.detail(result: Result, size: Vector2, checkpoint: (() -> ())?, margin: number?): Result
	-- Fill needs both canonical contours even when a complete contour lies
	-- outside the viewport and is correctly removed from the stroked paths.
	result.fillRuns = result.fillRuns or result.runs
	local strokeRuns: { Run } = {}

	for _, run in result.runs do
		local start = run.points[1]
		local flat = run.kind == "center" and #run.points > 1
		if flat then
			for i, point in run.points do
				if
					math.abs(point.Y - start.Y) >= 1e-5
					or math.abs(run.left[i].Y) >= 1e-5
					or math.abs(run.right[i].Y) >= 1e-5
				then
					flat = false
					break
				end
			end
		end

		if flat then
			local holds = result.holds or {}
			result.holds = holds

			table.insert(
				holds,
				{ a = start, b = run.points[#run.points], outside = run.outside, kind = run.kind }
			)
		else
			table.insert(strokeRuns, run)
		end
	end

	local subdivided, count, limited = Pieces.build(strokeRuns, size, checkpoint, margin)
	result.runs, result.points = subdivided, count
	result.limited = result.limited or limited

	return result
end

function Geometry.build(
	source: Types.ValueSource,
	bounds: Viewport.Bounds,
	size: Vector2,
	checkpoint: (() -> ())?,
	definition: Types.PropertyDefinition?,
	revision: number?,
	margin: number?
): Result
	local result: Result = { runs = {}, limited = false, points = 0, holds = {}, holdCapacity = 6 }
	local v, e = source.channels.value, source.channels.envelope
	if not v or size.X <= 0 or size.Y <= 0 then
		return result
	end

	local cuts = { bounds.left, bounds.right }

	for _, t in { v.domain.min, v.domain.max } do
		if t > bounds.left and t < bounds.right then
			table.insert(cuts, t)
		end
	end

	for _, c in { v, e } do
		if c then
			for _, k in c.keys do
				if c == v and k.interpolation == "Constant" then
					result.holdCapacity = (result.holdCapacity or 6) + 1
				end

				if k.t > bounds.left and k.t < bounds.right then
					table.insert(cuts, k.t)
				end
			end
		end
	end

	table.sort(cuts)
	local unique = { cuts[1] }

	for i = 2, #cuts do
		if cuts[i] > unique[#unique] then
			table.insert(unique, cuts[i])
		end
	end

	local projected = definition ~= nil and ValueRange.active(definition)
	local identityCuts: { number }? = nil
	local identityIntervals: { [number]: boolean }? = nil

	if projected and definition then
		local partition = ValueRange.partition(source, unique, definition, checkpoint, revision)
		if partition.problem then
			error(partition.problem)
		end

		projected = not partition.identity
		identityCuts, identityIntervals = partition.identityCuts, partition.identityIntervals
		result.contacts = partition.contacts
		unique = { bounds.left }

		for _, t in partition.cuts do
			if t > bounds.left and t < bounds.right then
				table.insert(unique, t)
			end
		end

		table.insert(unique, bounds.right)
	end

	local active: { [string]: Run } = {}
	local lastCenter: Vector2? = nil
	local lastCenterOutside = false
	local leftCenter, rightCenter: Vector2? = nil, nil
	local lastEnvelope: { [string]: Vector2 } = {}

	local function project(t: number, value: number): Vector2
		return Viewport.project(bounds, size, t, value)
	end

	local function append(kind: string, outside: boolean, x: { number }, y: { number })
		local a = project(x[1], y[1])
		local b = project(x[1] + x[2] / 3, y[1] + y[2] / 3)
		local d = project(Curve.polynomial(x, 1), Curve.polynomial(y, 1))

		local c = project(
			Curve.polynomial(x, 1) - (x[2] + 2 * x[3] + 3 * x[4]) / 3,
			Curve.polynomial(y, 1) - (y[2] + 2 * y[3] + 3 * y[4]) / 3
		)
		local flat = math.abs(a.Y - d.Y) < 1e-5 and math.abs(b.Y - a.Y) < 1e-5 and math.abs(c.Y - a.Y) < 1e-5

		if kind == "center" then
			leftCenter, rightCenter = lastCenter, a

			if lastCenter and math.abs(lastCenter.X - a.X) < 1e-5 and (lastCenter - a).Magnitude > 1e-5 then
				table.insert(
					result.holds :: { Hold },
					{ a = lastCenter, b = a, outside = lastCenterOutside and outside, kind = kind :: string }
				)

				active[kind] = nil
			end

			lastCenter, lastCenterOutside = d, outside
		end

		local run = active[kind]

		if kind ~= "center" then
			local previous = lastEnvelope[kind]
			if
				previous
				and run
				and run.outside ~= outside
				and (previous ~= leftCenter or a ~= rightCenter)
				and math.abs(previous.X - a.X) < 1e-5
				and math.abs(previous.Y - a.Y) > 1e-5
			then
				table.insert(result.holds :: { Hold }, { a = previous, b = a, outside = false, kind = kind })
			end

			lastEnvelope[kind] = d
		end

		if not run or run.outside ~= outside then
			local created: Run = { points = {}, left = {}, right = {}, kind = kind, outside = outside }
			run = created
			active[kind] = created
			table.insert(result.runs, created)
		end

		local index = #run.points
		if index == 0 or (run.points[index] - a).Magnitude > 1e-5 then
			table.insert(run.points, a)
			table.insert(run.left, Vector2.zero)
			table.insert(run.right, Vector2.zero)
			result.points += 1
			index += 1
		end

		run.right[index] = b - a
		table.insert(run.points, d)
		table.insert(run.left, c - d)
		table.insert(run.right, Vector2.zero)
		result.points += 1

		-- Retain the existing envelope fallback for zero-height native paths.
		if flat and kind ~= "center" then
			table.insert(result.holds :: { Hold }, { a = a, b = d, outside = outside, kind = kind })
		end
	end

	local budget = math.max(2, math.floor(1200 / math.max(1, #unique - 1)))
	local identityIndex = 1
	local valueIndex, envelopeIndex = 1, 1

	for i = 1, #unique - 1 do
		if checkpoint and i % 8 == 0 then
			checkpoint()
		end

		local a, b = unique[i], unique[i + 1]
		local middle = (a + b) / 2
		while valueIndex < #v.keys and v.keys[valueIndex + 1].t <= middle do
			valueIndex += 1
		end

		if e then
			while envelopeIndex < #e.keys and e.keys[envelopeIndex + 1].t <= middle do
				envelopeIndex += 1
			end
		end

		local outside = (a + b) / 2 < v.domain.min or (a + b) / 2 > v.domain.max
		local rawPiece = false

		if identityCuts and identityIntervals then
			while identityIndex < #identityCuts - 1 and identityCuts[identityIndex + 1] <= a do
				identityIndex += 1
			end

			rawPiece = identityIntervals[identityIndex] == true
				and a >= identityCuts[identityIndex]
				and b <= identityCuts[identityIndex + 1]
		end

		if projected and definition and not rawPiece then
			local activeDefinition = definition

			for _, sign in { 0, 1, -1 } do
				local kind = if sign == 0 then "center" else if sign == 1 then "upper" else "lower"
				local x, y = ValueRange.polynomial(source, a, b, activeDefinition, sign)
				if x and y then
					append(kind, outside, x, y)
				else
					local count = 1
					local function subdivide(l: number, r: number, depth: number)
						if checkpoint and count % 8 == 0 then
							checkpoint()
						end

						local first, last =
							ValueRange.sample(source, l, activeDefinition),
							ValueRange.sample(source, r, activeDefinition)
						local lv, rv = first.value + sign * first.envelope, last.value + sign * last.envelope
						local low, high = ValueRange.errorBounds(source, l, r, activeDefinition, sign, lv, rv)
						local errorPixels = math.max(math.abs(low), math.abs(high))
							* size.Y
							/ (bounds.top - bounds.bottom)

						if errorPixels > 0.5 and count < budget and depth < 24 then
							count += 1
							local mid = (l + r) / 2
							subdivide(l, mid, depth + 1)
							subdivide(mid, r, depth + 1)
						else
							result.limited = result.limited or errorPixels > 0.5
							append(kind, outside, { l, r - l, 0, 0 }, { lv, rv - lv, 0, 0 })
						end
					end

					subdivide(a, b, 0)
				end
			end

			continue
		end

		local x, y = interval(v, a, b, valueIndex)
		local ex, ey = interval(e, a, b, envelopeIndex)

		if source.kind == "Constant" then
			x, y = ex, { source.constant or 0, 0, 0, 0 }
		end

		append("center", outside, x, y)

		for _, sign in { 1, -1 } do
			local kind = if sign == 1 then "upper" else "lower"
			local bx, by = combine(x, y, ex, ey, sign)
			if bx and by then
				append(kind, outside, bx, by)
			else
				local count = 1
				local function subdivide(l: number, r: number, depth: number)
					local _, vy = interval(v, l, r)
					local _, eny = interval(e, l, r)
					local lv, rv =
						vy[1] + sign * eny[1], Curve.polynomial(vy, 1) + sign * Curve.polynomial(eny, 1)

					local low, high = Curve.errorRange(v, l, r, vy[1], Curve.polynomial(vy, 1))
					local el, eh = 0, 0

					if e then
						el, eh = Curve.errorRange(e, l, r, eny[1], Curve.polynomial(eny, 1))
					end

					local error = (
						math.max(math.abs(low), math.abs(high)) + math.max(math.abs(el), math.abs(eh))
					)
						* size.Y
						/ (bounds.top - bounds.bottom)
					if error > 0.5 and count < budget and depth < 24 then
						count += 1
						local mid = (l + r) / 2
						subdivide(l, mid, depth + 1)
						subdivide(mid, r, depth + 1)
					else
						if error > 0.5 then
							result.limited = true
						end

						append(kind, outside, { l, r - l, 0, 0 }, { lv, rv - lv, 0, 0 })
					end
				end

				subdivide(a, b, 0)
			end
		end
	end

	local right = bounds.right
	local valueEnd = v.keys[valueIndex + 1]
	local envelopeEnd = if e then e.keys[envelopeIndex + 1] else nil

	local valueStep = source.kind ~= "Constant"
		and valueEnd
		and valueEnd.t == right
		and v.keys[valueIndex].interpolation == "Constant"

	local envelopeStep = e
		and envelopeEnd
		and envelopeEnd.t == right
		and e.keys[envelopeIndex].interpolation == "Constant"
	if lastCenter and (valueStep or envelopeStep) then
		local sample = if definition then ValueRange.sample(source, right, definition) else nil
		local value = if sample
			then sample.value
			elseif source.kind == "Constant" then source.constant or 0
			else Curve.evaluate(v, right)
		local at = project(right, value)
		local envelope = if sample then sample.envelope else if e then Curve.evaluate(e, right) else 0

		for _, kind in { "upper", "lower" } do
			local previous = lastEnvelope[kind]
			local final = project(right, value + (if kind == "upper" then envelope else -envelope))
			if
				previous
				and (previous ~= lastCenter or final ~= at)
				and math.abs(previous.Y - final.Y) > 1e-5
			then
				table.insert(
					result.holds :: { Hold },
					{ a = previous, b = final, outside = false, kind = kind }
				)
			end
		end

		if valueStep and math.abs(lastCenter.Y - at.Y) > 1e-5 then
			table.insert(
				result.holds :: { Hold },
				{ a = lastCenter, b = at, outside = false, kind = "center" }
			)
		end
	end

	return Geometry.detail(result, size, checkpoint, margin)
end

-- Pixel distance to the drawn center, including steep curves and step jumps.
-- Called on double-click, never on the ordinary drag/render path.
function Geometry.closest(result: Result, point: Vector2): (Vector2?, number)
	local closest: Vector2? = nil
	local distance = math.huge
	local function line(a: Vector2, b: Vector2): number
		local delta = b - a
		local u = if delta:Dot(delta) > 0
			then math.clamp((point - a):Dot(delta) / delta:Dot(delta), 0, 1)
			else 0
		local p = a + delta * u
		local d = (p - point).Magnitude
		if d < distance then
			closest, distance = p, d
		end

		return d
	end

	local function visit(a: Vector2, b: Vector2, c: Vector2, d: Vector2, depth: number)
		local delta = d - a
		local length = delta.Magnitude
		local flat = if length < 1e-6
			then math.max((b - a).Magnitude, (c - a).Magnitude)
			else math.max(
				math.abs(delta.X * (b.Y - a.Y) - delta.Y * (b.X - a.X)),
				math.abs(delta.X * (c.Y - a.Y) - delta.Y * (c.X - a.X))
			) / length

		if flat <= 0.25 or depth >= 18 then
			line(a, d)
			return
		end

		local ab, bc, cd = (a + b) / 2, (b + c) / 2, (c + d) / 2
		local abc, bcd = (ab + bc) / 2, (bc + cd) / 2
		local mid = (abc + bcd) / 2
		visit(a, ab, abc, mid, depth + 1)
		visit(mid, bcd, cd, d, depth + 1)
	end

	for _, run in result.runs do
		if run.kind == "center" and not run.outside then
			for i = 1, #run.points - 1 do
				local a, d = run.points[i], run.points[i + 1]
				visit(a, a + run.right[i], d + run.left[i + 1], d, 0)
			end
		end
	end

	local holds: { Hold } = result.holds or {}
	for _, hold in holds do
		if hold.kind == "center" and not hold.outside then
			line(hold.a, hold.b)
		end
	end

	return closest, distance
end

return Geometry
