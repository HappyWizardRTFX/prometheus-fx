--!strict
-- Display recovery geometry only. Never changes authored values or weights.
local Placement = {}

local function unit(vector: Vector2): Vector2?
	local x, y = vector.X, vector.Y
	if x ~= x or y ~= y then
		return nil
	end

	local scale = math.max(math.abs(x), math.abs(y))
	if scale <= 1e-8 then
		return nil
	end

	if scale == math.huge then
		x = if math.abs(x) == math.huge then math.sign(x) else 0
		y = if math.abs(y) == math.huge then math.sign(y) else 0
	else
		x, y = x / scale, y / scale
	end

	local length = math.sqrt(x * x + y * y)
	return Vector2.new(x / length, y / length)
end

function Placement.inside(point: Vector2, size: Vector2): Vector2
	local x = if point.X == point.X then point.X else size.X / 2
	local y = if point.Y == point.Y then point.Y else size.Y / 2
	return Vector2.new(math.clamp(x, 8, math.max(8, size.X - 8)), math.clamp(y, 8, math.max(8, size.Y - 8)))
end

function Placement.envelope(origin: Vector2, desired: Vector2, _size: Vector2, upper: boolean): Vector2
	local distance = math.max(18, math.abs(desired.Y - origin.Y))
	return origin + Vector2.new(0, if upper then -distance else distance)
end

function Placement.tangent(
	origin: Vector2,
	desired: Vector2,
	size: Vector2,
	fallback: Vector2,
	occupied: { Vector2 },
	requestedLength: number?,
	minimumLength: number?
): (Vector2, boolean)
	local anchor = origin
	local vector = desired - origin
	local length = vector.Magnitude
	local direction = unit(vector) or unit(fallback) or Vector2.new(1, 0)
	local minimum = minimumLength or 18
	local distance = math.max(requestedLength or length, minimum)

	-- Plot has an eight-pixel canvas inset. A five-pixel-radius handle at
	-- minus two remains fully inside that canvas, including at corner keys.
	local left, top, right, bottom = -2, -2, size.X + 2, size.Y + 2

	-- Shorten along the same ray before using a recovery affordance. Clamping
	-- X/Y independently would change the displayed slope near an edge.
	if direction.X > 1e-8 then
		distance = math.min(distance, (right - anchor.X) / direction.X)
	elseif direction.X < -1e-8 then
		distance = math.min(distance, (left - anchor.X) / direction.X)
	end

	if direction.Y > 1e-8 then
		distance = math.min(distance, (bottom - anchor.Y) / direction.Y)
	elseif direction.Y < -1e-8 then
		distance = math.min(distance, (top - anchor.Y) / direction.Y)
	end

	local function usable(point: Vector2): boolean
		if (point - anchor).Magnitude < minimum - 0.01 then
			return false
		end

		for _, other in occupied do
			if (point - other).Magnitude < 14 then
				return false
			end
		end

		return true
	end

	local point = anchor + direction * math.max(0, distance)
	if not usable(point) then
		for nextDistance = distance + 1, 64 do
			local candidate = anchor + direction * nextDistance
			if candidate.X < left or candidate.X > right or candidate.Y < top or candidate.Y > bottom then
				break
			end

			if usable(candidate) then
				point = candidate
				break
			end
		end
	end

	if not usable(point) then
		local best, score = point, -math.huge

		for _, radius in { minimum, math.max(32, minimum) } do
			for i = 0, 15 do
				local angle = i * math.pi / 8
				local offset = Vector2.new(math.cos(angle), math.sin(angle)) * radius
				local candidate = Vector2.new(
					math.clamp(anchor.X + offset.X, left, right),
					math.clamp(anchor.Y + offset.Y, top, bottom)
				)
				local delta = candidate - anchor
				local alignment = if delta.Magnitude > 0 then delta.Unit:Dot(direction) else -2

				if delta.X * direction.X >= -1e-8 and usable(candidate) and alignment > score then
					best, score = candidate, alignment
				end
			end
		end

		point = best
	end

	local separation = (point - desired).Magnitude
	return point, separation ~= separation or separation > 0.25
end

return Placement
