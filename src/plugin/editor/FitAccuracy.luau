--!strict
local Types = require(script.Parent.Parent.Shared.Types)

local Accuracy = {}
function Accuracy.range(base: number): (number, number)
	return base / 10, base * 10
end

function Accuracy.clamp(value: number, base: number): (number, boolean)
	local low, high = Accuracy.range(base)
	local result = math.clamp(value, low, high)

	-- Feedback describes a real clamp, not floating-point noise at a boundary.
	-- The returned value remains strictly clamped in both cases.
	return result, math.abs(result - value) > math.max(1e-15, math.abs(base) * 1e-10)
end

function Accuracy.resolve(
	definition: Types.PropertyDefinition,
	mode: string,
	custom: number?
): (number?, number?)
	if mode == "Custom" then
		return Accuracy.clamp(custom or definition.absoluteTolerance, definition.absoluteTolerance), 0
	end

	-- Wide steps so the three presets produce visibly different point counts.
	local factor = if mode == "Normal"
		then 1
		else if mode == "Loose" then 5 else if mode == "Precise" then 0.2 else nil
	if not factor then
		return nil, nil
	end

	return definition.absoluteTolerance * factor, definition.relativeTolerance * factor
end

return Accuracy
