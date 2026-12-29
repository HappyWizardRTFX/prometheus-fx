--!strict
local Lines = { auto = 50, maximum = 150 }

function Lines.valid(value: any): boolean
	return type(value) == "number" and value >= 0 and value <= Lines.maximum and value % 1 == 0
end

function Lines.fromLegacy(value: any): number?
	if type(value) ~= "number" or value < 0 or value > 600 or value % 25 ~= 0 then
		return nil
	end

	return if value <= 100 then math.round(value / 2) else Lines.auto + (value - 100) / 5
end

function Lines.fromSlider(fraction: number): number
	return math.round(
		if fraction <= 0.5
			then fraction * 2 * Lines.auto
			else Lines.auto + (fraction - 0.5) * 2 * (Lines.maximum - Lines.auto)
	)
end

function Lines.slider(value: number): number
	return if value <= Lines.auto
		then value / (2 * Lines.auto)
		else 0.5 + (value - Lines.auto) / (2 * (Lines.maximum - Lines.auto))
end

return Lines
