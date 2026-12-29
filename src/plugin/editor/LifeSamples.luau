--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)

local Samples = {}

export type Bounds = { value: (Types.ScalarCurve) -> number, envelope: (Types.ScalarCurve) -> number }

local function upper(curve: Types.ScalarCurve, cached: ((Types.ScalarCurve) -> number)?): number
	if cached then
		return cached(curve)
	end

	local _, high = Curve.range(curve, 0, 1)
	return high
end

export type Sample = {
	t: number,
	value: number,
	envelope: number,
	color: Color3,
	width: number,
	height: number,
	lowerWidth: number,
	lowerHeight: number,
	upperWidth: number,
	upperHeight: number,
	alpha: number,
	lowerAlpha: number,
	upperAlpha: number,
	limited: boolean,
	hasEnvelope: boolean?,
	particleSize: number?,
	transparency: number?,
	particleSquash: number?,
}

export type Model = {
	samples: { Sample },
	zero: boolean,
	error: string?,
	property: string,
	combined: boolean?,
	maximum: number?,
}

export type Inputs = { [string]: Types.NativeSnapshot }

local function squash(value: number): (number, number, boolean)
	local ratio = math.min(6, 1 + math.abs(value))
	return if value >= 0 then 22 / ratio else 22, if value >= 0 then 22 else 22 / ratio, math.abs(value) > 5
end

local function nativeAt(snapshot: Types.NativeSnapshot, t: number): (number, number, Color3)
	if snapshot.backend == "NativeColorSequence" then
		local points: { Types.ColorPoint } = snapshot.colorPoints or {}
		for i, b in points do
			if b.t > t or i == #points then
				local a = points[math.max(1, i - 1)]
				local u = if b.t == a.t then 1 else math.clamp((t - a.t) / (b.t - a.t), 0, 1)
				return 0, 0, Color3.new(a.r, a.g, a.b):Lerp(Color3.new(b.r, b.g, b.b), u)
			end
		end
	else
		for i, b in snapshot.points do
			if b.t > t or i == #snapshot.points then
				local a = snapshot.points[math.max(1, i - 1)]
				local u = if b.t == a.t then 1 else math.clamp((t - a.t) / (b.t - a.t), 0, 1)
				return a.value + (b.value - a.value) * u,
					a.envelope + (b.envelope - a.envelope) * u,
					Color3.new(1, 1, 1)
			end
		end
	end

	return 0, 0, Color3.new(1, 1, 1)
end

