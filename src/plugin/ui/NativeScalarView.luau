--!strict
-- Read-only rendering for native discontinuities. This never feeds duplicate
-- times into the strictly ordered cubic author model or changes the emitter.
local Types = require(script.Parent.Parent.Shared.Types)
local Geometry = require(script.Parent.GraphGeometry)
local Viewport = require(script.Parent.Viewport)

local Native = {}
function Native.bounds(snapshot: Types.NativeSnapshot)
	local low, high, centerLow, centerHigh = math.huge, -math.huge, math.huge, -math.huge

	for _, p in snapshot.points do
		low, high = math.min(low, p.value - p.envelope), math.max(high, p.value + p.envelope)
		centerLow, centerHigh = math.min(centerLow, p.value), math.max(centerHigh, p.value)
	end

	return { bottom = low, top = high, centerMin = centerLow, centerMax = centerHigh, limited = false }
end

function Native.build(
	snapshot: Types.NativeSnapshot,
	domain: Types.Domain,
	bounds: Viewport.Bounds,
	size: Vector2
): Geometry.Result
	local result: Geometry.Result = { runs = {}, holds = {}, holdCapacity = 32, points = 0, limited = false }
	local native = snapshot.points
	if snapshot.backend ~= "NativeNumberSequence" or #native < 2 or size.X <= 0 or size.Y <= 0 then
		return result
	end

	local function run(points: { Types.NativePoint }, outside: boolean)
		for _, kind in { "center", "upper", "lower" } do
			local line: Geometry.Run = { points = {}, left = {}, right = {}, kind = kind, outside = outside }

			for _, p in points do
				local value = p.value
					+ (if kind == "upper" then p.envelope else if kind == "lower" then -p.envelope else 0)
				table.insert(line.points, Viewport.project(bounds, size, p.t, value))
				table.insert(line.left, Vector2.zero)
				table.insert(line.right, Vector2.zero)
				result.points += 1
			end

			for i = 1, #line.points - 1 do
				local a, b = line.points[i], line.points[i + 1]
				if math.abs(a.X - b.X) < 1e-5 or math.abs(a.Y - b.Y) < 1e-5 then
					local hold: Geometry.Hold = { a = a, b = b, outside = outside, kind = kind }
					table.insert(result.holds :: { Geometry.Hold }, hold)
				end
			end

			table.insert(result.runs, line)
		end
	end

	local first, last = native[1], native[#native]

	if bounds.left < domain.min then
		run({ { t = bounds.left, value = first.value, envelope = first.envelope }, first }, true)
	end

	run(native, false)

	if bounds.right > domain.max then
		run({ last, { t = bounds.right, value = last.value, envelope = last.envelope } }, true)
	end

	return result
end

return Native
