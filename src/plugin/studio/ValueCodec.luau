--!strict
-- Versioned records contain data only. Arbitrary attribute strings are bytes,
-- not necessarily UTF-8; encode them before JSON, then wrap the record too.
local Encoding = game:GetService("EncodingService")
local Safe = require(script.Parent.SafePayload)
local Read = require(script.Parent.SettingsRead)
local Codec = {}
local maximumBufferBytes = 65536
export type Value = { kind: string, data: any }
local function finite(value: any): boolean
	return type(value) == "number" and value == value and math.abs(value) < math.huge
end
function Codec.bytes(value: string): string
	return buffer.tostring(Encoding:Base64Encode(buffer.fromstring(value)))
end
function Codec.string(wire: any): string?
	if type(wire) ~= "string" or #wire % 4 ~= 0 then
		return nil
	end
	local ok, result = pcall(function()
		return buffer.tostring(Encoding:Base64Decode(buffer.fromstring(wire)))
	end)
	return if ok and Codec.bytes(result) == wire then result else nil
end
local function numbers(data: any, count: number): boolean
	if not Safe.array(data, count) or #data ~= count then
		return false
	end
	for _, value in data do
		if not finite(value) then
			return false
		end
	end
	return true
end
local function enum(typeName: any, itemName: any): EnumItem
	assert(type(typeName) == "string" and type(itemName) == "string", "Invalid enum")
	assert(string.match(typeName, "^[%w_]+$") and string.match(itemName, "^[%w_]+$"), "Invalid enum name")
	local kind = (Enum :: any)[typeName]
	local item = kind[itemName]
	assert(typeof(item) == "EnumItem" and item.EnumType == kind, "Unknown enum item")
	return item
end
function Codec.encode(value: any): (Value?, string?)
	local kind = typeof(value)
	local data: any
	if kind == "number" then
		if not finite(value) then
			return nil, "Non-finite numbers cannot be saved"
		end
		data = value
	elseif kind == "boolean" then
		data = value
	elseif kind == "string" then
		data = Codec.bytes(value)
	elseif kind == "buffer" then
		if buffer.len(value) > maximumBufferBytes then
			return nil, "Saved buffer exceeds 64 KiB"
		end
		data = buffer.tostring(Encoding:Base64Encode(value))
	elseif kind == "Color3" then
		data = { value.R, value.G, value.B }
	elseif kind == "Vector2" then
		data = { value.X, value.Y }
	elseif kind == "Vector3" then
		data = { value.X, value.Y, value.Z }
	elseif kind == "UDim" then
		data = { value.Scale, value.Offset }
	elseif kind == "UDim2" then
		data = { value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset }
	elseif kind == "BrickColor" then
		data = value.Number
	elseif kind == "CFrame" then
		data = { value:GetComponents() }
	elseif kind == "NumberRange" then
		data = { value.Min, value.Max }
	elseif kind == "Rect" then
		data = { value.Min.X, value.Min.Y, value.Max.X, value.Max.Y }
	elseif kind == "Font" then
		data = { Codec.bytes(value.Family), value.Weight.Name, value.Style.Name }
	elseif kind == "EnumItem" then
		data = { string.gsub(tostring(value.EnumType), "^Enum%.", ""), value.Name }
	elseif kind == "NumberSequence" then
		data = {}
		for _, key in value.Keypoints do
			table.insert(data, { key.Time, key.Value, key.Envelope })
		end
	elseif kind == "ColorSequence" then
		data = {}
		for _, key in value.Keypoints do
			table.insert(data, { key.Time, key.Value.R, key.Value.G, key.Value.B })
		end
	else
		return nil, "Unsupported saved value type: " .. kind
	end
	local function validNumbers(raw: any): boolean
		if type(raw) == "number" then
			return finite(raw)
		end
		if type(raw) ~= "table" then
			return true
		end
		for _, field in raw do
			if not validNumbers(field) then
				return false
			end
		end
		return true
	end
	if not validNumbers(data) then
		return nil, "Saved value contains a non-finite component"
	end
	return { kind = kind, data = data }, nil
