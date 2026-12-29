--!strict
local Geometry = {}

export type Projection = {
	drawable: boolean,
	known: boolean,
	rendered: Vector2,
	limit: Vector2,
	offset: Vector2,
	center: Vector2,
	zoom: number,
}

local function finite(value: number): boolean
	return value == value and math.abs(value) < math.huge
end

function Geometry.validSize(value: any): boolean
	return typeof(value) == "Vector2" and finite(value.X) and finite(value.Y) and value.X > 0 and value.Y > 0
end

function Geometry.project(
	viewport: Vector2,
	size: Vector2?,
	zoom: number,
	offset: Vector2,
	previewFrame: boolean?,
	inset: number?,
	verticalInsets: Vector2?
): Projection
	local area = Vector2.new(viewport.X - 2 * (inset or 0), viewport.Y)
	local center = Vector2.zero
	local panArea = viewport

	if area.X <= 0 and verticalInsets then
		area = Vector2.new(viewport.X, viewport.Y - verticalInsets.X - verticalInsets.Y)
		center = Vector2.new(0, (verticalInsets.X - verticalInsets.Y) / 2)
		panArea = area
	end

	local drawable = Geometry.validSize(area)
	local known = Geometry.validSize(size)
	local scale = if finite(zoom) then math.clamp(zoom, 0.25, 8) else 1
	local rendered = if drawable then area * scale else Vector2.zero
	local fitSize = if known then size elseif previewFrame then Vector2.one else nil
	if drawable and fitSize then
		local fit = math.min(area.X / fitSize.X, area.Y / fitSize.Y)
		rendered = fitSize * fit * scale
	end

	local limit = if drawable and known
		then Vector2.new(math.max(0, (rendered.X - panArea.X) / 2), math.max(0, (rendered.Y - panArea.Y) / 2))
		else Vector2.zero

	return {
		drawable = drawable,
		known = known,
		rendered = rendered,
		limit = limit,
		center = center,
		offset = Vector2.new(
			math.clamp(if finite(offset.X) then offset.X else 0, -limit.X, limit.X),
			math.clamp(if finite(offset.Y) then offset.Y else 0, -limit.Y, limit.Y)
		),
		zoom = scale,
	}
end

function Geometry.reframe(offset: Vector2, before: Vector2, after: Vector2): Vector2
	return if Geometry.validSize(before) and Geometry.validSize(after)
		then Vector2.new(offset.X * after.X / before.X, offset.Y * after.Y / before.Y)
		else offset
end

-- Concept A: ID field (+ Recent) above, FROM DISK caption, strip, action bar
-- and status below. Fit/zoom and Background float inside the canvas.
Geometry.bottomReserve = 162

function Geometry.layout(width: number, height: number, top: number, reserve: number?)
	local w = if finite(width) then math.max(0, width - 24) else 0
	local h = if finite(height) and finite(top)
		then math.max(0, height - top - (reserve or Geometry.bottomReserve))
		else 0

	return { viewport = Vector2.new(w, h), top = top }
end

return Geometry
