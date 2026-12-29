--!strict
local Viewport = {}

export type Bounds = { left: number, right: number, bottom: number, top: number }

function Viewport.step(span: number, pixels: number): number
	local raw = math.max(1e-12, span) / math.max(2, pixels / 70)
	local power = 10 ^ math.floor(math.log10(raw))
	local n = raw / power

	return power * (if n <= 1 then 1 else if n <= 2 then 2 else if n <= 5 then 5 else 10)
end

-- Both time rulers use 10px Gotham. Keep their 0 and 1 endpoints and drop
-- intermediate labels symmetrically when adjacent decimal text would overlap.
local timeLabelWidth = 0

for digit = 1, 9 do
	local width = game:GetService("TextService")
		:GetTextSize("0." .. digit, 10, Enum.Font.Gotham, Vector2.new(100, 50)).X

	timeLabelWidth = math.max(timeLabelWidth, width)
end

function Viewport.timeLabelStride(unitWidth: number): number
	for _, stride in { 1, 2, 5 } do
		if unitWidth * stride / 10 >= timeLabelWidth + 4 then
			return stride
		end
	end

	return 10
end

function Viewport.snap(value: number, step: number): number
	return math.round(value / step) * step
end

function Viewport.project(bounds: Bounds, size: Vector2, t: number, v: number): Vector2
	local x = (t - bounds.left) / (bounds.right - bounds.left) * size.X
	local y = (bounds.top - v) / (bounds.top - bounds.bottom) * size.Y

	-- A rejected draft may contain values beyond native/GUI float range. Keep
	-- rendering bounded while showing its diagnostic and preserving the last result.
	return Vector2.new(
		math.clamp(if x == x then x else 0, -100000, 100000),
		math.clamp(if y == y then y else 0, -100000, 100000)
	)
end

function Viewport.unproject(bounds: Bounds, size: Vector2, point: Vector2): Vector2
	return Vector2.new(
		bounds.left + point.X / math.max(1, size.X) * (bounds.right - bounds.left),
		bounds.top - point.Y / math.max(1, size.Y) * (bounds.top - bounds.bottom)
	)
end

function Viewport.zoom(bounds: Bounds, center: Vector2, factor: number, valueOnly: boolean?): Bounds
	return {
		left = if valueOnly then bounds.left else center.X + (bounds.left - center.X) * factor,
		right = if valueOnly then bounds.right else center.X + (bounds.right - center.X) * factor,
		bottom = center.Y + (bounds.bottom - center.Y) * factor,
		top = center.Y + (bounds.top - center.Y) * factor,
	}
end

function Viewport.lock(bounds: Bounds, minimum: number, maximum: number, margin: number): Bounds
	local result = table.clone(bounds)
	local pad = (maximum - minimum) * margin
	result.left, result.right = minimum - pad, maximum + pad

	return result
end

function Viewport.fitVertical(
	bottom: number,
	top: number,
	selection: boolean,
	minimumSpan: number?
): (number, number)
	local span = math.max(minimumSpan or (if selection then 1e-6 else 0.2), top - bottom)
	local center = (bottom + top) / 2
	return center - span * 0.6, center + span * 0.6
end

function Viewport.same(a: Bounds?, b: Bounds): boolean
	return a ~= nil and a.left == b.left and a.right == b.right and a.bottom == b.bottom and a.top == b.top
end

function Viewport.expand(
	bounds: Bounds,
	before: { bottom: number, top: number }?,
	after: { bottom: number, top: number },
	focus: { bottom: number, top: number }?
): Bounds
	local result = table.clone(bounds)
	local padding = math.max(0.02, (bounds.top - bounds.bottom) * 0.1)

	if (not before or after.bottom < before.bottom - 1e-8) and after.bottom < bounds.bottom then
		result.bottom = after.bottom - padding
	end

	if (not before or after.top > before.top + 1e-8) and after.top > bounds.top then
		result.top = after.top + padding
	end

	if focus then
		if focus.bottom < result.bottom then
			result.bottom = focus.bottom - padding
		end

		if focus.top > result.top then
			result.top = focus.top + padding
		end
	end

	return result
end

return Viewport
