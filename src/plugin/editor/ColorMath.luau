--!strict
-- HSL lightness is an editing operation on the existing RGB representation.
local ColorMath = {}
function ColorMath.toHSL(color: Color3): (number, number, number)
	local r, g, b = color.R, color.G, color.B
	local high, low = math.max(r, g, b), math.min(r, g, b)
	local delta, lightness = high - low, (high + low) / 2
	if delta == 0 then
		return 0, 0, lightness
	end

	local hue = if high == r
		then (g - b) / delta % 6
		else if high == g then (b - r) / delta + 2 else (r - g) / delta + 4

	return hue / 6, delta / (1 - math.abs(2 * lightness - 1)), lightness
end

function ColorMath.fromHSL(hue: number, saturation: number, lightness: number): Color3
	local l, s = math.clamp(lightness, 0, 1), math.clamp(saturation, 0, 1)
	local c = (1 - math.abs(2 * l - 1)) * s
	local h = (hue % 1) * 6
	local x, m = c * (1 - math.abs(h % 2 - 1)), l - c / 2
	local r, g, b = 0, 0, 0

	if h < 1 then
		r, g = c, x
	elseif h < 2 then
		r, g = x, c
	elseif h < 3 then
		g, b = c, x
	elseif h < 4 then
		g, b = x, c
	elseif h < 5 then
		r, b = x, c
	else
		r, b = c, x
	end

	return Color3.new(r + m, g + m, b + m)
end

function ColorMath.fromSavedHex(value: string): Color3
	return Color3.fromHex(value)
end

function ColorMath.fromRGBBytes(values: { number }): Color3
	return Color3.fromRGB(values[1], values[2], values[3])
end

-- Each negative axis uses its positive color's complement. L1 weights keep
-- equal +X/+Z purple, distinct from the brighter -Y magenta.
function ColorMath.axisDirection(v: Vector3): Color3
	local sum = math.abs(v.X) + math.abs(v.Y) + math.abs(v.Z)
	if sum == 0 then
		return Color3.new(0.5, 0.5, 0.5)
	end

	local x, y, z = v.X / sum, v.Y / sum, v.Z / sum
	local negative = math.max(0, -x) + math.max(0, -y) + math.max(0, -z)
	return Color3.new(negative + x, negative + y, negative + z)
end

return ColorMath