function Samples.build(
	source: Types.ValueSource,
	property: string,
	width: number,
	native: Types.NativeSnapshot?,
	bounds: Bounds?
): Model
	local model: Model = { samples = {}, zero = false, property = property }
	local count = math.clamp(math.floor((width - 64) / 28), 7, 13)
	local maximum = 0

	for i = 1, count do
		local t = (i - 1) / (count - 1)
		local value, envelope, color = 0, 0, Color3.new(1, 1, 1)

		if native then
			value, envelope, color = nativeAt(native, t)
		elseif property == "Color" and source.channels.r then
			local point = Gradient.evaluate(source, t, "right")
			color = Color3.new(point.r, point.g, point.b)
		elseif property ~= "Color" then
			local center, band = source.channels.value, source.channels.envelope
			value = if center then Curve.evaluate(center, t) else source.constant or 0
			envelope = if band then Curve.evaluate(band, t) else 0
		else
			model.error = "No particle curve to sample."
			return model
		end

		if
			value ~= value
			or envelope ~= envelope
			or math.abs(value) == math.huge
			or math.abs(envelope) == math.huge
		then
			model.error = "Cannot sample a non-finite curve."
			return model
		end

		envelope = math.max(0, envelope)
		maximum = math.max(maximum, math.max(0, value + envelope))

		local sample: Sample = {
			t = t,
			value = value,
			envelope = envelope,
			color = color,
			width = 16,
			height = 16,
			lowerWidth = 0,
			lowerHeight = 0,
			upperWidth = 0,
			upperHeight = 0,
			alpha = 0,
			lowerAlpha = 0,
			upperAlpha = 0,
			limited = false,
		}

		if property == "Transparency" then
			sample.alpha = math.clamp(value, 0, 1)
			sample.lowerAlpha, sample.upperAlpha =
				math.clamp(value - envelope, 0, 1), math.clamp(value + envelope, 0, 1)
			sample.lowerWidth, sample.lowerHeight, sample.upperWidth, sample.upperHeight = 12, 12, 12, 12
		elseif property == "Squash" then
			local lowLimited, highLimited
			sample.width, sample.height, sample.limited = squash(value)
			sample.lowerWidth, sample.lowerHeight, lowLimited = squash(value - envelope)
			sample.upperWidth, sample.upperHeight, highLimited = squash(value + envelope)
			sample.limited = sample.limited or lowLimited or highLimited
		end

		table.insert(model.samples, sample)
	end

	if property == "Size" then
		-- The display scale includes extrema between cells. Independent channel
		-- bounds give a conservative scale without an adaptive band proof per paint.
		if native then
			for _, key in native.points do
				maximum = math.max(maximum, key.value + key.envelope)
			end
		else
			local value, band = source.channels.value, source.channels.envelope
			local valueMax = source.constant or 0

			if value then
				valueMax = upper(value, if bounds then bounds.value else nil)
			end

			local bandMax = 0

			if band then
				bandMax = upper(band, if bounds then bounds.envelope else nil)
			end

			maximum = math.max(maximum, valueMax + math.max(0, bandMax))
		end

		model.maximum = maximum
		model.zero = maximum == 0
		for _, sample in model.samples do
			local scale = if maximum > 0 then 22 / maximum else 0
			sample.width = math.clamp(math.max(0, sample.value) * scale, 0, 22)
			sample.height = sample.width
			sample.upperWidth = math.clamp(math.max(0, sample.value + sample.envelope) * scale, 0, 22)
			sample.upperHeight = sample.upperWidth
		end
	end

	return model
end

function Samples.combine(
	source: Types.ValueSource,
	property: string,
	width: number,
	inputs: Inputs,
	native: Types.NativeSnapshot?,
	bounds: Bounds?
): Model
	local channels: { [string]: Model } = {}

	for _, name in { "Size", "Transparency", "Squash", "Color" } do
		channels[name] =
			Samples.build(source, name, width, if name == property then native else inputs[name], bounds)

		if channels[name].error then
			return channels[name]
		end
	end

	local size, transparency, shape, color =
		channels.Size, channels.Transparency, channels.Squash, channels.Color
	local model: Model = { samples = {}, zero = size.zero, property = "Effect", combined = true }
	local maximum = size.maximum or 0

	for i, point in size.samples do
		local alpha, aspect = transparency.samples[i], shape.samples[i]
		local sample = table.clone(point)
		sample.particleSize, sample.transparency, sample.particleSquash =
			point.value, alpha.value, aspect.value
		sample.color = color.samples[i].color
		sample.alpha, sample.lowerAlpha, sample.upperAlpha = alpha.alpha, alpha.lowerAlpha, alpha.upperAlpha
		sample.width, sample.height = point.width * aspect.width / 22, point.height * aspect.height / 22

		local lowerSize = if maximum > 0
			then math.clamp(math.max(0, point.value - point.envelope) * 22 / maximum, 0, 22)
			else 0
		sample.lowerWidth = lowerSize * aspect.lowerWidth / 22
		sample.lowerHeight = lowerSize * aspect.lowerHeight / 22
		sample.upperWidth = point.upperWidth * aspect.upperWidth / 22
		sample.upperHeight = point.upperHeight * aspect.upperHeight / 22
		sample.hasEnvelope = point.envelope > 0 or alpha.envelope > 0 or aspect.envelope > 0
		sample.limited = aspect.limited

		table.insert(model.samples, sample)
	end

	return model
end

return Samples
