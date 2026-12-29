--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Viewport = require(script.Parent.Viewport)
local Styles = require(script.Parent.GraphStyle)
local Space = require(script.Parent.GraphSpace)
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)

local Presentation = {}

function Presentation.keyPoint(
	bounds: Viewport.Bounds,
	size: Vector2,
	key: Types.Key,
	_recover: boolean,
	definition: Types.PropertyDefinition?
): Vector2
	local low: number? = nil
	local high: number? = nil

	if definition then
		low, high = ValueRange.limits(definition)
	end

	return Viewport.project(bounds, size, key.t, math.clamp(key.value, low or -math.huge, high or math.huge))
end

function Presentation.hitKey(
	curve: Types.ScalarCurve,
	bounds: Viewport.Bounds,
	size: Vector2,
	point: Vector2,
	radius: number,
	afterId: string?,
	recover: { [string]: boolean }?,
	definition: Types.PropertyDefinition?
): (Types.Key?, number?)
	if size.X <= 0 or size.Y <= 0 or not Space.contains(point, size) then
		return nil, nil
	end

	local hit: Types.Key? = nil
	local index: number? = nil
	local distance = radius
	local candidates: { { key: Types.Key, index: number } } = {}

	for i, key in curve.keys do
		local center =
			Presentation.keyPoint(bounds, size, key, recover ~= nil and recover[key.id] == true, definition)
		if not Space.contains(center, size) then
			continue
		end

		local d = (center - point).Magnitude
		if afterId and d <= radius then
			table.insert(candidates, { key = key, index = i })
		end

		if d <= distance then
			hit, index, distance = key, i, d
		end
	end

	if afterId and #candidates > 1 then
		for i, candidate in candidates do
			if candidate.key.id == afterId then
				local nextKey = candidates[i % #candidates + 1]
				return nextKey.key, nextKey.index
			end
		end
	end

	return hit, index
end

function Presentation.deletableKey(
	curve: Types.ScalarCurve,
	bounds: Viewport.Bounds,
	size: Vector2,
	point: Vector2,
	radius: number,
	recover: { [string]: boolean }?,
	definition: Types.PropertyDefinition?
): (Types.Key?, boolean)
	local key, index = Presentation.hitKey(curve, bounds, size, point, radius, nil, recover, definition)
	if not key or not index then
		return nil, false
	end

	return if #curve.keys > 1 then key else nil, #curve.keys == 1
end

function Presentation.marker(style: Styles.Style, selected: boolean, hovered: boolean): (Color3, number)
	return if selected then style.selected else style.point, if selected or hovered then 0 else 1
end

return Presentation
