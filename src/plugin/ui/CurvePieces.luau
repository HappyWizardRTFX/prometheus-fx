--!strict
-- Rendering detail is separate from the bounded mathematical approximation.
local Range = require(script.Parent.Parent.Shared.ValueRange)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Polynomials = require(script.Parent.Parent.Shared.curves.CurvePolynomials)

local Pieces = {}

type Run = { points: { Vector2 }, left: { Vector2 }, right: { Vector2 }, kind: string, outside: boolean }

function Pieces.build(
	runs: { Run },
	size: Vector2,
	checkpoint: (() -> ())?,
	margin: number?
): ({ Run }, number, boolean)
	local gutter = margin or 0
	local leftEdge, topEdge, rightEdge, bottomEdge = -gutter, -gutter, size.X + gutter, size.Y + gutter

	-- The measured256-key workload already has780 short visible controls.
	-- Reuse that exact geometry rather than reallocating all four arrays.
	local unchanged, total, scanned = true, 0, 0

	for _, run in runs do
		total += #run.points

		for i = 1, #run.points - 1 do
			scanned += 1
			if checkpoint and scanned % 64 == 0 then
				checkpoint()
			end

			local a, d = run.points[i], run.points[i + 1]
			local b, c = a + run.right[i], d + run.left[i + 1]
			if
				math.min(a.X, b.X, c.X, d.X) < leftEdge
				or math.max(a.X, b.X, c.X, d.X) > rightEdge
				or math.min(a.Y, b.Y, c.Y, d.Y) < topEdge
				or math.max(a.Y, b.Y, c.Y, d.Y) > bottomEdge
				or (b - a).Magnitude + (c - b).Magnitude + (d - c).Magnitude > 24
			then
				unchanged = false
				break
			end
		end

		if not unchanged then
			break
		end
	end

	if unchanged then
		return runs, total, false
	end

	local output: { Run } = {}
	local points, visited, limited = 0, 0, false

	for _, run in runs do
		local active: Run? = nil
		local function append(a: Vector2, b: Vector2, c: Vector2, d: Vector2)
			if not active then
				local created: Run = {
					points = { a },
					left = { Vector2.zero },
					right = { Vector2.zero },
					kind = run.kind,
					outside = run.outside,
				}
				active = created

				table.insert(output, created)
				points += 1
			end

			local current = active :: Run
			current.right[#current.points] = b - a
			table.insert(current.points, d)
			table.insert(current.left, c - d)
			table.insert(current.right, Vector2.zero)
			points += 1
		end

		local function split(a: Vector2, b: Vector2, c: Vector2, d: Vector2, depth: number)
			visited += 1
			if checkpoint and visited % 64 == 0 then
				checkpoint()
			end

			if
				math.max(a.Y, b.Y, c.Y, d.Y) < topEdge
				or math.min(a.Y, b.Y, c.Y, d.Y) > bottomEdge
				or math.max(a.X, b.X, c.X, d.X) < leftEdge
				or math.min(a.X, b.X, c.X, d.X) > rightEdge
			then
				active = nil
				return
			end

			local polygon = (b - a).Magnitude + (c - b).Magnitude + (d - c).Magnitude
			if polygon > 24 and depth < 24 then
				local ab, bc, cd = (a + b) / 2, (b + c) / 2, (c + d) / 2
				local abc, bcd = (ab + bc) / 2, (bc + cd) / 2
				local mid = (abc + bcd) / 2
				split(a, ab, abc, mid, depth + 1)
				split(mid, bcd, cd, d, depth + 1)
			else
				limited = limited or polygon > 24.001
				append(a, b, c, d)
			end
		end

		local function clipped(a: Vector2, b: Vector2, c: Vector2, d: Vector2)
			local minX, maxX = math.min(a.X, b.X, c.X, d.X), math.max(a.X, b.X, c.X, d.X)
			local minY, maxY = math.min(a.Y, b.Y, c.Y, d.Y), math.max(a.Y, b.Y, c.Y, d.Y)
			if minX >= leftEdge and maxX <= rightEdge and minY >= topEdge and maxY <= bottomEdge then
				split(a, b, c, d, 0)
				return
			end

			if maxX < leftEdge or minX > rightEdge or maxY < topEdge or minY > bottomEdge then
				active = nil
				return
			end

			local function coefficients(p: number, q: number, r: number, s: number): { number }
				return { p, 3 * (q - p), 3 * (p - 2 * q + r), -p + 3 * q - 3 * r + s }
			end

			local x, y = coefficients(a.X, b.X, c.X, d.X), coefficients(a.Y, b.Y, c.Y, d.Y)
			local cuts = { 0, 1 }

			local boundaries = {
				{ polynomial = x, level = leftEdge },
				{ polynomial = x, level = rightEdge },
				{ polynomial = y, level = topEdge },
				{ polynomial = y, level = bottomEdge },
			}
			for _, boundary in boundaries do
				local roots = Range.roots(boundary.polynomial, boundary.level, checkpoint)
				for _, u in roots do
					table.insert(cuts, u)
				end
			end

			table.sort(cuts)

			local function bounded(p: Vector2): Vector2
				return Vector2.new(math.clamp(p.X, leftEdge, rightEdge), math.clamp(p.Y, topEdge, bottomEdge))
			end

			for i = 1, #cuts - 1 do
				local l, r = cuts[i], cuts[i + 1]
				if r - l <= 1e-12 then
					continue
				end

				local mid = (l + r) / 2
				local mx, my = Curve.polynomial(x, mid), Curve.polynomial(y, mid)
				if mx < leftEdge or mx > rightEdge or my < topEdge or my > bottomEdge then
					active = nil
					continue
				end

				-- Restrict the actual cubic at its viewport intersections before Path2D sees it.
				-- Only derived drawing controls change; authored values and tangents stay intact.
				local xp, yp = Polynomials.restrict(x, l, r), Polynomials.restrict(y, l, r)
				local first = Vector2.new(xp[1], yp[1])
				local last = Vector2.new(Curve.polynomial(xp, 1), Curve.polynomial(yp, 1))
				local right = first + Vector2.new(xp[2], yp[2]) / 3

				local left = last
					- Vector2.new(xp[2] + 2 * xp[3] + 3 * xp[4], yp[2] + 2 * yp[3] + 3 * yp[4]) / 3
				split(bounded(first), right, left, bounded(last), 0)
			end
		end

		for i = 1, #run.points - 1 do
			local a, d = run.points[i], run.points[i + 1]
			clipped(a, a + run.right[i], d + run.left[i + 1], d)
		end
	end

	return output, points, limited
end

return Pieces
