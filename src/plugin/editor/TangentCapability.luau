--!strict
local Types = require(script.Parent.Parent.Shared.Types)

local Capability = {}
function Capability.check(curve: Types.ScalarCurve, ids: { [string]: boolean }): (boolean, string?)
	local found = false

	for i, key in curve.keys do
		if ids[key.id] then
			local previous = curve.keys[i - 1]
			if key.interpolation == "Constant" or (previous and previous.interpolation == "Constant") then
				return false, "Step keys do not have tangents. Choose Smooth or Broken first."
			end

			found = found or previous ~= nil or curve.keys[i + 1] ~= nil
		end
	end

	return found, if found then nil else "Select a key with a neighbouring key."
end

return Capability
