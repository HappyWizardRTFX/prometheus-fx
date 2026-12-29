--!strict
local Placement = {}

export type Rect = { x: number, y: number, width: number, height: number }

function Placement.calculate(bounds: Vector2, anchor: Rect, desired: Vector2): Rect
	local availableWidth, availableHeight = math.max(0, bounds.X - 8), math.max(0, bounds.Y - 8)
	local width = math.min(math.max(0, desired.X), availableWidth)
	local below = math.max(0, bounds.Y - 4 - (anchor.y + anchor.height + 4))
	local above = math.max(0, anchor.y - 8)
	local down = desired.Y <= below or below >= above
	local height = math.min(math.max(0, desired.Y), availableHeight, if down then below else above)
	local x = math.clamp(anchor.x, math.min(4, bounds.X), math.max(4, bounds.X - width - 4))
	local y = if down then anchor.y + anchor.height + 4 else anchor.y - height - 4
	y = math.clamp(y, math.min(4, bounds.Y), math.max(4, bounds.Y - height - 4))

	return { x = x, y = y, width = width, height = height }
end

return Placement
