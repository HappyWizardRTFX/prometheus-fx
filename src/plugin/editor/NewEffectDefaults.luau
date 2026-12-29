--!strict
local Defaults = {}

export type Tint = { preset: string, hue: number, strength: string }

Defaults.options = {
	{ label = "Thin arrow", texture = "rbxassetid://128331822657848" },
	{ label = "Arrow", texture = "rbxassetid://94477521738503" },
	{ label = "Arrow color", texture = "rbxassetid://110186508119043" },
	{ label = "Rainbow", texture = "rbxassetid://116624477423816" },
	{ label = "Roblox sparkles", texture = "rbxasset://textures/particles/sparkles_main.dds" },
}

for _, option in Defaults.options do
	table.freeze(option)
end

table.freeze(Defaults.options)
Defaults.texture = Defaults.options[1].texture

function Defaults.isTexture(value: any): boolean
	for _, option in Defaults.options do
		if option.texture == value then
			return true
		end
	end

	return false
end

function Defaults.normalizeTexture(value: any): string
	return if Defaults.isTexture(value) then value else Defaults.texture
end

local hues: { [string]: number } = { Slate = 0, Midnight = 220, Forest = 150, Plum = 290, Ember = 20 }
function Defaults.tint(raw: any): Tint
	if type(raw) == "table" and raw.preset == "Custom" then
		local hue = if type(raw.hue) == "number"
				and raw.hue == raw.hue
				and math.abs(raw.hue) < math.huge
			then math.clamp(raw.hue, 0, 360)
			else 0

		return {
			preset = "Custom",
			hue = hue,
			strength = if raw.strength == "Medium" then "Medium" else "Soft",
		}
	end

	local preset = if type(raw) == "table"
			and type(raw.preset) == "string"
			and hues[raw.preset] ~= nil
		then raw.preset
		else "Slate"

	return { preset = preset, hue = hues[preset], strength = "Soft" }
end

return Defaults
