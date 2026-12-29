--!strict
local Sizes = {}
Sizes.settingsDefault = 155
local steps = {}

for percent = 100, 200, 5 do
	table.insert(steps, percent)
end

Sizes.steps = table.freeze(steps)

function Sizes.normalize(raw: any): number
	return if type(raw) == "number" and math.abs(raw) < math.huge
		then math.clamp(math.round(raw / 5) * 5, 100, 200)
		else 100
end

function Sizes.step(current: number, direction: number): number
	local index = table.find(Sizes.steps, Sizes.normalize(current)) or 2
	return Sizes.steps[math.clamp(index + math.sign(direction), 1, #Sizes.steps)]
end

return Sizes
