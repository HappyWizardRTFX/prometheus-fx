--!strict
local Types = require(script.Parent.WheelTypes)

local Steps = {}
local values: { [string]: { number } } = {
	Snap = { 0.01, 0.1, 0.001 },
	Time = { 0.01, 0.1, 0.001 },
	Transparency = { 0.01, 0.1, 0.001 },
	Value = { 0.1, 1, 0.01 },
	Custom = { 0.001, 0.01, 0.001 },
	Lifetime = { 0.1, 1, 0.01 },
	Rate = { 1, 10, 0.1 },
	Hold = { 0.05, 0.25, 0.01 },
	Integer = { 1, 10, 1 },
	Chance = { 2, 10, 1 },
	Picker = { 1, 10, 0.1 },
	Lightness = { 0.05, 0.10, 0.01 },
}

function Steps.get(kind: string): Types.Steps
	local v = assert(values[kind], "Unknown numeric wheel kind")
	return { base = v[1], shift = v[2], ctrl = v[3] or v[1] }
end

return Steps
