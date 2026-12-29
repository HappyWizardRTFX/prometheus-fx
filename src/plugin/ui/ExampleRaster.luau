--!strict
-- Geometry and coverage come from the sealed SVG compiler; only role colours vary.
local Encoding = game:GetService("EncodingService")
local Assets = game:GetService("AssetService")
local ColorMath = require(script.Parent.Parent.editor.ColorMath)

local Raster = {}
local PACKED, SPARSE, RLE = 0x5852, 0x5846, 0x5850
local NO_PATCH = 0xFFFFFFFF
local MAXIMUM_BLOCK_BYTES = 4 * 1024 * 1024
local MAX_CACHED_BLOCKS = 6
local MAX_CACHED_PIXELS = 4

type Block = { name: string, data: buffer }
type PixelEntry = { key: string, data: buffer }

local cachedBlocks: { Block } = {}
local cachedPixels: { PixelEntry } = {}
local activeImages = 0
function Raster.liveCount(): number
	return activeImages
end

export type Style = {
	roles: { string },
	pixels: string,
	fixed: string?,
	colors: { { number } },
	width: number?,
	height: number?,
}

export type Resolve = (string, Color3) -> Color3

local function decodeWire(value: string): (buffer, number, boolean)
	if value:sub(1, 1) ~= "~" then
		local encoded = Encoding:Base64Decode(buffer.fromstring(value))
		return Encoding:DecompressBuffer(encoded, Enum.CompressionAlgorithm.Zstd), 0, false
	end

	local name, index = value:match("^~([%w_]+):(%d+)$")
	local offset = tonumber(index)
	assert(name and offset, "Invalid raster block reference")

	for i, entry in cachedBlocks do
		if entry.name == name then
			if i > 1 then
				table.remove(cachedBlocks, i)
				table.insert(cachedBlocks, 1, entry)
			end

			return entry.data, offset, true
		end
	end

	local folder = script.Parent:FindFirstChild("RasterPayloads")
	local asset = folder and folder:FindFirstChild(name)
	assert(asset and asset:IsA("StringValue"), "Missing raster block: " .. name)

	local encoded = Encoding:Base64Decode(buffer.fromstring(asset.Value))
	local size = Encoding:GetDecompressedBufferSize(encoded, Enum.CompressionAlgorithm.Zstd)
	assert(size and size <= MAXIMUM_BLOCK_BYTES, "Raster block exceeds its decoded limit")

	local data = Encoding:DecompressBuffer(encoded, Enum.CompressionAlgorithm.Zstd)
	table.insert(cachedBlocks, 1, { name = name, data = data })

	while #cachedBlocks > MAX_CACHED_BLOCKS do
		table.remove(cachedBlocks)
	end

	return data, offset, true
end

@native
local function fill(output: buffer, at: number, bytes: number, word: number)
	buffer.writeu32(output, at, word)
	local used = 4

	if bytes >= 8 then
		buffer.writeu32(output, at + 4, word)
		used = 8
	end

	while used < bytes do
		local count = math.min(used, bytes - used)
		buffer.copy(output, at + used, output, at, count)
		used += count
	end
end

@native
local function drawPacked(
	data: buffer,
	cursor: number,
	output: buffer,
	at: number,
	palette: { number },
	patch: boolean
): number
	local count = buffer.readu32(data, cursor)
	local lengthWidth, indexWidth = buffer.readu8(data, cursor + 4), buffer.readu8(data, cursor + 5)
	assert(
		(lengthWidth == 1 or lengthWidth == 2) and (indexWidth == 1 or indexWidth == 2),
		"Invalid raster run width"
	)

	local lengths = cursor + 6
	local indices = lengths + count * lengthWidth
	local size = buffer.len(output)

	for _ = 1, count do
		local bytes = 4
			* (if lengthWidth == 1 then buffer.readu8(data, lengths) else buffer.readu16(data, lengths))

		local label = if indexWidth == 1 then buffer.readu8(data, indices) else buffer.readu16(data, indices)
		assert(bytes > 0 and at + bytes <= size, "Invalid raster run extent")

		if not patch or label > 0 then
			local word = palette[if patch then label else label + 1]
			assert(word ~= nil, "Invalid raster palette index")
			fill(output, at, bytes, word)
		end

		lengths += lengthWidth
		indices += indexWidth
		at += bytes
	end

	return at
