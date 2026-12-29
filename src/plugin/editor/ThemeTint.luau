--!strict
local ColorMath = require(script.Parent.ColorMath)
local Defaults = require(script.Parent.NewEffectDefaults)

local Tint = {}

export type Guard = { color: Color3, minimum: number, transparency: number? }

local function channel(v: number): number
	return if v <= 0.04045 then v / 12.92 else ((v + 0.055) / 1.055) ^ 2.4
end

function Tint.luminance(c: Color3): number
	return 0.2126 * channel(c.R) + 0.7152 * channel(c.G) + 0.0722 * channel(c.B)
end

function Tint.contrast(a: Color3, b: Color3): number
	local x, y = Tint.luminance(a), Tint.luminance(b)
	return (math.max(x, y) + 0.05) / (math.min(x, y) + 0.05)
end

function Tint.composite(foreground: Color3, background: Color3, transparency: number): Color3
	return foreground:Lerp(background, math.clamp(transparency, 0, 1))
end

function Tint.color(base: Color3, setting: Defaults.Tint, amount: number?): Color3
	if setting.preset == "Slate" or amount == 0 then
		return base
	end

	local h, s, l = ColorMath.toHSL(base)
	local alpha = math.clamp(amount or 1, 0, 1)
	local delta = ((setting.hue / 360 - h + 0.5) % 1) - 0.5
	local saturation = math.min(0.35, s + (if setting.strength == "Medium" then 0.2 else 0.1))

	if setting.preset == "Custom" and l < 0.45 then
		-- Dark surfaces carry little chroma at low lightness; a stronger target keeps
		-- Soft and Medium visible. Lightness stays fixed and Tint.safe still guards contrast.
		saturation = if setting.strength == "Medium"
			then math.min(0.8, math.max(s + 0.45, 0.7))
			else math.min(0.52, math.max(s + 0.2, 0.44))
	end

	-- A contrast limit fades the chosen surface back toward Slate. Rotating
	-- the hue here would turn a partially applied warm tint purple or green.
	local full = ColorMath.fromHSL(h + delta, saturation, l)

	if alpha >= 1 then
		return full
	end

	-- An RGB blend keeps the hue but can shift HSL lightness. Restore the base value.
	local hue, mixed = ColorMath.toHSL(base:Lerp(full, alpha))
	return ColorMath.fromHSL(hue, mixed, l)
end

function Tint.safe(
	base: Color3,
	setting: Defaults.Tint,
	guards: { Guard },
	maximum: number?
): (Color3, number, number)
	local baseline = {}
	local violations = 0

	for i, guard in guards do
		local ink = Tint.composite(guard.color, base, guard.transparency or 0)
		local actual = Tint.contrast(ink, base)
		baseline[i] = math.min(guard.minimum, actual)

		if actual + 0.00001 < guard.minimum then
			violations += 1
		end
	end

	local function valid(color: Color3): boolean
		for i, guard in guards do
			local ink = Tint.composite(guard.color, color, guard.transparency or 0)

			-- Leave the layered readback its full tolerance for native color rounding.
			local tolerance = if guard.transparency ~= nil then 0 else 0.00001
			if Tint.contrast(ink, color) + tolerance < baseline[i] then
				return false
			end
		end

		return true
	end

	local limit = math.clamp(maximum or 1, 0, 1)
	local full = Tint.color(base, setting, limit)
	if valid(full) then
		return full, limit, violations
	end

	local low, high, result = 0, limit, base

	for _ = 1, 24 do
		local middle = (low + high) / 2
		local candidate = Tint.color(base, setting, middle)
		if valid(candidate) then
			low, result = middle, candidate
		else
			high = middle
		end
	end

	return result, low, violations
end

return Tint
