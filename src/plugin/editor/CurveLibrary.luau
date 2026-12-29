--!strict
local Http = game:GetService("HttpService")
local Encoding = game:GetService("EncodingService")
local Safe = require(script.Parent.Parent.studio.SafePayload)
local Transport = require(script.Parent.Parent.studio.SettingsTransport)
local Presets = require(script.Parent.Presets)
local CurvePreset = require(script.Parent.CurvePreset)
local Read = require(script.Parent.Parent.studio.SettingsRead)

local Library = {}
Library.limit = 64

export type Record = { id: string, name: string, data: CurvePreset.Data }
export type Model = { version: number, order: { string }, records: { [string]: Record } }

local maximumBytes = 8 * 1024 * 1024
local function unpackWire(wire: string): (any, string?)
	local raw, problem = Safe.decode(wire, maximumBytes)
	if type(raw) ~= "table" or raw.storage == nil then
		return raw, problem
	end

	local ok, model = pcall(function()
		assert(
			Safe.fields(raw, { storage = true, encoding = true, bytes = true, payload = true })
				and raw.storage == 1
				and raw.encoding == "zstd-base64-transport-v1"
				and type(raw.bytes) == "number"
				and raw.bytes % 1 == 0
				and raw.bytes >= 0
				and raw.bytes <= maximumBytes
				and type(raw.payload) == "string"
				and #raw.payload <= math.ceil(maximumBytes / 3) * 4,
			"Unsupported curve storage envelope"
		)

		local compressed = Encoding:Base64Decode(buffer.fromstring(raw.payload))
		local size = Encoding:GetDecompressedBufferSize(compressed, Enum.CompressionAlgorithm.Zstd)

		-- Bound the native allocation before decompression, then every transport
		-- expansion. The envelope never changes the logical v1 curve schema.
		assert(
			size and size <= maximumBytes * 2 + 10 and size <= raw.bytes * 2 + 10,
			"Curve storage decompression exceeds its bound"
		)

		local decoded = Encoding:DecompressBuffer(compressed, Enum.CompressionAlgorithm.Zstd)
		assert(buffer.len(decoded) == size, "Curve storage decompression size changed")
		local json = Transport.decode(decoded, raw.bytes)
		assert(#json == raw.bytes, "Curve storage restored size differs")

		return Http:JSONDecode(json)
	end)

	return if ok then model else nil,
		if ok then nil else "Unsupported or damaged curve storage; original preserved"
end

function Library.defaults(): Model
	local order = {}

	for _, entry in Presets.catalog do
		table.insert(order, entry.id)
	end

	return { version = 1, order = order, records = {} }
end

function Library.decode(wire: string?): (Model?, string?)
	if wire == "" then
		return Library.defaults(), nil
	end

	if not wire then
		return nil, "Unsupported curve library; original preserved"
	end

	local raw, problem = unpackWire(wire)
	if not raw then
		return nil, problem
	end

	if
		not Safe.fields(raw, { version = true, order = true, records = true })
		or raw.version ~= 1
		or not Safe.array(raw.order, 100000)
		or type(raw.records) ~= "table"
	then
		return nil, "Unsupported curve library version; original preserved"
	end

	local seen: { [string]: boolean } = {}

	for _, id in raw.order do
		if type(id) ~= "string" or seen[id] or (not Presets.describe(id) and raw.records[id] == nil) then
			return nil, "Unsupported curve order; original preserved"
		end

		seen[id] = true
	end

	for id, record in raw.records do
		if
			type(id) ~= "string"
			or not Safe.fields(record, { id = true, name = true, data = true })
			or record.id ~= id
			or type(record.name) ~= "string"
			or #record.name > 160
			or not utf8.len(record.name)
			or Presets.describe(id)
			or not seen[id]
		then
			return nil, "Unsupported saved curve record; original preserved"
		end

		local curve = CurvePreset.curve(record.data)
		if not curve then
			return nil, "Unsupported saved curve data; original preserved"
		end
	end

	return raw :: Model, nil
end

function Library.encode(model: Model): (string?, string?)
	local wire, problem = Safe.encode(model)
	if not wire then
		return nil, problem
	end

	local valid, invalid = Library.decode(wire)
	if not valid then
		return nil, invalid
	end

	local ok, envelope = pcall(function()
		local json = buffer.tostring(Encoding:Base64Decode(buffer.fromstring(wire)))
		local compressed = Encoding:CompressBuffer(Transport.encode(json), Enum.CompressionAlgorithm.Zstd, 3)

		return {
			storage = 1,
			encoding = "zstd-base64-transport-v1",
			bytes = #json,
			payload = buffer.tostring(Encoding:Base64Encode(compressed)),
		}
	end)

	if not ok then
		return nil, "Could not compress saved curves; original preserved"
	end

	local packed, failed = Safe.encode(envelope)
	if not packed then
		return nil, failed
	end

	if #packed >= #wire then
		return wire, nil
	end

	local restored, damaged = Library.decode(packed)
	return if restored then packed else nil, damaged
end

function Library.copy(model: Model): Model
	return Read.copy(model)
end

function Library.count(model: Model): number
	local count = 0

	for _ in model.records do
		count += 1
	end

	return count
end

function Library.duplicate(model: Model, data: CurvePreset.Data): string?
	local canonical = CurvePreset.canonical(data)

	for id, record in model.records do
		if CurvePreset.canonical(record.data) == canonical then
			return id
		end
	end

	return nil
end

function Library.append(model: Model, data: CurvePreset.Data): (string?, string?)
	if Library.duplicate(model, data) then
		return nil, "Already in the row"
	end

	if Library.count(model) >= Library.limit then
		return nil, "At most 64 custom curves can be saved"
	end

	local used: { [string]: boolean } = {}

	for _, record in model.records do
		used[record.name] = true
	end

	local n = 1
	while used["Curve " .. n] do
		n += 1
	end

	local id = Http:GenerateGUID(false)
	model.records[id] = { id = id, name = "Curve " .. n, data = data }
	table.insert(model.order, id)

	return id, nil
end

function Library.remove(model: Model, id: string): boolean
	local index = table.find(model.order, id)
	if not index then
		return false
	end

	table.remove(model.order, index)
	model.records[id] = nil
	return true
end

function Library.restore(model: Model)
	local order = Library.defaults().order
	for _, id in model.order do
		if model.records[id] then
			table.insert(order, id)
		end
	end

	model.order = order
end

return Library
