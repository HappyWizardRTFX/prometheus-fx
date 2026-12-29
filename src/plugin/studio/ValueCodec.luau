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

-- How each type is written as plain data. The second result says why it cannot be.
local encoders: { [string]: (value: any) -> (any, string?) } = {
	number = function(value)
		if not finite(value) then
			return nil, "Non-finite numbers cannot be saved"
		end

		return value
	end,
	boolean = function(value)
		return value
	end,
	string = Codec.bytes,
	buffer = function(value)
		if buffer.len(value) > maximumBufferBytes then
			return nil, "Saved buffer exceeds 64 KiB"
		end

		return buffer.tostring(Encoding:Base64Encode(value))
	end,
	Color3 = function(value)
		return { value.R, value.G, value.B }
	end,
	Vector2 = function(value)
		return { value.X, value.Y }
	end,
	Vector3 = function(value)
		return { value.X, value.Y, value.Z }
	end,
	UDim = function(value)
		return { value.Scale, value.Offset }
	end,
	UDim2 = function(value)
		return { value.X.Scale, value.X.Offset, value.Y.Scale, value.Y.Offset }
	end,
	BrickColor = function(value)
		return value.Number
	end,
	CFrame = function(value)
		return { value:GetComponents() }
	end,
	NumberRange = function(value)
		return { value.Min, value.Max }
	end,
	Rect = function(value)
		return { value.Min.X, value.Min.Y, value.Max.X, value.Max.Y }
	end,
	Font = function(value)
		return { Codec.bytes(value.Family), value.Weight.Name, value.Style.Name }
	end,
	EnumItem = function(value)
		return { string.gsub(tostring(value.EnumType), "^Enum%.", ""), value.Name }
	end,
	NumberSequence = function(value)
		local data = {}

		for _, key in value.Keypoints do
			table.insert(data, { key.Time, key.Value, key.Envelope })
		end

		return data
	end,
	ColorSequence = function(value)
		local data = {}

		for _, key in value.Keypoints do
			table.insert(data, { key.Time, key.Value.R, key.Value.G, key.Value.B })
		end

		return data
	end,
}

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

function Codec.encode(value: any): (Value?, string?)
	local kind = typeof(value)
	local encoder = encoders[kind]
	if not encoder then
		return nil, "Unsupported saved value type: " .. kind
	end

	local data, problem = encoder(value)
	if problem then
		return nil, problem
	end

	if not validNumbers(data) then
		return nil, "Saved value contains a non-finite component"
	end

	return { kind = kind, data = data }, nil
end

-- Reads the points of a sequence. "width" is how many numbers one point has.
local function sequence(data: any, width: number, point: (tuple: { number }) -> any): { any }
	assert(Safe.array(data, 20) and #data >= 2, "Invalid sequence record")
	local keys: { any } = {}
	local previous = -1

	for _, tuple in data do
		assert(numbers(tuple, width), "Invalid sequence key")

		-- Equal native times preserve hard steps; decreasing times remain invalid.
		assert(tuple[1] >= 0 and tuple[1] <= 1 and tuple[1] >= previous, "Invalid sequence times")
		previous = tuple[1]
		table.insert(keys, point(tuple))
	end

	assert(data[1][1] == 0 and data[#data][1] == 1, "Sequence endpoints are missing")
	return keys
end

-- A type that is only a list of numbers.
local function fromNumbers(width: number, make: (...number) -> any): (data: any) -> any
	return function(data)
		assert(numbers(data, width), "Unsupported or invalid saved value")
		return make(table.unpack(data))
	end
end

local decoders: { [string]: (data: any) -> any } = {
	number = function(data)
		assert(finite(data), "Invalid number")
		return data
	end,
	boolean = function(data)
		assert(type(data) == "boolean", "Invalid boolean")
		return data
	end,
	string = function(data)
		return assert(Codec.string(data), "Invalid string encoding")
	end,
	buffer = function(data)
		assert(
			type(data) == "string" and #data <= math.ceil(maximumBufferBytes / 3) * 4,
			"Saved buffer exceeds 64 KiB"
		)

		local bytes = assert(Codec.string(data), "Invalid buffer encoding")
		assert(#bytes <= maximumBufferBytes, "Saved buffer exceeds 64 KiB")
		return buffer.fromstring(bytes)
	end,
	BrickColor = function(data)
		assert(finite(data) and data % 1 == 0, "Invalid BrickColor")
		return BrickColor.new(data)
	end,
	EnumItem = function(data)
		assert(Safe.array(data, 2) and #data == 2, "Invalid enum record")
		return enum(data[1], data[2])
	end,
	Font = function(data)
		assert(Safe.array(data, 3) and #data == 3, "Invalid Font record")

		return Font.new(
			assert(Codec.string(data[1]), "Invalid font family"),
			enum("FontWeight", data[2]) :: Enum.FontWeight,
			enum("FontStyle", data[3]) :: Enum.FontStyle
		)
	end,
	NumberSequence = function(data)
		return NumberSequence.new(sequence(data, 3, function(tuple)
			assert(tuple[3] >= 0, "Invalid sequence envelope")
			return NumberSequenceKeypoint.new(tuple[1], tuple[2], tuple[3])
		end))
	end,
	ColorSequence = function(data)
		return ColorSequence.new(sequence(data, 4, function(tuple)
			return ColorSequenceKeypoint.new(tuple[1], Color3.new(tuple[2], tuple[3], tuple[4]))
		end))
	end,
	Color3 = fromNumbers(3, Color3.new),
	Vector2 = fromNumbers(2, Vector2.new),
	Vector3 = fromNumbers(3, Vector3.new),
	UDim = fromNumbers(2, UDim.new),
	UDim2 = fromNumbers(4, UDim2.new :: any),
	CFrame = fromNumbers(12, CFrame.new :: any),
	NumberRange = fromNumbers(2, NumberRange.new),
	Rect = fromNumbers(4, Rect.new :: any),
}

local function decode(raw: Value): any
	local decoder = assert(decoders[raw.kind], "Unsupported or invalid saved value")
	return decoder(raw.data)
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
