--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Encoding = game:GetService("EncodingService")
local Json = game:GetService("HttpService")

local Storage = {}

local heading = "Brightness curve"
local maxBytes = 140 * 1024
local compression = Enum.CompressionAlgorithm.Zstd

export type Projection = {
	baseBrightness: number,
	active: boolean,
	encodedGain: boolean?,
	brightness: number,
	color: ColorSequence,
	bakedBrightness: number?,
	bakedColor: ColorSequence?,
}

export type Record = { mode: string, curve: string?, gradient: string?, state: Projection? }

function Storage.points(sequence: ColorSequence): { Types.ColorPoint }
	local result = {}

	for _, key in sequence.Keypoints do
		table.insert(result, { t = key.Time, r = key.Value.R, g = key.Value.G, b = key.Value.B })
	end

	return result
end

function Storage.sequence(points: { Types.ColorPoint }): ColorSequence
	local keys = {}

	for _, point in points do
		table.insert(keys, ColorSequenceKeypoint.new(point.t, Color3.new(point.r, point.g, point.b)))
	end

	return ColorSequence.new(keys)
end

local function finite(value: any): boolean
	return type(value) == "number" and value >= 0 and value < math.huge
end

local function readSequence(raw: any): ColorSequence?
	if type(raw) ~= "table" or #raw < 2 or #raw > 20 then
		return nil
	end

	for _, point in raw do
		if
			type(point) ~= "table"
			or not finite(point.t)
			or point.t > 1
			or not finite(point.r)
			or point.r > 1
			or not finite(point.g)
			or point.g > 1
			or not finite(point.b)
			or point.b > 1
		then
			return nil
		end
	end

	local ok, sequence = pcall(Storage.sequence, raw)
	return if ok then sequence else nil
end

local function readState(raw: any): Projection?
	if
		type(raw) ~= "table"
		or raw.version ~= 1
		or type(raw.active) ~= "boolean"
		or (raw.encodedGain ~= nil and type(raw.encodedGain) ~= "boolean")
		or not finite(raw.baseBrightness)
		or not finite(raw.brightness)
	then
		return nil
	end

	local color = readSequence(raw.colors)
	local bakedColor = readSequence(raw.bakedColors)
	if
		not color
		or (raw.bakedColors ~= nil and not bakedColor)
		or (raw.bakedBrightness ~= nil and not finite(raw.bakedBrightness))
		or ((bakedColor ~= nil) ~= (raw.bakedBrightness ~= nil))
	then
		return nil
	end

	return {
		baseBrightness = raw.baseBrightness,
		active = raw.active,
		encodedGain = raw.encodedGain,
		brightness = raw.brightness,
		color = color,
		bakedBrightness = raw.bakedBrightness,
		bakedColor = bakedColor,
	}
end

function Storage.legacyState(text: string?): Projection?
	if not text or #text > 8192 then
		return nil
	end

	local ok, raw = pcall(Json.JSONDecode, Json, text)
	return if ok then readState(raw) else nil
end

function Storage.isPacked(text: string): boolean
	return string.sub(text, 1, #heading) == heading
end

function Storage.summary(record: Record): string
	local state = record.state
	local description = if not state
		then "saved draft"
		elseif not state.active then "paused by Light influence"
		else ("peak %.6g"):format(state.brightness)

	return heading .. " · " .. description
end

function Storage.pack(record: Record): string
	local state = record.state
	local raw = Json:JSONEncode({
		version = 2,
		mode = record.mode,
		curve = record.curve,
		gradient = record.gradient,
		projection = if state
			then {
				version = 1,
				baseBrightness = state.baseBrightness,
				active = state.active,
				encodedGain = state.encodedGain,
				brightness = state.brightness,
				colors = Storage.points(state.color),
				bakedBrightness = state.bakedBrightness,
				bakedColors = if state.bakedColor then Storage.points(state.bakedColor) else nil,
			}
			else nil,
	})

	assert(#raw <= maxBytes, "Brightness authoring exceeds the storage limit")
	local compressed = Encoding:CompressBuffer(buffer.fromstring(raw), compression, 1)
	return Storage.summary(record) .. "\n" .. buffer.tostring(Encoding:Base64Encode(compressed))
end

function Storage.unpack(text: string): Record?
	local separator = string.find(text, "\n", 1, true)
	if not separator or #text > 2 * maxBytes then
		return nil
	end

	local ok, raw = pcall(function()
		local compressed = Encoding:Base64Decode(buffer.fromstring(string.sub(text, separator + 1)))
		local bytes = Encoding:GetDecompressedBufferSize(compressed, compression)
		assert(bytes and bytes <= maxBytes, "Brightness authoring exceeds the storage limit")

		return Json:JSONDecode(buffer.tostring(Encoding:DecompressBuffer(compressed, compression)))
	end)

	if
		not ok
		or type(raw) ~= "table"
		or raw.version ~= 2
		or (raw.mode ~= "Gradient" and raw.mode ~= "Brightness")
		or (raw.curve ~= nil and type(raw.curve) ~= "string")
		or (raw.gradient ~= nil and type(raw.gradient) ~= "string")
	then
		return nil
	end

	local state = readState(raw.projection)
	if raw.projection and not state then
		return nil
	end

	return {
		mode = raw.mode :: string,
		curve = raw.curve :: string?,
		gradient = raw.gradient :: string?,
		state = state,
	}
end

return Storage
