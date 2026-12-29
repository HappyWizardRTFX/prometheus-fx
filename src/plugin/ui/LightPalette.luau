--!strict
local Palette = {}

export type Step = "Grey" | "Soft" | "White"

Palette.steps = table.freeze({ "Grey", "Soft", "White" } :: { Step })
Palette.textureExampleArrow = Color3.fromHex("414141")

function Palette.validStep(x: any): boolean
	return x == "Grey" or x == "Soft" or x == "White"
end

function Palette.normalizeStep(x: any): Step
	return if Palette.validStep(x) then x :: Step else "Soft"
end

function Palette.fromLevel(x: any): Step
	if type(x) ~= "number" or not (x >= 0 and x <= 100) then
		return "Soft"
	end

	return if x <= 40 then "Grey" elseif x <= 85 then "Soft" else "White"
end

local function gamma(v: number): number
	return math.clamp(if v <= 0.0031308 then v * 12.92 else 1.055 * v ^ (1 / 2.4) - 0.055, 0, 1)
end

local function linear(v: number): number
	return if v <= 0.04045 then v / 12.92 else ((v + 0.055) / 1.055) ^ 2.4
end

function Palette.oklch(lightness: number, chroma: number, hue: number): Color3
	local angle = math.rad(hue)
	local a, b = chroma * math.cos(angle), chroma * math.sin(angle)
	local l = (lightness + 0.3963377774 * a + 0.2158037573 * b) ^ 3
	local m = (lightness - 0.1055613458 * a - 0.0638541728 * b) ^ 3
	local s = (lightness - 0.0894841775 * a - 1.291485548 * b) ^ 3

	return Color3.new(
		gamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
		gamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
		gamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
	)
end

function Palette.oklchRaw(lightness: number, chroma: number, hue: number): Color3
	local function rawGamma(v: number): number
		return if v <= 0.0031308 then v * 12.92 else 1.055 * v ^ (1 / 2.4) - 0.055
	end

	local angle = math.rad(hue)
	local a, b = chroma * math.cos(angle), chroma * math.sin(angle)
	local l = (lightness + 0.3963377774 * a + 0.2158037573 * b) ^ 3
	local m = (lightness - 0.1055613458 * a - 0.0638541728 * b) ^ 3
	local s = (lightness - 0.0894841775 * a - 1.291485548 * b) ^ 3

	return Color3.new(
		rawGamma(4.0767416621 * l - 3.3077115913 * m + 0.2309699292 * s),
		rawGamma(-1.2684380046 * l + 2.6097574011 * m - 0.3413193965 * s),
		rawGamma(-0.0041960863 * l - 0.7034186147 * m + 1.7076147010 * s)
	)
end

function Palette.lch(color: Color3): (number, number, number)
	local r, g, b = linear(color.R), linear(color.G), linear(color.B)

	local function cube(v: number): number
		return math.sign(v) * math.abs(v) ^ (1 / 3)
	end

	local l = cube(0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b)
	local m = cube(0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b)
	local s = cube(0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b)
	local L = 0.2104542553 * l + 0.793617785 * m - 0.0040720468 * s
	local a = 1.9779984951 * l - 2.428592205 * m + 0.4505937099 * s
	local blue = 0.0259040371 * l + 0.7827717662 * m - 0.808675766 * s

	return L, math.sqrt(a * a + blue * blue), math.deg(math.atan2(blue, a)) % 360
end

local cached: { [string]: { [string]: Color3 } } = { Grey = {}, Soft = {}, White = {} }

for _, row in
	{
		{ "MainBackground", "BBBEC2", "D9DCE0", "EDEFF2" },
		{ "PFXCard Titlebar knobSurface PFXCanvas", "D0D3D6", "E7E9EC", "FFFFFF" },
		{ "InputFieldBackground textureWell", "C5C7CB", "DEE1E5", "F2F4F6" },
		{ "Button", "C0C3C6", "D9DCE1", "EBEDF0" },
		{ "PFXHover buttonHover", "B6B9BD", "CFD3D9", "E1E4E8" },
		{ "PFXPressed", "ADB0B3", "C4C9D0", "D6DAE0" },
		{ "Border checkerLight", "A9ADB2", "C3C9D0", "D3D8DE" },
		{ "PFXDivider", "BEC1C5", "D3D7DC", "E6E9ED" },
		{ "selection textureSelection replay noticeSurface", "AFC9C1", "CAE0DA", "E0F1ED" },
		{ "grid", "B2B4B8", "C9CED5", "DDE1E6" },
		{ "PFXBurstBlock", "D3C4BA", "EDDDD3", "FFF0E6" },
		{ "PFXBurstStroke", "BFA798", "DBC3B3", "EBD2C2" },
		{ "MainText ButtonText primaryInk key text", "101216", "1B1E23", "1B1E23" },
		{ "SubText secondaryInk ScrollBar checkerDark", "353B44", "4B525E", "4B525E" },
		{ "PFXDim", "3F4550", "59606C", "59606C" },
		{ "PFXIcon", "2A2F37", "3A414B", "3A414B" },
		{ "accent selectedStroke selStroke chanceA", "00503F", "006B59", "006B59" },
		{ "onAccent primaryText", "FFFFFF", "FFFFFF", "FFFFFF" },
		{ "PFXBlue", "0E4A82", "165C9E", "165C9E" },
		{ "PFXBurst burst", "6E3400", "9A4A00", "9A4A00" },
		{ "PFXWarning", "861818", "B02222", "B02222" },
		{ "PFXLimit", "86173F", "AD1F4E", "AD1F4E" },
		{ "PFXOk", "175426", "1F6B30", "1F6B30" },
		{ "curve", "9E3509", "B23B0B", "C9430C" },
		{ "PFXGraphSelected", "134F8A", "1864AB", "1864AB" },
		{ "PFXEnvelope", "17705A", "1F8A6E", "1F8A6E" },
	}
