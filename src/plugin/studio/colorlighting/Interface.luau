--!strict
-- What Lighting.new returns.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Compiler = require(script.Parent.Parent.Parent.Shared.compile.ColorBrightness)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(light: Context.Context)
	local emitter = light.emitter
	local dataOf = light.dataOf
	local capture = light.capture

	return {
		bind = light.bind,
		groupDocument = light.groupDocument,
		groupArtifact = light.groupArtifact,
		groupPlan = light.groupPlan,
		groupLighting = light.groupLighting,
		nativeBrightnessChanged = light.nativeBrightnessChanged,
		needsBrightnessReconciliation = light.needsBrightnessReconciliation,
		adoptNativeBrightness = light.adoptNativeBrightness,
		lighting = light.lighting,
		beginEmission = light.beginEmission,

		original = function(baseline: Context.Exposure?): Types.Document
			return light.gradient(baseline or (capture()))
		end,

		readLighting = function()
			return {
				influence = emitter.LightInfluence,
				emission = emitter.LightEmission,
				brightness = emitter.Brightness,
				color = emitter.Color,
			}
		end,

		baked = function(): boolean
			local actual = capture()
			local data = dataOf(actual)
			local state = data and data.state

			return state ~= nil
				and state.active
				and actual.influence == 0
				and actual.brightness == state.brightness
				and actual.color == state.color
		end,

		appliedDisplay = function(colors: { Context.ColorPoint }): { Context.ColorPoint }
			local actual = capture()
			local data = dataOf(actual)
			local authored = data and data.curve
			local state = data and data.state
			local ownsColor = state ~= nil and state.color == actual.color
			if
				authored
				and state
				and ownsColor
				and state.brightness == actual.brightness
				and not authored.pendingNative
			then
				return Compiler.display(colors, authored.source.channels.value)
			end

			return Compiler.nativeDisplay(
				colors,
				Helpers.points(actual.color),
				actual.brightness,
				if state and state.active and ownsColor then state.encodedGain else nil
			)
		end,
	}
end

return Interface
