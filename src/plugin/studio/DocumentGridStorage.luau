--!strict
-- Keep UUIDs apart from reusable curve geometry in large compressed documents.
-- The restored JSON is byte-identical, including spelling, order and unknown fields.
local Http = game:GetService("HttpService")
local Encoding = game:GetService("EncodingService")

local Storage = { name = "zstd-guid-table-v1" }
local hex4 = string.rep("%x", 4)

local guid = '"'
	.. hex4
	.. hex4
	.. "%-"
	.. hex4
	.. "%-"
	.. hex4
	.. "%-"
	.. hex4
	.. "%-"
	.. hex4
	.. hex4
	.. hex4
	.. '"'

local binaryForHex: { [string]: string } = {}
local hexForBinary: { [string]: string } = {}

for i = 0, 255 do
	local hex, byte = string.format("%02x", i), string.char(i)
	binaryForHex[hex], hexForBinary[byte] = byte, hex
end

local function pack(raw: string): string
	local bytes = Encoding:CompressBuffer(buffer.fromstring(raw), Enum.CompressionAlgorithm.Zstd, 1)
	return buffer.tostring(Encoding:Base64Encode(bytes))
end

local function unpackPart(wire: any, limit: number): string
	assert(type(wire) == "string" and #wire <= math.ceil(limit / 3) * 4, "Invalid authoring payload")
	local bytes = Encoding:Base64Decode(buffer.fromstring(wire))
	local size = Encoding:GetDecompressedBufferSize(bytes, Enum.CompressionAlgorithm.Zstd)
	assert(size and size <= limit, "Authoring payload exceeds its byte budget")

	local result = Encoding:DecompressBuffer(bytes, Enum.CompressionAlgorithm.Zstd)
	assert(buffer.len(result) == size, "Authoring payload size changed")
	return buffer.tostring(result)
end

function Storage.encode(json: string, version: number): string?
	local ids: { string } = {}
	local positions: { [string]: number } = {}
	local keyed = string.gsub(json, guid, function(literal: string): string
		local spelling = string.sub(literal, 2, -2)
		local lower = string.lower(spelling)
		local uppercase = lower ~= spelling
		if uppercase and string.upper(spelling) ~= spelling then
			return literal
		end

		local index = positions[lower]
		if not index then
			local hex = string.gsub(lower, "%-", "")
			local bytes = string.gsub(hex, "..", binaryForHex)
			table.insert(ids, bytes)
			index = #ids
			positions[lower] = index
		end

		-- A JSON encoder always escapes NUL, so this marker cannot collide with user text.
		return "\0" .. tostring(if uppercase then -index else index) .. ":"
	end)

	if #ids < 32 then
		return nil
	end

	return Http:JSONEncode({
		version = version,
		encoding = Storage.name,
		ids = buffer.tostring(Encoding:Base64Encode(buffer.fromstring(table.concat(ids)))),
		payload = pack(keyed),
	})
end

function Storage.decode(data: any, limit: number): string
	assert(
		type(data.ids) == "string" and #data.ids <= math.ceil(math.floor(limit / 36) * 16 / 3) * 4,
		"Invalid authoring identifier table"
	)

	local ids = Encoding:Base64Decode(buffer.fromstring(data.ids))
	local bytes = buffer.len(ids)
	assert(
		bytes > 0 and bytes % 16 == 0 and bytes / 16 <= math.floor(limit / 36),
		"Invalid authoring identifier table"
	)

	local keyed = unpackPart(data.payload, limit)
	local count = bytes / 16
	local length = #keyed
	local cache: { [number]: string } = {}
	local restored = string.gsub(keyed, "%z(%-?%d+):", function(reference: string): string
		local signed = tonumber(reference)
		assert(
			signed and #reference <= 6 and signed ~= 0 and math.abs(signed) <= count,
			"Invalid authoring identifier reference"
		)

		length += 38 - (#reference + 2)
		assert(length <= limit, "Expanded authoring document exceeds its byte budget")
		local index = math.abs(signed)
		local id = cache[index]
		if not id then
			local hex = string.gsub(buffer.readstring(ids, (index - 1) * 16, 16), ".", hexForBinary)
			id = string.sub(hex, 1, 8)
				.. "-"
				.. string.sub(hex, 9, 12)
				.. "-"
				.. string.sub(hex, 13, 16)
				.. "-"
				.. string.sub(hex, 17, 20)
				.. "-"
				.. string.sub(hex, 21, 32)
			cache[index] = id
		end

		return '"' .. (if signed < 0 then string.upper(id) else id) .. '"'
	end)

	assert(
		#restored == length and not string.find(restored, "\0", 1, true),
		"Invalid authoring identifier marker"
	)

	return restored
end

return Storage