do
	for i, step in Palette.steps do
		local color = Color3.fromHex(row[i + 1])

		for _, key in string.split(row[1], " ") do
			cached[step][key] = color
		end
	end
end

function Palette.roles(step: string?): { [string]: Color3 }
	return table.clone(cached[Palette.normalizeStep(step)])
end

Palette.surfaceRole = table.freeze({
	background = "MainBackground",
	timelineBg = "InputFieldBackground",
	insetField = "InputFieldBackground",
	presetMissingPicture = "InputFieldBackground",
	streamBlockBg = "InputFieldBackground",
	panel = "PFXCard",
	cardFill = "PFXCard",
	cardBg = "PFXCard",
	menuFill = "PFXCard",
	presetSubMenu = "PFXCard",
	canvas = "PFXCanvas",
	lifeSamples = "PFXCanvas",
	segFill = "Button",
	buttonFill = "Button",
	modeBtnFill = "Button",
	buttonHover = "PFXHover",
	presetRowHover = "PFXHover",
	presetQuietPlusHover = "PFXHover",
	presetMorePressed = "PFXPressed",
	border = "Border",
	chipStroke = "Border",
	divider = "PFXDivider",
	menuDivider = "PFXDivider",
	footerLine = "PFXDivider",
	streamBlockStroke = "PFXDivider",
	burstBlockBg = "PFXBurstBlock",
	burstBlockStroke = "PFXBurstStroke",
} :: { [string]: string })

local inkRoles: { [string]: string } = {}
local inkGroups: { [string]: string } = {
	MainText = "ebeff4 e8ecf2 c9d2de bff3e6 cfefff",
	SubText = "a6b2c2 9aa2b1 8b95a7 9fb0c8 aeb5c2 b9c6d6 a08a80",
	PFXDim = "798595 aab2c0 7f8796 8f9aab 9bbcb5 6f7888 5b6373",
	accent = "5cc4af 2f9e88",
	onAccent = "0d1a17 062a22",
	PFXBurst = "ff9966 ffc2a3 ffb48f f0c08a c8b49a",
	key = "ffd54f",
	PFXBlue = "69d0ff 87afc8 bfe6ff 8fc4e2",
	PFXWarning = "e8a0a0 ff8a80 ffb3ad",
	PFXLimit = "ff5caa",
	PFXOk = "7fe0c4 9fe6d2",
}

for role, hexes in inkGroups do
	for _, hex in string.split(hexes, " ") do
		inkRoles[hex] = role
	end
end

function Palette.ink(base: Color3, property: string, step: Step): Color3
	local colors = cached[step]
	local role = inkRoles[base:ToHex():lower()]
	if role then
		if property == "ImageColor3" and (role == "SubText" or role == "PFXDim") then
			return colors.PFXIcon
		end

		return colors[role]
	end

	local L, C, H = Palette.lch(base)
	if L < 0.55 then
		return base
	end

	if C < 0.04 then
		return if L >= 0.85 then colors.MainText elseif L >= 0.68 then colors.SubText else colors.PFXDim
	end

	return Palette.oklch(
		if step == "Grey" then 0.37 else 0.44,
		math.min(C, if step == "Grey" then 0.12 else 0.14),
		H
	)
end

function Palette.graph(step: string?)
	local colors = cached[Palette.normalizeStep(step)]

	return {
		id = "Light",
		canvas = colors.PFXCanvas,
		grid = colors.grid,
		curve = colors.curve,
		point = colors.MainText,
		selected = colors.PFXGraphSelected,
		axisTime = colors.PFXBlue,
		axisValue = colors.PFXBurst,
		continuation = colors.curve:Lerp(colors.PFXCanvas, 0.45),
		continuationEnvelope = colors.PFXEnvelope:Lerp(colors.PFXCanvas, 0.45),
		envelopeHandle = colors.accent,
		envelope = colors.PFXEnvelope,
		thickness = 2,
		radius = 5,
	}
end

local tinted: { [string]: boolean } = table.freeze({
	MainBackground = true,
	PFXCard = true,
	Titlebar = true,
	PFXCanvas = true,
	Button = true,
	PFXHover = true,
	PFXPressed = true,
	InputFieldBackground = true,
	Border = true,
	PFXDivider = true,
})

function Palette.tint(color: Color3, role: string, hue: number, strength: string): Color3
	if not tinted[role] then
		return color
	end

	local L = Palette.lch(color)

	-- White is the maximum lightness of sRGB. There is no valid nonzero chroma at that L.
	if L >= 1 - 1e-6 then
		return color
	end

	local _, _, H = Palette.lch(Color3.fromHSV(hue / 360, 1, 1))
	return Palette.oklch(L, if strength == "Medium" then 0.012 else 0.006, H)
end

return Palette