end
local function decode(raw: Value): any
	local kind, data = raw.kind, raw.data
	if kind == "number" then
		assert(finite(data), "Invalid number")
		return data
	elseif kind == "boolean" then
		assert(type(data) == "boolean", "Invalid boolean")
		return data
	elseif kind == "string" then
		return assert(Codec.string(data), "Invalid string encoding")
	elseif kind == "buffer" then
		assert(
			type(data) == "string" and #data <= math.ceil(maximumBufferBytes / 3) * 4,
			"Saved buffer exceeds 64 KiB"
		)
		local bytes = assert(Codec.string(data), "Invalid buffer encoding")
		assert(#bytes <= maximumBufferBytes, "Saved buffer exceeds 64 KiB")
		return buffer.fromstring(bytes)
	elseif kind == "BrickColor" then
		assert(finite(data) and data % 1 == 0, "Invalid BrickColor")
		return BrickColor.new(data)
	elseif kind == "EnumItem" then
		assert(Safe.array(data, 2) and #data == 2, "Invalid enum record")
		return enum(data[1], data[2])
	elseif kind == "Font" then
		assert(Safe.array(data, 3) and #data == 3, "Invalid Font record")
		return Font.new(
			assert(Codec.string(data[1]), "Invalid font family"),
			enum("FontWeight", data[2]) :: Enum.FontWeight,
			enum("FontStyle", data[3]) :: Enum.FontStyle
		)
	elseif kind == "NumberSequence" or kind == "ColorSequence" then
		assert(Safe.array(data, 20) and #data >= 2, "Invalid sequence record")
		local keys: { any } = {}
		local previous = -1
		for _, tuple in data do
			assert(numbers(tuple, if kind == "NumberSequence" then 3 else 4), "Invalid sequence key")
			-- Equal native times preserve hard steps; decreasing times remain invalid.
			assert(tuple[1] >= 0 and tuple[1] <= 1 and tuple[1] >= previous, "Invalid sequence times")
			previous = tuple[1]
			if kind == "NumberSequence" then
				assert(tuple[3] >= 0, "Invalid sequence envelope")
				table.insert(keys, NumberSequenceKeypoint.new(tuple[1], tuple[2], tuple[3]))
			else
				table.insert(
					keys,
					ColorSequenceKeypoint.new(tuple[1], Color3.new(tuple[2], tuple[3], tuple[4]))
				)
			end
		end
		assert(data[1][1] == 0 and data[#data][1] == 1, "Sequence endpoints are missing")
		return if kind == "NumberSequence" then NumberSequence.new(keys) else ColorSequence.new(keys)
	end
	local widths: { [string]: number } =
		{ Color3 = 3, Vector2 = 2, Vector3 = 3, UDim = 2, UDim2 = 4, CFrame = 12, NumberRange = 2, Rect = 4 }
	assert(widths[kind] and numbers(data, widths[kind]), "Unsupported or invalid saved value")
	if kind == "Color3" then
		return Color3.new(data[1], data[2], data[3])
	elseif kind == "Vector2" then
		return Vector2.new(data[1], data[2])
	elseif kind == "Vector3" then
		return Vector3.new(data[1], data[2], data[3])
	elseif kind == "UDim" then
		return UDim.new(data[1], data[2])
	elseif kind == "UDim2" then
		return UDim2.new(data[1], data[2], data[3], data[4])
	elseif kind == "CFrame" then
		return CFrame.new(table.unpack(data))
	elseif kind == "NumberRange" then
		return NumberRange.new(data[1], data[2])
	elseif kind == "Rect" then
		return Rect.new(data[1], data[2], data[3], data[4])
	end
	error("Unsupported saved value")
end
function Codec.decode(raw: any): (any, string?)
	if
		not Safe.fields(raw, { kind = true, data = true })
		or type(raw.kind) ~= "string"
		or raw.data == nil
	then
		return nil, "Unsupported saved value format; original preserved"
	end
	local ok, result = pcall(decode, raw)
	if not ok then
		return nil, "Unsupported or invalid saved " .. tostring(raw.kind) .. "; original preserved"
	end
	local encoded = Codec.encode(result)
	if not encoded or not Read.equal(encoded, raw) then
		return nil, "Saved " .. raw.kind .. " cannot round-trip without changing its value"
	end
	return result, nil
end
function Codec.encodeAttribute(value: any): (Value?, string?)
	if type(value) == "number" and value ~= value then
		return { kind = "nan", data = true }, nil
	end
	return Codec.encode(value)
end

function Codec.decodeAttribute(raw: any): (any, string?)
	if Safe.fields(raw, { kind = true, data = true }) and raw.kind == "nan" and raw.data == true then
		return 0 / 0, nil
	end
	return Codec.decode(raw)
end

local function nativeScalarEqual(a: any, b: any): boolean
	if typeof(a) == "buffer" then
		return typeof(b) == "buffer"
			and buffer.len(a) == buffer.len(b)
			and buffer.tostring(a) == buffer.tostring(b)
	end
	return a == b or (type(a) == "number" and type(b) == "number" and a ~= a and b ~= b)
end

function Codec.nativeEqual(a: any, b: any): boolean
	return Read.equalWith(a, b, nativeScalarEqual)
end

return Codec
