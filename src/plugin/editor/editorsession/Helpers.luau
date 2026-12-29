--!strict
-- What several modules of this folder use.
local Store = require(script.Parent.Parent.Parent.studio.DocumentStore)
local Contract = require(script.Parent.Contract)

local Helpers = {}

function Helpers.sameExposure(a: Contract.Exposure?, b: Contract.Exposure?): boolean
	if not a or not b then
		return a == b
	end

	return a.color == b.color
		and a.brightness == b.brightness
		and a.influence == b.influence
		and a.emission == b.emission
		and a.gradient == b.gradient
		and a.curve == b.curve
		and a.brightnessPayload == b.brightnessPayload
		and a.projection == b.projection
		and a.colorMode == b.colorMode
end

function Helpers.same(a: Contract.Snapshot, b: Contract.Snapshot): boolean
	return a.metadata == b.metadata
		and a.invalidMetadata == b.invalidMetadata
		and Helpers.sameExposure(a.exposure, b.exposure)
		and Store.sameNative(a.native, b.native)
end

return Helpers
