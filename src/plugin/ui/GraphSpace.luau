--!strict
-- Data coordinates use Plot; canvas clipping includes its approved inset.
local Tokens = require(script.Parent.DesignTokens)

local Space = {}
Space.inset = Tokens.sizes.plotInset

function Space.contains(point: Vector2, size: Vector2): boolean
	local pad = Space.inset
	return point.X >= -pad and point.Y >= -pad and point.X <= size.X + pad and point.Y <= size.Y + pad
end

function Space.inPlot(point: Vector2, size: Vector2): boolean
	return point.X >= 0 and point.Y >= 0 and point.X <= size.X and point.Y <= size.Y
end

function Space.canvasPoint(point: Vector2): Vector2
	return point + Vector2.new(Space.inset, Space.inset)
end

return Space
