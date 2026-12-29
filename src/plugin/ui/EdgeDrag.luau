--!strict
-- An immutable grab plus current-view unprojection: reversal has no drift debt.
local Viewport = require(script.Parent.Viewport)

local Edge = {}
function Edge.new(
	start: Vector2,
	bounds: Viewport.Bounds,
	size: Vector2,
	anchor: number,
	minimum: number?,
	maximum: number?,
	growSpeed: number?,
	lowest: number?,
	highest: number?,
	direction: number?
)
	-- Grow speed scales only how fast the view expands; 1 keeps the original rate.
	local speed = if type(growSpeed) == "number"
			and growSpeed > 0
			and growSpeed < math.huge
		then growSpeed
		else 1

	local view = table.clone(bounds)
	local initialSpan = bounds.top - bounds.bottom
	local height = math.max(1, size.Y)
	local zone = math.clamp(height * 0.08, 12, 32)
	local grab = start.Y - (bounds.top - anchor) / initialSpan * height
	local ceiling = math.max(10000, math.abs(anchor) * 2, initialSpan * 2)
	local viewLow = math.min(bounds.bottom, minimum or -1e12)
	local viewHigh = math.max(bounds.top, maximum or 1e12)

	return {
		update = function(
			point: Vector2,
			seconds: number,
			enabled: boolean | string,
			low: number,
			high: number
		): (number, Viewport.Bounds?, boolean?)
			if low > high then
				return 0, nil
			end

			if point.Y == start.Y and Viewport.same(bounds, view) then
				return 0, nil
			end

			if enabled == "Stop" then
				low = math.max(low, math.min(0, bounds.bottom - anchor))
				high = math.min(high, math.max(0, bounds.top - anchor))
			end

			if low > high then
				return 0, nil, true
			end

			if enabled == false or enabled == "Free" or enabled == "Stop" then
				local wanted = -(point.Y - start.Y) / height * initialSpan
				local applied = math.clamp(wanted, low, high)
				return applied, nil, applied ~= wanted
			end

			local authoredLow, authoredHigh = low, high
			low, high = math.max(low, -ceiling - anchor), math.min(high, ceiling - anchor)
			if low > high then
				return 0, nil
			end

			local before = table.clone(view)
			local keyY = math.clamp(point.Y - grab, 0, height)
			local wantedBefore = view.top - keyY / height * (view.top - view.bottom) - anchor

			local pressure = if point.Y < zone
				then math.clamp((zone - point.Y) / zone, 0, 2)
				else if point.Y > height - zone
					then -math.clamp((point.Y - height + zone) / zone, 0, 2)
					else 0

			local span = view.top - view.bottom
			local effective = math.min(span, 10) + 0.1 * math.max(0, span - 10)
			local growth = pressure ^ 2 * 1.5 * speed * effective * math.clamp(seconds, 0, 0.05)

			if pressure > 0 and wantedBefore < high and direction ~= -1 then
				view.top = math.min(viewHigh, view.top + growth)
			elseif pressure < 0 and wantedBefore > low and direction ~= 1 then
				view.bottom = math.max(viewLow, view.bottom - growth)
			end

			local wanted = view.top - keyY / height * (view.top - view.bottom) - anchor
			local screenLow = math.min(0, view.bottom - (lowest or anchor))
			local screenHigh = math.max(0, view.top - (highest or anchor))
			low, high = math.max(low, screenLow), math.min(high, screenHigh)
			if low > high then
				return 0, if Viewport.same(before, view) then nil else table.clone(view), true
			end

			local applied = math.clamp(wanted, low, high)

			-- A Grow viewport edge can constrain this frame while the graph is still expanding.
			local limited = wanted < authoredLow
				or wanted > authoredHigh
				or (pressure > 0 and applied == authoredHigh)
				or (pressure < 0 and applied == authoredLow)

			return applied, if Viewport.same(before, view) then nil else table.clone(view), limited
		end,
	}
end

return Edge
