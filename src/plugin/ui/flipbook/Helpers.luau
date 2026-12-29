--!strict
-- Small functions that several of these parts use.
local Properties = require(script.Parent.Parent.Parent.studio.FlipbookProperties)

local Helpers = {}

Helpers.layouts, Helpers.modes = Enum.ParticleFlipbookLayout, Enum.ParticleFlipbookMode

function Helpers.axisValue(value: number): number
	return math.clamp(math.round(value), 1, Properties.maximumAxis)
end

return Helpers
