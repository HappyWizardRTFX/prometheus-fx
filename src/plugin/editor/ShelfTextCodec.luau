--!strict
-- Settings keys have transport restrictions; keep opaque IDs as data.
local Encoding = game:GetService("EncodingService")

local Codec = { tag = "base64url-utf8-v1" }
function Codec.encode(value: string): string
	local wire = buffer.tostring(Encoding:Base64Encode(buffer.fromstring(value)))
	return (wire:gsub("%+", "-"):gsub("/", "_"):gsub("=+$", ""))
end

function Codec.decode(value: string): string?
	if #value == 0 or string.find(value, "[^%w_%-]") then
		return nil
	end

	local wire = value:gsub("-", "+"):gsub("_", "/")
	wire ..= string.rep("=", (4 - #wire % 4) % 4)
	local ok, decoded = pcall(function()
		return buffer.tostring(Encoding:Base64Decode(buffer.fromstring(wire)))
	end)
	if not ok or not utf8.len(decoded) or Codec.encode(decoded) ~= value then
		return nil
	end

	return decoded
end

function Codec.unsafeKey(value: string): boolean
	return string.find(value, ".", 1, true) ~= nil
		or string.find(value, "\\", 1, true) ~= nil
		or string.find(value, '"', 1, true) ~= nil
		or string.find(value, "%c") ~= nil
end

return Codec
