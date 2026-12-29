--!strict
local Types = require(script.Parent.Parent.Shared.Types)

local Presets = {}

export type Palette = { name: string, points: { Types.ColorPoint }, variants: { { Types.ColorPoint } } }

local function p(t: number, hex: string): Types.ColorPoint
	local n = assert(tonumber(hex, 16))
	return { t = t, r = math.floor(n / 65536) / 255, g = math.floor(n / 256) % 256 / 255, b = n % 256 / 255 }
end

local function palette(name: string, variants: { { Types.ColorPoint } }): Palette
	return { name = name, points = variants[1], variants = variants }
end

Presets.builtins = {
	palette("Fire", {
		{ p(0, "FFF2A6"), p(0.35, "FF5908"), p(1, "260401") },
		{ p(0, "FFF7E5"), p(0.4, "E69C60"), p(1, "392326") },
		{ p(0, "FFFFDE"), p(0.18, "FFD344"), p(0.42, "FF6B18"), p(0.7, "BA261B"), p(1, "240C1B") },
	}),
	palette("Water", {
		{ p(0, "D7FCFF"), p(0.45, "19B9C9"), p(1, "062D59") },
		{ p(0, "E0FFF0"), p(0.5, "32CDB3"), p(1, "083B49") },
		{ p(0, "E9F3FF"), p(0.3, "68BFF2"), p(0.65, "3275B8"), p(1, "142944") },
	}),
	palette("Smoke", {
		{ p(0, "ACBBC9"), p(0.5, "515F70"), p(1, "171F2B") },
		{ p(0, "C7BBAA"), p(0.5, "71645B"), p(1, "292323") },
		{ p(0, "C8B9A6"), p(0.45, "797574"), p(1, "28394D") },
		{ p(0, "C5D1DA"), p(0.5, "858181"), p(1, "352D29") },
		{ p(0, "C8C8C8"), p(0.5, "737373"), p(1, "242424") },
		{ p(0, "F4F6F8"), p(0.45, "D5DCE2"), p(1, "A7B2BC") },
	}),
	palette("Magic", {
		{ p(0, "EBFFFC"), p(0.1, "EBFFFC"), p(0.23, "40FFD9"), p(0.55, "7326FF"), p(1, "FF1473") },
		{ p(0, "FFF1B8"), p(0.28, "FF77AA"), p(0.65, "9A3BDA"), p(1, "24114F") },
		{ p(0, "0C2544"), p(0.5, "9CFFF0"), p(0.5, "381343"), p(0.76, "E54183"), p(1, "FFCF77") },
		{ p(0, "EFFFF2"), p(0.3, "B1F33E"), p(0.68, "1EAB9B"), p(1, "142744") },
		{ p(0, "FFEDFA"), p(0.25, "C3A0FF"), p(0.6, "4A61D8"), p(1, "091B42") },
		{ p(0, "FFFBEA"), p(0.22, "FFE07A"), p(0.55, "9DF5D8"), p(0.82, "7FB8FF"), p(1, "5B6CFF") },
	}),
	palette("Grayscale", {
		{ p(0, "FFFFFF"), p(1, "000000") },
		{ p(0, "000000"), p(1, "FFFFFF") },
		{ p(0, "000000"), p(0.5, "FFFFFF"), p(1, "000000") },
	}),
}

Presets.white = { p(0, "FFFFFF"), p(1, "FFFFFF") }

function Presets.reversed(points: { Types.ColorPoint }): { Types.ColorPoint }
	local result: { Types.ColorPoint } = table.create(#points)

	for i = #points, 1, -1 do
		local point = points[i]
		table.insert(result, { t = math.clamp(1 - point.t, 0, 1), r = point.r, g = point.g, b = point.b })
	end

	if #result > 0 then
		result[1].t, result[#result].t = 0, 1
	end

	return result
end

return Presets
