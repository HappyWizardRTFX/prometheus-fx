--!strict
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Shared.Types)

local Framing = {}

type Extent = { bottom: number, top: number, centerMin: number, centerMax: number }

-- These are initial/template frames, never data clamps or a manual zoom policy.
function Framing.range(definition: Types.PropertyDefinition, extent: Extent): (number?, number?)
	local low, high = ValueRange.minimum(definition), ValueRange.maximum(definition)
	if
		definition.view
		and definition.view.boundedFit
		and low ~= nil
		and high ~= nil
		and extent.bottom >= low
		and extent.top <= high
	then
		return low, high
	end

	if extent.bottom == 0 and extent.top == 0 then
		return 0, 1
	end

	if extent.centerMin == 1 and extent.centerMax == 1 and extent.bottom >= 0 and extent.top <= 2 then
		return 0, 2
	end

	return nil, nil
end

return Framing
