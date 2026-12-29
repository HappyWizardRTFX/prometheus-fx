--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Weights = require(script.Parent.Parent.Shared.curves.TangentWeights)
local Range = require(script.Parent.Parent.Shared.ValueRange)
local Constraint = require(script.Parent.EnvelopeConstraint)

local Insert = {}

local function setWeight(key: Types.Key, outgoing: boolean, weight: number)
	if not key.weighted then
		if math.abs(weight - 1 / 3) < 1e-13 then
			return
		end

		-- Enabling weights must keep the other segment's effective handle.
		key.inWeight, key.outWeight = nil, nil
		key.weighted = true
	end

	if outgoing then
		key.outWeight = weight
	else
		key.inWeight = weight
	end
end

local function setPair(left: Types.Key, right: Types.Key, outWeight: number, inWeight: number)
	outWeight = math.clamp(outWeight, 0, Weights.maximum)
	inWeight = Weights.limit(inWeight, outWeight) or 1 / 3
	setWeight(left, true, outWeight)
	setWeight(right, false, inWeight)
end

local function derivative(p: { number }, u: number): number
	return (3 * p[4] * u + 2 * p[3]) * u + p[2]
end

local function insertChannel(c: Types.ScalarCurve, t: number, value: number, id: string): Types.Key
	local keys = c.keys
	local seg = Curve.segment(c, t)
	local index = if t < keys[1].t then 1 elseif t > keys[#keys].t then #keys + 1 else seg + 1
	local a, b = keys[index - 1], keys[index]
	local k: Types.Key = {
		id = id,
		t = t,
		value = value,
		interpolation = if a and b then a.interpolation else "Linear",
		tangent = "Auto",
		inSlope = 0,
		outSlope = 0,
	}

	-- An insertion can also change the three-point Auto slope at a nearby endpoint.
	local auto: { [number]: number } = {}

	for i = math.max(1, index - 2), math.min(#keys, index + 1) do
		local old = keys[i]
		if
			old.tangent == "Auto"
			and (
				(keys[i + 1] and old.interpolation == "Cubic")
				or (i > 1 and keys[i - 1].interpolation == "Cubic")
			)
		then
			auto[i] = Curve.autoSlope(c, i)
		end
	end

	if a and b then
		local h = b.t - a.t
		local f, g = (t - a.t) / h, (b.t - t) / h
		local slope = 0

		if k.interpolation == "Cubic" then
			k.tangent = "User"

			if Curve.weighted(c, seg) then
				local x, y = Curve.parametric(c, seg)
				local u = Curve.parameter(c, seg, t, x)

				-- A stationary Bezier time can have a vertical tangent. Give that
				-- control a tiny horizontal span while retaining its vertical span.
				local dx = math.max(derivative(x, u), 1e-10)
				slope = derivative(y, u) / (h * dx)
				local left = if a.weighted then a.outWeight or 1 / 3 else 1 / 3
				local right = if b.weighted then b.inWeight or 1 / 3 else 1 / 3

				setPair(a, k, left * u / f, dx * u / (3 * f))
				setPair(k, b, dx * (1 - u) / (3 * g), right * (1 - u) / g)
			else
				slope = derivative(Curve.coefficients(c, seg), f) / h
			end
		elseif k.interpolation == "Linear" then
			slope = (b.value - a.value) / h
		end

		k.inSlope, k.outSlope = slope, slope
	elseif a then
		-- The old tail held its last value, whatever its unused outgoing mode.
		k.interpolation, a.interpolation = a.interpolation, "Linear"
	end

	table.insert(keys, index, k)

	for oldIndex, slope in auto do
		local i = if oldIndex < index then oldIndex else oldIndex + 1
		if math.abs(Curve.autoSlope(c, i) - slope) > 1e-12 * math.max(1, math.abs(slope)) then
			local old = keys[i]
			old.tangent, old.inSlope, old.outSlope = "User", slope, slope
		end
	end

	return k
end

-- Directional derivatives of Range.clamp. At an exact contact only the side
-- entering the plateau goes flat. A spread limited by the center follows it.
local function projectedSlope(
	v: number,
	e: number,
	dv: number,
	de: number,
	low: number?,
	high: number?
): (number, number)
	if (low and (v < low or (v == low and dv < 0))) or (high and (v > high or (v == high and dv > 0))) then
		return 0, 0
	end

	if low and (e > v - low or (e == v - low and de > dv)) then
		e, de = v - low, dv
	end

	if high and (e > high - v or (e == high - v and de > -dv)) then
		e, de = high - v, -dv
	end

	return dv, if e < 0 or (e == 0 and de < 0) then 0 else de
end

local function applyShape(key: Types.Key, shape: Types.NewKeyShape?, tangents: boolean?)
	if key.interpolation ~= "Cubic" then
		return
	end

	if shape == "Broken" then
		key.tangent = "Broken"
	end

	if tangents then
		key.weighted = true
		key.inWeight = key.inWeight or 1 / 3
		key.outWeight = key.outWeight or 1 / 3
	end
end

function Insert.onCurve(
	source: Types.ValueSource,
	t: number,
	id: string,
	definition: Types.PropertyDefinition,
	keyShape: Types.NewKeyShape?,
	keyTangents: boolean?
)
	local v, e = Range.raw(source, t)
	local low, high = Range.limits(definition)
	local center, radius = Range.clamp(v, e, low, high)
	local key = insertChannel(source.channels.value, t, center, id)

	local env = if source.kind == "NativeEnvelope"
		then insertChannel(source.channels.envelope, t, radius, id)
		else nil
	local left, spreadLeft = projectedSlope(v, e, -key.inSlope, if env then -env.inSlope else 0, low, high)
	local right, spreadRight = projectedSlope(v, e, key.outSlope, if env then env.outSlope else 0, low, high)
	key.inSlope, key.outSlope = -left, right
	if key.interpolation == "Cubic" and key.inSlope ~= key.outSlope then
		key.tangent = "Broken"
	end

	applyShape(key, keyShape, keyTangents)

	if env then
		env.inSlope, env.outSlope = -spreadLeft, spreadRight
		if env.interpolation == "Cubic" and env.inSlope ~= env.outSlope then
			env.tangent = "Broken"
		end

		applyShape(env, keyShape, keyTangents)
		local envelope = source.channels.envelope
		if envelope then
			local index = table.find(envelope.keys, env)
			if index then
				Constraint.repairEnvelope(
					envelope,
					math.max(1, index - 1),
					math.min(#envelope.keys - 1, index)
				)
			end
		end
	end
end

return Insert
