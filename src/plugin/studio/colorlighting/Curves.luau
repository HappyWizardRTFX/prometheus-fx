--!strict
-- Turns saved values into curves.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Curves = {}

-- Creates the functions that make curves.
function Curves.create(light: Context.Context)
	light.rejectedPreview = nil
	local function scalarReplaced(exposure: Context.Exposure, data: Context.Decoded?): boolean
		local state = data and data.state
		local rejected = light.rejectedPreview

		return state ~= nil
			and state.brightness ~= exposure.brightness
			and not (
				rejected
				and rejected.brightness == exposure.brightness
				and rejected.color == exposure.color
				and rejected.curve == exposure.curve
				and rejected.brightnessPayload == exposure.brightnessPayload
			)
	end
	light.scalarReplaced = scalarReplaced

	local function authorCurve(
		definition: Types.PropertyDefinition,
		exposure: Context.Exposure
	): Types.Document
		local data = light.dataOf(exposure)
		if data and data.curve and not scalarReplaced(exposure, data) then
			return data.curve
		end

		return Helpers.flatCurve(definition, light.nativeBrightness(exposure.brightness))
	end
	light.authorCurve = authorCurve

	local function capture(): (Context.Exposure, boolean)
		return Helpers.captureExposure(light.emitter)
	end
	light.capture = capture
end

return Curves
