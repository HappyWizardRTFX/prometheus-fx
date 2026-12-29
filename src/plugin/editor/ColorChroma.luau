--!strict
-- Hue and saturation of a color stop survive a trip through black or white.
-- HSL has no hue at L = 0 or L = 1, so Brightness gestures reuse the last
-- chromatic hue of that exact stop. Every stop keeps its own memory.
local ColorMath = require(script.Parent.ColorMath)

local Chroma = {}
local memory: { [string]: { h: number, s: number } } = {}
local count = 0
local LIMIT = 4096

local function slotKey(keyId: string, docId: string?): string
	return if docId then docId .. ":" .. keyId else keyId
end

function Chroma.resolve(keyId: string, color: Color3, docId: string?): (number, number, number)
	local slot = slotKey(keyId, docId)
	local hue, saturation, lightness = ColorMath.toHSL(color)
	local high = math.max(color.R, color.G, color.B)
	local low = math.min(color.R, color.G, color.B)
	if high - low > 1e-5 then
		if not memory[slot] then
			count += 1
			if count > LIMIT then
				table.clear(memory)
				count = 1
			end
		end

		memory[slot] = { h = hue, s = saturation }
		return hue, saturation, lightness
	end

	local saved = memory[slot]
	if saved and (lightness <= 1e-4 or lightness >= 1 - 1e-4) then
		return saved.h, saved.s, lightness
	end

	return hue, saturation, lightness
end

-- An explicit color choice (picker, Hex) replaces the remembered hue.
function Chroma.forget(keyId: string, docId: string?)
	local slot = slotKey(keyId, docId)
	if memory[slot] then
		memory[slot] = nil
		count -= 1
	end
end

function Chroma.forgetDocument(docId: string)
	local prefix = docId .. ":"

	for key in memory do
		if string.sub(key, 1, #prefix) == prefix then
			memory[key] = nil
			count -= 1
		end
	end
end

return Chroma
