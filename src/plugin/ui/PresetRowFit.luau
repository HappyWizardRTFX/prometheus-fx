--!strict
local Fit = { pitch = 26, inset = 10 }

export type Row = {
	wrapped: boolean,
	visible: number,
	hidden: number,
	width: number,
	count: number,
	inset: number?,
}

local buffer = 4

function Fit.calculate(
	width: number,
	count: number,
	toolsWidth: number,
	previous: Row?,
	leading: number?
): Row
	local whole = math.max(0, width - 2 * Fit.inset)
	local before = leading or 0
	local beside = math.max(0, width - Fit.inset - 8 - toolsWidth - 8 - before)
	local required = math.min(2, count) * Fit.pitch
	local wrapped = count > 0
		and (beside < required or (previous ~= nil and previous.wrapped and beside < required + buffer))
	local available = if wrapped then whole else beside
	local slots = math.floor(available / Fit.pitch)

	if previous and previous.wrapped == wrapped and previous.count == count then
		local occupied = previous.visible + (if previous.hidden > 0 then 1 else 0)
		if slots > occupied and available < slots * Fit.pitch + buffer then
			slots = math.max(math.min(2, count), slots - 1)
		end
	end

	local visible = if slots >= count then count else math.clamp(slots - 1, 0, count)

	return {
		wrapped = wrapped,
		visible = visible,
		hidden = count - visible,
		width = available,
		count = count,
		inset = if wrapped then Fit.inset else Fit.inset + before,
	}
end

return Fit
