--!strict
local Types = require(script.Parent.Parent.Types)
local Curve = require(script.Parent.ScalarCurve)

local Gradient = {}
function Gradient.document(
	points: { Types.ColorPoint },
	definition: Types.PropertyDefinition,
	id: () -> string
): Types.Document
	local channels: { [string]: Types.ScalarCurve } = {}

	for _, name in { "r", "g", "b" } do
		channels[name] = { id = id(), domain = table.clone(definition.domain), keys = {} }
	end

	for _, p in points do
		local keyId = id()

		for name, c in channels do
			table.insert(c.keys, {
				id = keyId,
				t = p.t,
				value = (p :: any)[name],
				interpolation = "Linear",
				tangent = "Auto",
				inSlope = 0,
				outSlope = 0,
			})
		end
	end

	return {
		schema = 2,
		id = id(),
		property = definition.id,
		source = {
			kind = "ColorGradient",
			channels = channels,
		},
	}
end

function Gradient.validate(source: Types.ValueSource, limit: number?): string?
	for name in source.channels do
		if name ~= "r" and name ~= "g" and name ~= "b" then
			return "Unexpected color channel"
		end
	end

	local red = source.channels.r
	if not red or not source.channels.g or not source.channels.b then
		return "Missing RGB channels"
	end

	for _, name in { "r", "g", "b" } do
		local channel = source.channels[name]
		if #channel.keys < 1 or #channel.keys > (limit or 256) then
			return "Color stop count exceeds its author limit"
		end

		local ids: { [string]: boolean } = {}
		local previous = -math.huge

		if
			not Curve.finite(channel.domain.min)
			or not Curve.finite(channel.domain.max)
			or channel.domain.min >= channel.domain.max
		then
			return "Invalid color domain"
		end

		if #channel.keys ~= #red.keys then
			return "Mismatched color stop grid"
		end

		for i, key in channel.keys do
			if key.id == "" or ids[key.id] then
				return "Duplicate or empty color stop ID"
			end

			ids[key.id] = true

			if
				not Curve.finite(key.t)
				or key.t < previous
				or key.t < channel.domain.min
				or key.t > channel.domain.max
			then
				return "Color stops must be ordered within their domain"
			end

			previous = key.t

			if
				key.id ~= red.keys[i].id
				or key.t ~= red.keys[i].t
				or key.value < 0
				or key.value > 1
				or not Curve.finite(key.value)
				or not Curve.finite(key.inSlope)
				or not Curve.finite(key.outSlope)
				or key.interpolation ~= "Linear"
			then
				return "Invalid RGB gradient stop"
			end
		end
	end

	return nil
end

function Gradient.at(source: Types.ValueSource, i: number): Types.ColorPoint
	return {
		t = source.channels.r.keys[i].t,
		r = source.channels.r.keys[i].value,
		g = source.channels.g.keys[i].value,
		b = source.channels.b.keys[i].value,
	}
end

local function mix(a: Types.ColorPoint, b: Types.ColorPoint, t: number): Types.ColorPoint
	local u = if b.t > a.t then math.clamp((t - a.t) / (b.t - a.t), 0, 1) else 0
	return { t = t, r = a.r + (b.r - a.r) * u, g = a.g + (b.g - a.g) * u, b = a.b + (b.b - a.b) * u }
end

function Gradient.points(source: Types.ValueSource): { Types.ColorPoint }
	local points = {}

	for i = 1, #source.channels.r.keys do
		table.insert(points, Gradient.at(source, i))
	end

	return points
end

function Gradient.sample(points: { Types.ColorPoint }, t: number, side: string?): Types.ColorPoint
	local lo, hi = 0, #points
	while lo < hi do
		local mid = math.floor((lo + hi + 1) / 2)
		if points[mid].t < t or (side ~= "left" and points[mid].t == t) then
			lo = mid
		else
			hi = mid - 1
		end
	end

	if lo == 0 then
		return mix(points[1], points[1], t)
	end

	if lo == #points then
		return mix(points[lo], points[lo], t)
	end

	return mix(points[lo], points[lo + 1], t)
end

function Gradient.rgb(point: Types.ColorPoint): Color3
	return Color3.new(point.r, point.g, point.b)
end

function Gradient.evaluate(source: Types.ValueSource, t: number, side: string?): Types.ColorPoint
	local keys = source.channels.r.keys
	local lo, hi = 0, #keys
	while lo < hi do
		local mid = math.floor((lo + hi + 1) / 2)
		if keys[mid].t < t or (side ~= "left" and keys[mid].t == t) then
			lo = mid
		else
			hi = mid - 1
		end
	end

	if lo == 0 then
		local a = Gradient.at(source, 1)
		a.t = t
		return a
	end

	if lo == #keys then
		local a = Gradient.at(source, lo)
		a.t = t
		return a
	end

	return mix(Gradient.at(source, lo), Gradient.at(source, lo + 1), t)
end

return Gradient
