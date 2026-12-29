--!strict
-- Plugin settings copy/serialize the resident settings collection per call.
-- Keep one atomic, compressed physical envelope; logical record wires and all
-- unknown extensions are retained byte for byte. No executable serialization.
local Http = game:GetService("HttpService")
local Encoding = game:GetService("EncodingService")
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)

local Safe, Read = require(script.Parent.SafePayload), require(script.Parent.SettingsRead)

local Codec = require(script.Parent.ValueCodec)
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Transport = require(script.Parent.SettingsTransport)

local Storage = { maximumBytes = 128 * 1024 * 1024 }
Storage.__index = Storage

export type Storage = typeof(setmetatable(
	{} :: { plugin: Plugin, lastPhysical: any, lastLogical: any, readIssue: string?, closed: boolean },
	Storage
))

local function unpackEnvelope(physical: any): any
	if type(physical) ~= "table" or physical.storage == nil or type(physical.records) == "table" then
		return physical
	end

	assert(
		type(physical.storage) ~= "number" or physical.storage <= 1,
		"Effect preset storage uses a newer version; original preserved"
	)

	assert(
		Safe.fields(physical, { storage = true, encoding = true, payload = true, bytes = true })
			and physical.storage == 1
			and (physical.encoding == "zstd-base64" or physical.encoding == "zstd-base64-transport-v1")
			and type(physical.payload) == "string"
			and #physical.payload <= math.ceil(Storage.maximumBytes / 3) * 4
			and type(physical.bytes) == "number"
			and physical.bytes % 1 == 0
			and physical.bytes >= 0
			and physical.bytes <= Storage.maximumBytes,
		"Effect preset storage is damaged; original preserved"
	)

	local compressed = Encoding:Base64Decode(buffer.fromstring(physical.payload))
	local size = Encoding:GetDecompressedBufferSize(compressed, Enum.CompressionAlgorithm.Zstd)
	assert(
		size and size <= Storage.maximumBytes * 2 and size <= physical.bytes * 2 + 10,
		"Invalid effect preset decompressed size; original preserved"
	)

	local decoded = Encoding:DecompressBuffer(compressed, Enum.CompressionAlgorithm.Zstd)
	assert(buffer.len(decoded) == size, "Effect preset size changed during decompression")

	local json = if physical.encoding == "zstd-base64"
		then buffer.tostring(decoded)
		else Transport.decode(decoded, physical.bytes)
	assert(#json == physical.bytes, "Effect preset restored size mismatch")

	return Http:JSONDecode(json)
end

local function pack(logical: any): any
	local json = Http:JSONEncode(logical)
	assert(#json <= Storage.maximumBytes, "Effect preset library exceeds the 128 MiB decoded storage limit")
	local compressed = Encoding:CompressBuffer(Transport.encode(json), Enum.CompressionAlgorithm.Zstd, 3)
	local payload = buffer.tostring(Encoding:Base64Encode(compressed))
	assert(
		#payload <= math.ceil(Storage.maximumBytes / 3) * 4,
		"Effect preset encoded library exceeds its storage limit"
	)

	return {
		storage = 1,
		encoding = "zstd-base64-transport-v1",
		bytes = #json,
		payload = payload,
	}
end

function Storage.new(plugin: Plugin): Storage
	return setmetatable({ plugin = plugin, lastPhysical = nil, lastLogical = nil, closed = false }, Storage)
end

function Storage.GetSetting(self: Storage, key: string): any
	assert(
		not self.closed and key == Identity.presets.key,
		"Effect preset storage is closed or key is unsupported"
	)

	self.readIssue = nil
	local physical = self.plugin:GetSetting(key)
	assert(not self.closed, "Effect preset storage is closed")

	if
		self.lastPhysical ~= nil
		and self.lastLogical ~= nil
		and type(physical) == "table"
		and physical.storage == 1
		and Read.equal(physical, self.lastPhysical)
	then
		return Read.copy(self.lastLogical)
	end

	local ok, logical = pcall(unpackEnvelope, physical)
	if not ok then
		local issue = ErrorText.clean(logical)
		self.readIssue = issue
		error(issue, 0)
	end

	-- Keep the physical and logical snapshots separate from the caller's editable records.
	self.lastPhysical = if logical == physical then Read.copy(physical) else table.clone(physical)
	self.lastLogical = Read.copy(logical)
	return logical
end

function Storage.SetSetting(
	self: Storage,
	key: string,
	desired: any,
	guard: (() -> boolean)?,
	publicationState: (() -> any)?
)
	assert(
		not self.closed and key == Identity.presets.key,
		"Effect preset storage is closed or key is unsupported"
	)

	assert(type(desired) == "table" and type(desired.records) == "table", "Invalid logical effect library")
	assert(not guard or guard(), "Preset operation context changed before encoding")
	local before = self.lastPhysical
	local observed = self.plugin:GetSetting(key)

	assert(not self.closed, "Effect preset storage is closed")
	assert(Read.equal(observed, before), "Effect presets changed before publishing; reload and retry")
	local physical = pack(desired)

	-- The authored reader can reenter. Sample native state on both sides of
	-- that capture and the last settings read, without invoking the reader.
	for attempt = 1, 2 do
		local localBefore = if publicationState then publicationState() else true
		assert(localBefore, "Preset operation context changed before capture")
		assert(not guard or guard(), "Preset operation context changed before storage write")

		assert(
			Read.equal(self.plugin:GetSetting(key), before),
			"Effect presets changed before the storage write; reload and retry"
		)

		local localAfter = if publicationState then publicationState() else true
		assert(localAfter, "Preset operation context changed during settings read")
		assert(not self.closed, "Effect preset storage is closed")

		if Codec.nativeEqual(localBefore, localAfter) then
			self.plugin:SetSetting(key, physical)
			break
		end

		-- A preview transition may have touched only temporary properties.
		-- Revalidate authored values and the library once before accepting it.
		assert(attempt == 1, "Preset source kept changing during the settings read; retry")
	end

	assert(Read.equal(self.plugin:GetSetting(key), physical), "Effect preset write was not confirmed")
	assert(not self.closed, "Effect preset storage is closed")
	self.lastPhysical, self.lastLogical = table.clone(physical), Read.copy(desired)
end

function Storage.close(self: Storage)
	self.closed, self.lastPhysical, self.lastLogical, self.readIssue = true, nil, nil, nil
end

return Storage
