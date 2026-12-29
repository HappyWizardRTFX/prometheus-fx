--!strict
local Types = require(script.Parent.Types)

local Definitions = {}

local function scalar(id: string, property: string, unit: string, maximum: number?): Types.PropertyDefinition
	return {
		id = id,
		className = "ParticleEmitter",
		property = property,
		attribute = "PFX_" .. property .. "_v1",
		valueType = "Scalar",
		valueEditor = "ScalarEnvelope",
		unit = unit,
		domain = { kind = "ParticleAge01", min = 0, max = 1, unit = "normalized particle age" },
		minimum = 0,
		valueStep = if maximum then 0.01 else 0.25,
		wheelStep = if maximum then 0.01 else 0.1,
		maximum = maximum,
		interpolations = { "Linear", "Cubic", "Constant" },
		backends = { "NativeNumberSequence" },
		errorMetric = "MaxCenterAndEnvelopeBounds",
		absoluteTolerance = if maximum then 0.001 else 0.01,
		relativeTolerance = 0.005,
		maxAuthorKeys = 256,
		maxDocumentBytes = 65536,
		view = { fixedTime = true, margin = 0.05, normalize = property == "Size" },
	}
end

Definitions.Size = scalar("ParticleEmitter.Size", "Size", "stud", nil)
Definitions.Transparency = scalar("ParticleEmitter.Transparency", "Transparency", "transparency fraction", 1)
Definitions.TestTransparency = Definitions.Transparency
local transparencyView = assert(Definitions.Transparency.view, "Transparency view policy is required")
transparencyView.initialValueRange = { minimum = 0, maximum = 1 }
transparencyView.boundedFit = true
transparencyView.normalize = true
transparencyView.normalizeUnboundedOutside = true

Definitions.Squash = scalar("ParticleEmitter.Squash", "Squash", "squash ratio", nil)
Definitions.Squash.minimum = nil
local squashView = assert(Definitions.Squash.view, "Squash view policy is required")
squashView.normalize = true
squashView.initialValueRange = { minimum = 0, maximum = 1 }
Definitions.Color = scalar("ParticleEmitter.Color", "Color", "RGB", 1)
Definitions.Color.valueType = "Color"
Definitions.Color.valueEditor = "ColorGradient"
Definitions.Color.backends = { "NativeColorSequence" }
Definitions.Color.errorMetric = "MaxRGBComponent"

-- RGB is already bounded to 0..1. Use one visible absolute default rather
-- than inheriting an invisible relative floor from numeric properties.
Definitions.Color.absoluteTolerance = 0.005
Definitions.Color.relativeTolerance = 0
Definitions.Color.view = { fixedTime = true, margin = 0.05, normalize = false }
Definitions.Brightness = scalar("ParticleEmitter.Brightness", "Brightness", "brightness", nil)
Definitions.Brightness.attribute = "PFXBrightnessCurve"
Definitions.Brightness.envelopeHint = "Color has no per-particle spread in Roblox."
Definitions.Brightness.absoluteTolerance = Definitions.Color.absoluteTolerance
Definitions.Brightness.relativeTolerance = 0
Definitions.Brightness.backends = { "NativeColorSequence" }
Definitions.Brightness.errorMetric = Definitions.Color.errorMetric
Definitions.Brightness.view =
	{ fixedTime = true, margin = 0.05, initialValueRange = { minimum = 0, maximum = 1 }, normalize = true }
Definitions.product = { Definitions.Size, Definitions.Transparency, Definitions.Squash, Definitions.Color }

return Definitions