end

@native
function Raster.pixels(
	style: Style,
	resolve: Resolve?,
	profile: (({ [string]: number }) -> ())?,
	readOnly: boolean?
): buffer
	local began = os.clock()
	local data, cursor, bank = decodeWire(style.pixels)
	local version = buffer.readu16(data, cursor)
	local packed, sparse = version == PACKED, version == SPARSE
	assert(packed or sparse or version == RLE, "Example wire revision differs")

	local anchor, patch = 0, NO_PATCH
	local limit = if sparse and bank then cursor + buffer.readu32(data, cursor - 4) else buffer.len(data)

	if packed then
		anchor, patch = buffer.readu32(data, cursor + 6), buffer.readu32(data, cursor + 10)
		cursor = buffer.readu32(data, cursor + 2)
	end

	local roleCount, paletteCount = buffer.readu16(data, cursor + 2), buffer.readu16(data, cursor + 4)
	assert(roleCount == #style.roles, "Example role inventory differs")
	local red, green, blue = {}, {}, {}

	local keyParts = if profile == nil
		then { style.pixels, style.fixed or "", tostring(style.width or 200), tostring(style.height or 120) }
		else nil

	for i, role in style.roles do
		local original = style.colors[i]
		local base = ColorMath.fromRGBBytes(original)
		local color = if resolve then resolve(role, base) else base

		-- Native Color3 stores float32. Quantise to the source's byte colours
		-- before multiplying, so a half-byte AA tie cannot round oppositely.
		local rByte = math.floor(color.R * 255 + 0.5)
		local gByte = math.floor(color.G * 255 + 0.5)
		local bByte = math.floor(color.B * 255 + 0.5)
		red[i], green[i], blue[i] = rByte, gByte, bByte

		if keyParts then
			table.insert(keyParts, tostring(rByte * 65536 + gByte * 256 + bByte))
		end
	end

	local cacheKey = if keyParts then table.concat(keyParts, "|") else nil
	if cacheKey then
		for i, entry in cachedPixels do
			if entry.key == cacheKey then
				if i > 1 then
					table.remove(cachedPixels, i)
					table.insert(cachedPixels, 1, entry)
				end

				if readOnly then
					return entry.data
				end

				local copy = buffer.create(buffer.len(entry.data))
				buffer.copy(copy, 0, entry.data, 0)
				return copy
			end
		end
	end

	local palette = table.create(paletteCount)
	local decoded = os.clock()
	cursor += 6

	for i = 1, paletteCount do
		local r, g, b = 0, 0, 0
		local count = buffer.readu8(data, cursor + 7)
		for j = 1, count do
			local term = cursor + 8 + (j - 1) * 2
			local role = buffer.readu8(data, term) + 1
			local coefficient = buffer.readu8(data, term + 1)
			r += coefficient * red[role]
			g += coefficient * green[role]
			b += coefficient * blue[role]
		end

		r = math.clamp(buffer.readi16(data, cursor) + math.floor(r / 255 + 0.5), 0, 255)
		g = math.clamp(buffer.readi16(data, cursor + 2) + math.floor(g / 255 + 0.5), 0, 255)
		b = math.clamp(buffer.readi16(data, cursor + 4) + math.floor(b / 255 + 0.5), 0, 255)
		palette[i] = r + g * 256 + b * 65536 + buffer.readu8(data, cursor + 6) * 16777216
		cursor += 8 + count * 2
	end

	local size = (style.width or 200) * (style.height or 120) * 4
	local output: buffer

	if sparse then
		local fixed = assert(style.fixed, "Missing fixed pixel layer")
		local dataFixed, position, bankFixed = decodeWire(fixed)
		if bankFixed then
			assert(buffer.readu32(dataFixed, position) == size, "Example fixed pixel canvas differs")
			output = buffer.create(size)
			buffer.copy(output, 0, dataFixed, position + 4, size)
		else
			output = dataFixed
			assert(buffer.len(output) == size, "Example fixed pixel canvas differs")
		end
	else
		output = buffer.create(size)
	end

	local colored = os.clock()

	if packed then
		assert(
			drawPacked(data, anchor, output, 0, palette, false) == size,
			"Raster anchor does not fill the canvas"
		)

		if patch ~= NO_PATCH then
			drawPacked(data, patch + 4, output, buffer.readu32(data, patch) * 4, palette, true)
		end
	else
		local at = 0

		while cursor < limit do
			if sparse then
				at = buffer.readu32(data, cursor)
				cursor += 4
			end

			local bytes = buffer.readu16(data, cursor) * 4
			local word = palette[buffer.readu16(data, cursor + 2) + 1]
			assert(bytes > 0 and at + bytes <= size and word, "Invalid example pixel run")
			fill(output, at, bytes, word)
			at += bytes
			cursor += 4
		end

		assert(sparse or at == size, "Example pixels do not fill the approved canvas")
	end

	if profile then
		profile({
			decodeMs = (decoded - began) * 1000,
			paletteMs = (colored - decoded) * 1000,
			runsMs = (os.clock() - colored) * 1000,
			palette = paletteCount,
			roles = roleCount,
		})
	end

	if cacheKey then
		local saved = buffer.create(buffer.len(output))
		buffer.copy(saved, 0, output, 0)
		table.insert(cachedPixels, 1, { key = cacheKey, data = saved })

		while #cachedPixels > MAX_CACHED_PIXELS do
			table.remove(cachedPixels)
		end
	end

	return output
end

function Raster.warm(style: Style, resolve: Resolve?)
	Raster.pixels(style, resolve, nil, true)
end

function Raster.new(frames: { Style }, resolve: Resolve?, initialFrames: { [number]: boolean }?)
	assert(#frames > 0 and #frames <= 7, "Example atlas exceeds the approved composition")
	local width, height = frames[1].width or 200, frames[1].height or 120
	local rows = math.min(#frames, math.floor(1024 / height))
	local columns = math.ceil(#frames / rows)
	assert(columns * width <= 1024, "Master atlas exceeds native image dimensions")

	local size = Vector2.new(columns * width, rows * height)

	local function offset(index: number): Vector2
		return Vector2.new(math.floor((index - 1) / rows) * width, ((index - 1) % rows) * height)
	end

	local native: EditableImage? =
		assert(Assets:CreateEditableImage({ Size = size }), "Example image allocation failed")

	local closed = false
	local function paint(styles: { Style }, colors: Resolve?, selected: { [number]: boolean }?)
		assert(not closed and #styles == #frames, "Example atlas ownership differs")

		for i, style in styles do
			if selected and not selected[i] then
				continue
			end

			assert(
				(style.width or 200) == width and (style.height or 120) == height,
				"Atlas frame dimensions differ"
			)

			assert(native, "ExampleRaster: native"):WritePixelsBuffer(
				offset(i),
				Vector2.new(width, height),
				Raster.pixels(style, colors, nil, true)
			)
		end
	end

	local ok, problem = pcall(function()
		paint(frames, resolve, initialFrames)
		return true
	end)
	if not ok then
		assert(native, "ExampleRaster: native"):Destroy()
		error(problem, 0)
	end

	activeImages += 1
	local owner: any
	owner = {
		image = native,
		offset = offset,
		paint = paint,

		close = function()
			if not closed then
				closed = true
				assert(native, "ExampleRaster: native"):Destroy()
				native = nil
				owner.image = nil
				activeImages -= 1
			end
		end,
	}

	return owner
end

return Raster
