--!strict
local Layout = {}

export type Saved = { left: number, right: number, top: number, height: number }
export type Rect = { x: number, y: number, width: number, height: number }

Layout.defaultHeight, Layout.defaultInset, Layout.defaultTop = 56, 22, 45

-- These saved-layout limits predate the current factory rectangle.
Layout.minHeight, Layout.maxHeight = 27.5, 141
local margin = 10

local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end

function Layout.read(raw: any): Saved?
	if
		type(raw) ~= "table"
		or not finite(raw.left)
		or not finite(raw.right)
		or not finite(raw.top)
		or not finite(raw.height)
		or raw.left >= raw.right
	then
		return nil
	end

	return {
		left = math.clamp(raw.left, 0, 1),
		right = math.clamp(raw.right, 0, 1),
		top = math.clamp(raw.top, 32, 116),
		height = math.clamp(raw.height, Layout.minHeight, Layout.maxHeight),
	}
end

local function factoryWidth(width: number): number
	return math.max(1, width - 2 * Layout.defaultInset)
end

function Layout.rect(width: number, saved: Saved?): Rect
	if not saved then
		local span = factoryWidth(width)
		return { x = (width - span) / 2, y = Layout.defaultTop, width = span, height = Layout.defaultHeight }
	end

	local available = math.max(1, width - 2 * margin)
	local limit = math.min(margin, width / 2)
	local minimum = math.min(140, available, factoryWidth(width))
	local left = math.clamp(saved.left * width, limit, math.max(limit, width - minimum - limit))
	local right = math.clamp(saved.right * width, left + minimum, math.max(left + minimum, width - limit))

	return { x = left, y = saved.top, width = right - left, height = saved.height }
end

function Layout.drag(rect: Rect, width: number, side: Vector2, delta: Vector2): Saved
	local available = math.max(1, width - 2 * margin)
	local minimum = math.min(140, available, rect.width)
	local left, right = rect.x, rect.x + rect.width
	local top, bottom = rect.y, rect.y + rect.height

	if side.X < 0 then
		left = math.clamp(left + delta.X, math.min(margin, right - minimum), right - minimum)
	elseif side.X > 0 then
		right = math.clamp(right + delta.X, left + minimum, math.max(left + minimum, width - margin))
	end

	if side.Y < 0 then
		top = math.clamp(
			top + delta.Y,
			math.max(32, bottom - Layout.maxHeight),
			math.min(116, bottom - Layout.minHeight)
		)
	elseif side.Y > 0 then
		bottom = math.clamp(bottom + delta.Y, top + Layout.minHeight, top + Layout.maxHeight)
	end

	return { left = left / width, right = right / width, top = top, height = bottom - top }
end

return Layout
