--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Stats = require(script.Parent.Parent.Shared.curves.CurveStats)

local Policy = {}

export type State = { enabled: boolean, reason: string, factor: number?, offset: number? }

function Policy.read(source: Types.ValueSource, definition: Types.PropertyDefinition): State
	local view = definition.view
	if not view or not view.normalize then
		return { enabled = false, reason = "Normalize is not available for this curve." }
	end

	if view.normalizeUnboundedOutside and definition.keepInRange ~= false then
		return {
			enabled = false,
			reason = "Turn off Keep in range before normalizing " .. definition.property .. ".",
		}
	end

	local extent = Stats.bounds(source, definition.domain.min, definition.domain.max)
	local low, high = extent.bottom, extent.top
	if
		extent.limited
		or low ~= low
		or high ~= high
		or math.abs(low) == math.huge
		or math.abs(high) == math.huge
	then
		return { enabled = false, reason = "Cannot determine finite, verified curve bounds." }
	end

	if view.normalizeUnboundedOutside and low >= 0 and high <= 1 then
		return { enabled = false, reason = definition.property .. " already fits between 0 and 1." }
	end

	if high == low then
		-- Zero span cannot map to two distinct endpoints. Preserve the existing
		-- positive flat normal form (one), with zero remaining zero.
		local target = if low == 0 then 0 else 1

		return {
			enabled = low ~= target,
			reason = if low ~= target then "" else definition.property .. " is already normalized.",
			factor = 1,
			offset = low - target,
		}
	end

	local factor = 1 / (high - low)
	if factor <= 0 or factor ~= factor or math.abs(factor) == math.huge then
		return { enabled = false, reason = "Curve maximum is too small to normalize safely." }
	end

	local enabled = math.abs(low) > 1e-7 or math.abs(high - 1) > 1e-7

	return {
		enabled = enabled,
		reason = if enabled then "" else definition.property .. " is already normalized.",
		factor = factor,
		offset = low,
	}
end

return Policy
