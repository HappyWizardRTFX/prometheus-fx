--!strict
-- Arbitrary user strings/keys never enter Plugin settings as raw structure.
local Http = game:GetService("HttpService")
local Encoding = game:GetService("EncodingService")

local Payload = {}
function Payload.array(raw: any, limit: number): boolean
	if type(raw) ~= "table" or #raw > limit then
		return false
	end

	local count = 0

	for key in raw do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #raw then
			return false
		end

		count += 1
	end

	return count == #raw
end

function Payload.fields(raw: any, allowed: { [string]: boolean }): boolean
	if type(raw) ~= "table" then
		return false
	end

	for key in raw do
		if not allowed[key] then
			return false
		end
	end

	return true
end

function Payload.encode(value: any, maximumBytes: number?): (string?, string?)
	local ok, wire, problem = pcall(function(): (string?, string?)
		local raw = Http:JSONEncode(value)
		if maximumBytes and #raw > maximumBytes then
			return nil, string.format("Saved data exceeds the %d-byte record limit.", maximumBytes)
		end

		return buffer.tostring(Encoding:Base64Encode(buffer.fromstring(raw))), nil
	end)

	if not ok then
		return nil, "Could not encode saved data"
	end

	return wire, problem
end

function Payload.decode(wire: string, maximumBytes: number): (any, string?)
	if #wire > math.ceil(maximumBytes / 3) * 4 or #wire % 4 ~= 0 then
		return nil, "Saved data exceeds its format limits"
	end

	local ok, result = pcall(function()
		local decoded = Encoding:Base64Decode(buffer.fromstring(wire))
		assert(buffer.len(decoded) <= maximumBytes, "Payload is too large")
		return Http:JSONDecode(buffer.tostring(decoded))
	end)

	return if ok then result else nil,
		if ok then nil else "Saved data could not be decoded; original preserved"
end

return Payload
