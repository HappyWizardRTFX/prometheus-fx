--!strict
local Light = require(script.Parent.LightPalette)
local Defaults = require(script.Parent.Parent.editor.NewEffectDefaults)

local Palette = {}

export type Id = "Mint" | "Blue" | "Violet" | "Pink" | "Lime" | "Silver" | "Custom" | "Studio"

Palette.ids = table.freeze({ "Mint", "Blue", "Violet", "Pink", "Lime", "Silver" } :: { Id })
Palette.choices = table.freeze({ "Mint", "Blue", "Violet", "Pink", "Lime", "Custom" } :: { Id })
Palette.default = "Mint" :: Id

local family = table.freeze({
	["5cc4af"] = true,
	["007760"] = true,
	["006b59"] = true,
	["00503f"] = true,
	["afc9c1"] = true,
	["cae0da"] = true,
	["e0f1ed"] = true,
	["26414e"] = true,
	["3b7287"] = true,
	["062a22"] = true,
	["234146"] = true,
	["1d3530"] = true,
	["2f9e88"] = true,
})

local hues = table.freeze({ Blue = 262, Violet = 300, Pink = 350, Lime = 130, Silver = 0 })
local cache: { [string]: Color3 } = {}
local count = 0

function Palette.valid(value: any): boolean
	return type(value) == "string"
		and (value == "Custom" or value == "Studio" or table.find(Palette.ids, value) ~= nil)
end

function Palette.normalize(value: any): Id
	return if Palette.valid(value) then value :: Id else "Mint"
end

function Palette.isFamily(color: Color3): boolean
	return (family :: { [string]: boolean })[color:ToHex():lower()] == true
end

function Palette.custom(raw: any): Defaults.Tint
	return Defaults.tint({
		preset = "Custom",
		hue = if type(raw) == "table" then raw.hue else nil,
		strength = if type(raw) == "table" then raw.strength else nil,
	})
end

function Palette.key(id: Id, raw: any?): string
	if id ~= "Custom" then
		return id
	end

	local c = Palette.custom(raw)
	return id .. ":" .. tostring(c.hue) .. ":" .. c.strength
end

function Palette.rehue(color: Color3, id: Id, custom: Defaults.Tint?): Color3
	if id == "Mint" or id == "Studio" then
		return color
	end

	local key = color:ToHex() .. ":" .. Palette.key(id, custom)
	if cache[key] then
		return cache[key]
	end

	local L, C = Light.lch(color)
	local hue = (hues :: { [string]: number })[id] or 0

	if id == "Custom" then
		local setting = Palette.custom(custom)
		local _, _, selectedHue = Light.lch(Color3.fromHSV(setting.hue / 360, 1, 1))
		hue = selectedHue
		C *= if setting.strength == "Medium" then 1 else 0.5
	end

	C *= if id == "Silver" then 0 else 1
	local raw: Color3

	-- R185 delegated resolution: the immutable master uses strict gamut bounds.
	while true do
		raw = Light.oklchRaw(L, C, hue)
		if
			C <= 0
			or (raw.R >= 0 and raw.R <= 1 and raw.G >= 0 and raw.G <= 1 and raw.B >= 0 and raw.B <= 1)
		then
			break
		end

		C = math.max(0, C - 0.002)
	end

	local result = Color3.new(math.clamp(raw.R, 0, 1), math.clamp(raw.G, 0, 1), math.clamp(raw.B, 0, 1))

	if count >= 512 then
		table.clear(cache)
		count = 0
	end

	cache[key], count = result, count + 1
	return result
end

function Palette.dot(id: Id, light: boolean, custom: Defaults.Tint?, step: string?): Color3
	local base = if light then Light.roles(step).accent else Color3.fromHex("5CC4AF")
	return Palette.rehue(base, id, custom)
end

return Palette
