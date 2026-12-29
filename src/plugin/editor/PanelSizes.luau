--!strict
local Sizes = { minimum = 100, maximum = 200, step = 5, default = 110 }
function Sizes.normalize(raw: any): number
	if type(raw) ~= "number" or raw ~= raw or math.abs(raw) == math.huge then
		return Sizes.default
	end

	return math.clamp(math.round(raw), Sizes.minimum, Sizes.maximum)
end

function Sizes.next(value: number, direction: number): number
	return Sizes.normalize(value + math.sign(direction) * Sizes.step)
end

return Sizes
