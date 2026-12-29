--!strict
-- Small functions that several of these parts use.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Identity = require(script.Parent.Parent.Parent.Shared.ProductIdentity)
local Definitions = require(script.Parent.Parent.Parent.Shared.PropertyDefinitions)
local Metadata = require(script.Parent.Parent.AuthoringMetadata)
local Store = require(script.Parent.Parent.DocumentStore)
local Storage = require(script.Parent.Parent.BrightnessStorage)
local Context = require(script.Parent.Context)

local Helpers = {}

Helpers.adoptionPrefix = "PrometheusFX.NativeBrightness."

Helpers.modeAttribute, Helpers.curveAttribute, Helpers.projectionAttribute =
	"PFXColorMode", "PFXBrightnessCurve", "PFXBrightnessState"

Helpers.modes = setmetatable({} :: { [Instance]: string }, { __mode = "k" })

Helpers.points, Helpers.sequence = Storage.points, Storage.sequence

Helpers.payloadDefinition = table.clone(Definitions.Brightness)
Helpers.payloadDefinition.attribute = Identity.authoring.brightnessPayload

function Helpers.readMode(emitter: Instance?): string
	if not emitter then
		return "Gradient"
	end

	local preference = Helpers.modes[emitter]
	if preference then
		return preference
	end

	local raw = emitter:GetAttribute(Helpers.curveAttribute)
	if type(raw) == "string" and Storage.isPacked(raw) then
		local payload, invalid = Metadata.read(emitter, Helpers.payloadDefinition)
		local record = if invalid then nil else Storage.unpack(payload or raw)
		if record and (not payload or raw == Storage.summary(record)) then
			return record.mode
		end
	end

	return if emitter:GetAttribute(Helpers.modeAttribute) == "Brightness" then "Brightness" else "Gradient"
end

function Helpers.projection(
	exposure: Context.Exposure,
	baseBrightness: number,
	suspended: Context.Exposure?,
	encodedGain: boolean?
): Storage.Projection
	return {
		active = suspended == nil,
		encodedGain = encodedGain,
		baseBrightness = baseBrightness,
		brightness = exposure.brightness,
		color = exposure.color,
		bakedBrightness = if suspended then suspended.brightness else nil,
		bakedColor = if suspended then suspended.color else nil,
	}
end

function Helpers.decode(exposure: Context.Exposure): Context.Decoded?
	local curveWire, gradientWire = exposure.curve, exposure.gradient
	local payload = exposure.brightnessPayload
	local packed = payload ~= nil or (curveWire ~= nil and Storage.isPacked(curveWire))
	local state: Storage.Projection?

	if packed then
		local encoded = payload or curveWire
		local data = if encoded then Storage.unpack(encoded) else nil
		if
			not data
			or (payload and curveWire ~= Storage.summary(data))
			or exposure.projection
			or exposure.colorMode
			or gradientWire
		then
			return nil
		end

		curveWire, gradientWire, state = data.curve, data.gradient, data.state
	else
		state = Storage.legacyState(exposure.projection)
		if exposure.projection and not state then
			return nil
		end
	end

	local curve, gradient, original

	if curveWire then
		curve = Store.decode(curveWire, Definitions.Brightness)
		if not curve then
			return nil
		end
	end

	if gradientWire then
		gradient, original = Store.decode(gradientWire, Definitions.Color)
		if not gradient then
			return nil
		end
	end

	return {
		packed = packed,
		curveWire = curveWire,
		gradientWire = gradientWire,
		curve = curve,
		gradient = gradient,
		original = original,
		state = state,
	}
end

function Helpers.captureExposure(emitter: ParticleEmitter): (Context.Exposure, boolean)
	local stored, invalid = Metadata.read(emitter, Definitions.Color)
	local payload, invalidPayload = Metadata.read(emitter, Helpers.payloadDefinition)
	local curve, state =
		emitter:GetAttribute(Helpers.curveAttribute), emitter:GetAttribute(Helpers.projectionAttribute)
	local mode = emitter:GetAttribute(Helpers.modeAttribute)
	local bad = invalid
		or invalidPayload
		or emitter:GetAttribute(Helpers.payloadDefinition.attribute) ~= nil
		or (mode ~= nil and mode ~= "Gradient" and mode ~= "Brightness")
		or (curve ~= nil and type(curve) ~= "string")
		or (state ~= nil and type(state) ~= "string")

	return {
		color = emitter.Color,
		brightness = emitter.Brightness,
		influence = emitter.LightInfluence,
		emission = emitter.LightEmission,
		gradient = stored,
		curve = if type(curve) == "string" then curve else nil,
		brightnessPayload = payload,
		projection = if type(state) == "string" then state else nil,
		colorMode = if type(mode) == "string" then mode else nil,
	},
		bad
end

function Helpers.flatCurve(
	definition: Types.PropertyDefinition,
	snapshot: Types.NativeSnapshot
): Types.Document
	local doc = Store.import(snapshot.points, definition)
	doc.source.kind = "Curve"
	doc.source.channels = { value = doc.source.channels.value }

	return doc
end

return Helpers
