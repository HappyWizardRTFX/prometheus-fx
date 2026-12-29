--!strict
-- Reversibly remove nested Base64 transport overhead before compression.
-- Operates on bytes, never interprets/migrates a saved record. Exact byte
-- restoration also preserves opaque future records and their wire identity.
local Encoding = game:GetService("EncodingService")

local Transport = {}
local maximumDepth = 8

local function header(kind: number, size: number): string
	local bytes = buffer.create(5)
	buffer.writeu8(bytes, 0, kind)
	buffer.writeu32(bytes, 1, size)

	return buffer.tostring(bytes)
end

local function base64(raw: string): string?
	if #raw < 64 or #raw % 4 ~= 0 or not string.match(raw, "^[%w%+/]+=*$") then
		return nil
	end

	local ok, bytes = pcall(Encoding.Base64Decode, Encoding, buffer.fromstring(raw))
	if not ok or buffer.tostring(Encoding:Base64Encode(bytes)) ~= raw then
		return nil
	end

	return buffer.tostring(bytes)
end

local function encode(raw: string, depth: number): string
	if depth >= maximumDepth then
		return header(0, #raw) .. raw
	end

	local decoded = base64(raw)
	if decoded then
		return header(1, 0) .. encode(decoded, depth + 1)
	end

	local parts, cursor, scan = {}, 1, 1
	while scan <= #raw do
		local first, last = string.find(raw, "[%w%+/]+=*", scan)
		if not first or not last then
			break
		end

		if last - first + 1 >= 64 then
			local inner = base64(string.sub(raw, first, last))
			if inner then
				if first > cursor then
					local literal = string.sub(raw, cursor, first - 1)
					table.insert(parts, header(0, #literal) .. literal)
				end

				table.insert(parts, header(1, 0) .. encode(inner, depth + 1))
				cursor = last + 1
			end
		end

		scan = last + 1
	end

	if #parts == 0 then
		return header(0, #raw) .. raw
	end

	if cursor <= #raw then
		local literal = string.sub(raw, cursor)
		table.insert(parts, header(0, #literal) .. literal)
	end

	return header(2, #parts) .. table.concat(parts)
end

function Transport.encode(raw: string): buffer
	return buffer.fromstring(encode(raw, 0))
end

function Transport.decode(bytes: buffer, maximumBytes: number): string
	local cursor, length = 0, buffer.len(bytes)

	local function read(depth: number): string
		assert(
			depth <= maximumDepth * 2 + 1 and cursor + 5 <= length,
			"Invalid settings transport nesting/header"
		)

		local kind, size = buffer.readu8(bytes, cursor), buffer.readu32(bytes, cursor + 1)
		cursor += 5

		if kind == 0 then
			assert(size <= maximumBytes and cursor + size <= length, "Invalid settings transport literal")
			local raw = buffer.readstring(bytes, cursor, size)
			cursor += size

			return raw
		elseif kind == 1 then
			assert(size == 0, "Invalid settings Base64 header")
			local raw = read(depth + 1)
			assert(math.ceil(#raw / 3) * 4 <= maximumBytes, "Settings transport expansion exceeds its bound")

			return buffer.tostring(Encoding:Base64Encode(buffer.fromstring(raw)))
		elseif kind == 2 then
			assert(
				size > 0 and size <= math.floor((length - cursor) / 5),
				"Invalid settings transport segments"
			)

			local parts, total = {}, 0

			for _ = 1, size do
				local raw = read(depth + 1)
				total += #raw
				assert(total <= maximumBytes, "Settings transport output exceeds its bound")
				table.insert(parts, raw)
			end

			return table.concat(parts)
		end

		error("Unsupported settings transport kind")
	end

	local result = read(0)
	assert(cursor == length, "Trailing settings transport bytes")
	return result
end

return Transport
