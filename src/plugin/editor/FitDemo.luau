--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Compiler = require(script.Parent.Parent.Shared.compile.BackendCompiler)
local Accuracy = require(script.Parent.FitAccuracy)

local Demo = {}
function Demo.document(): Types.Document
	local keys: { Types.Key } = {}

	for i = 0, 63 do
		local t = i / 63
		table.insert(keys, {
			id = "fit-" .. i,
			t = t,
			value = (t * t * (3 - 2 * t) + 0.12 * math.sin(3 * math.pi * t) + 0.12) / 1.24,
			interpolation = "Cubic",
			tangent = "Auto",
			inSlope = 0,
			outSlope = 0,
		})
	end

	return {
		schema = 2,
		id = "FitAccuracyDemo",
		property = Definitions.Transparency.id,
		source = {
			kind = "Curve",
			channels = {
				value = {
					id = "FitAccuracyDemo.Value",
					domain = table.clone(Definitions.Transparency.domain),
					keys = keys,
				},
			},
		},
	}
end

function Demo.compile(
	mode: string,
	custom: number?,
	checkpoint: (() -> ())?,
	policy: Types.PropertyDefinition?
): Types.CompiledArtifact
	local definition = table.clone(Definitions.Transparency)
	local absolute, relative = Accuracy.resolve(policy or definition, mode, custom)
	assert(absolute ~= nil and relative ~= nil, "Unknown fit accuracy mode")
	definition.absoluteTolerance, definition.relativeTolerance = absolute, relative

	return Compiler.compile(Demo.document(), definition, "NativeNumberSequence", 0, checkpoint)
end

return Demo
