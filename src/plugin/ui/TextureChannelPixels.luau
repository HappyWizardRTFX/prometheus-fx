--!strict
-- Pure RGBA8 transform. Offsets and count are in pixels, and 15 is a UI bypass.
local Pixels = { R = 1, G = 2, B = 4, A = 8, None = 0, Original = 15 }
local offsets: { [number]: number } = { [1] = 0, [2] = 1, [4] = 2, [8] = 3 }

function Pixels.single(mask: number): boolean
	return offsets[mask] ~= nil
end

function Pixels.valid(mask: number): boolean
	return type(mask) == "number" and mask >= 0 and mask <= 15 and mask % 1 == 0
end

function Pixels.convert(src: buffer, dst: buffer, mask: number, first: number, count: number)
	local bytes = buffer.len(src)
	assert(src ~= dst and buffer.len(dst) == bytes and bytes % 4 == 0, "Invalid RGBA buffers")
	assert(Pixels.valid(mask), "Invalid channel mask")

	assert(
		first >= 0 and first % 1 == 0 and count >= 0 and count % 1 == 0 and first + count <= bytes / 4,
		"Invalid pixel range"
	)

	local start, last = first * 4, (first + count) * 4 - 1

	if count == 0 then
		return
	elseif mask == 0 then
		buffer.fill(dst, start, 0, count * 4)
		return
	elseif mask == 15 then
		buffer.copy(dst, start, src, start, count * 4)
		return
	end

	local offset = offsets[mask]
	if offset ~= nil then
		for i = start, last, 4 do
			local v = buffer.readu8(src, i + offset)
			buffer.writeu32(dst, i, 0xFF000000 + v * 0x010101)
		end

		return
	end

	-- Luau buffer words are little-endian. RGBA in memory is 0xAABBGGRR.
	local keep = 0

	for channel = 0, 3 do
		if bit32.btest(mask, 2 ^ channel) then
			keep = bit32.bor(keep, bit32.lshift(255, 8 * channel))
		end
	end

	if bit32.btest(mask, Pixels.A) then
		for i = start, last, 4 do
			buffer.writeu32(dst, i, bit32.band(buffer.readu32(src, i), keep))
		end

		return
	end

	-- With alpha excluded the high byte is zero, so adding opaque alpha
	-- cannot carry into any RGB byte.
	for i = start, last, 4 do
		buffer.writeu32(dst, i, bit32.band(buffer.readu32(src, i), keep) + 0xFF000000)
	end
end

return table.freeze(Pixels)
