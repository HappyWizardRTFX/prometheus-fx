--!strict
local Assets = game:GetService("AssetService")
local Encoding = game:GetService("EncodingService")
local Flipbook = require(script.Parent.FlipbookProperties)
local Settings = require(script.Parent.SettingsRead)

local Gallery = {
	key = "PFX_TextureGallery_v1",
	maximumEntries = 16,
	maximumBytes = 64 * 1024 * 1024,
	maximumSavedBytes = 2 * 1024 * 1024,
}

local algorithm = Enum.CompressionAlgorithm.Zstd
local maximumAxis, legacyImageBytes = 1024, 6 * 1024 * 1024
local storageError = "Studio could not save the From Disk gallery. Try again."

type StoredFlipbook = {
	layout: string?,
	columns: number?,
	rows: number?,
	speed: number?,
	minimumRate: number?,
	maximumRate: number?,
	preserveFramerate: boolean?,
}

export type SavedMetadata = {
	createdAssetId: number?,
	assetId: number?,
	flipbook: StoredFlipbook?,
}

export type Record = SavedMetadata & {
	id: string,
	name: string,
	bytes: number,
	width: number,
	height: number,
	pixels: string,
}

export type Store = {
	read: () -> ({ Record }?, boolean),
	update: (({ Record }) -> (boolean, string?), () -> boolean) -> (boolean, string?),
	quarantine: (Record) -> (),
}

local function numberIn(value: any, low: number, high: number): boolean
	return type(value) == "number" and value >= low and value <= high
end

local function integerIn(value: any, high: number): boolean
	return numberIn(value, 1, high) and value % 1 == 0
end

local function assetId(value: any): number?
	return if integerIn(value, 9007199254740991) then value else nil
end

local function valid(record: any): boolean
	return type(record) == "table"
		and type(record.id) == "string"
		and #record.id > 0
		and #record.id <= 64
		and type(record.name) == "string"
		and #record.name <= 2048
		and integerIn(record.bytes, Gallery.maximumBytes)
		and integerIn(record.width, maximumAxis)
		and integerIn(record.height, maximumAxis)
		and type(record.pixels) == "string"
		and #record.pixels > 0
		and #record.pixels <= legacyImageBytes
end

local function records(raw: any, rejected: { [string]: string }): ({ Record }?, boolean)
	if raw == nil then
		return {}, false
	end

	if type(raw) ~= "table" or raw.version ~= 1 or type(raw.entries) ~= "table" then
		return nil, false
	end

	local ids = {}
	local ordered: { Record } = {}

	for index = 1, Gallery.maximumEntries do
		local record = raw.entries[index] or raw.entries[tostring(index)]
		if valid(record) and not ids[record.id] then
			ids[record.id] = true
			local rejectedDigest = rejected[record.id]
			if
				not rejectedDigest
				or Encoding:ComputeStringHash(record.pixels, Enum.HashAlgorithm.Sha256) ~= rejectedDigest
			then
				table.insert(ordered, record)
			end
		end
	end

	local count = 0

	for _ in raw.entries do
		count += 1
	end

	return ordered, count ~= #ordered
end

local function totals(entries: { Record }): (number, number)
	local original, encoded = 0, 0

	for _, entry in entries do
		original += entry.bytes
		encoded += #entry.pixels
	end

	return original, encoded
end

function Gallery.canSave(entries: { Record }, record: Record): boolean
	local original, encoded = totals(entries)
	return #entries < Gallery.maximumEntries
		and original + record.bytes <= Gallery.maximumBytes
		and encoded + #record.pixels <= Gallery.maximumSavedBytes
end

function Gallery.new(pluginInstance: Plugin): Store
	local rejected: { [string]: string } = {}
	local writing = false

	-- The engine returns settings values as detached tables. Avoid JSON copying every pixel string.
	local function unchanged(value: any): any
		return value
	end

	local function read(): ({ Record }?, boolean)
		local available, raw = Settings.get(pluginInstance, Gallery.key, false, unchanged)
		if not available then
			return nil, false
		end

		return records(raw, rejected)
	end

	local function save(edit: ({ Record }) -> (boolean, string?), current: () -> boolean): (boolean, string?)
		local previous = read()
		if not previous or not current() then
			return false, storageError
		end

		local entries = table.clone(previous)
		local ok, issue = edit(entries)
		if not ok then
			return false, issue
		end

		if #entries > Gallery.maximumEntries or not current() then
			return false, storageError
		end

		for _, entry in entries do
			if not valid(entry) then
				return false, storageError
			end
		end

		if Settings.equal(previous, entries) then
			return true, nil
		end

		local original, encoded = totals(entries)
		local priorOriginal, priorEncoded = totals(previous)

		-- Legacy galleries can update metadata or shrink without growing their payload.
		if
			(encoded > Gallery.maximumSavedBytes and encoded > priorEncoded)
			or (original > Gallery.maximumBytes and original > priorOriginal)
		then
			return false, "From Disk saved limit reached."
		end

		local written = pcall(pluginInstance.SetSetting, pluginInstance, Gallery.key, {
			version = 1,
			entries = entries,
		})
		local stored = if written then read() else nil
		local confirmed = stored ~= nil and Settings.equal(stored, entries)

		return confirmed, if confirmed then nil else storageError
	end

	return {
		read = read,

		quarantine = function(record)
			rejected[record.id] = Encoding:ComputeStringHash(record.pixels, Enum.HashAlgorithm.Sha256)
		end,

		update = function(edit, current)
			if writing then
				return false, storageError
			end

			writing = true
			local ok, saved, issue = pcall(save, edit, current)
			writing = false

			return ok and saved == true, if ok then issue else storageError
		end,
	}
end

function Gallery.capture(id: string, name: string, bytes: number, image: EditableImage): Record?
	local size = image.Size
	if not integerIn(size.X, maximumAxis) or not integerIn(size.Y, maximumAxis) then
		return nil
	end

	local rgba = image:ReadPixelsBuffer(Vector2.zero, size)
	local packed = Encoding:CompressBuffer(rgba, algorithm)
	if math.ceil(buffer.len(packed) / 3) * 4 > Gallery.maximumSavedBytes then
		return nil
	end

	local record: Record = {
		id = id,
		name = name,
		bytes = bytes,
		width = size.X,
		height = size.Y,
		pixels = buffer.tostring(Encoding:Base64Encode(packed)),
	}

	return if valid(record) then record else nil
end

function Gallery.open(record: Record): (EditableImage?, boolean)
	local size = Vector2.new(record.width, record.height)
	local ok, rgba = pcall(function()
		local packed = Encoding:Base64Decode(buffer.fromstring(record.pixels))
		local expected = size.X * size.Y * 4
		assert(Encoding:GetDecompressedBufferSize(packed, algorithm) == expected, "Invalid image size")

		local pixels = Encoding:DecompressBuffer(packed, algorithm)
		assert(buffer.len(pixels) == expected, "Invalid pixel data")
		return pixels
	end)

	if not ok then
		return nil, true
	end

	local image: EditableImage? = nil
	local opened = pcall(function()
		local created =
			assert(Assets:CreateEditableImage({ Size = size }), "Studio could not allocate an image")
		image = created
		created:WritePixelsBuffer(Vector2.zero, size, rgba)
	end)

	if not opened and image then
		image:Destroy()
	end

	return if opened then image else nil, false
end

function Gallery.savedMetadata(record: Record): SavedMetadata
	return { createdAssetId = record.createdAssetId, assetId = record.assetId, flipbook = record.flipbook }
end

function Gallery.withMetadata(
	record: Record,
	created: number?,
	uploaded: number?,
	patch: Flipbook.Patch?
): Record
	local nextRecord = table.clone(record)
	nextRecord.createdAssetId, nextRecord.assetId = created, uploaded
	nextRecord.flipbook = if patch
		then {
			layout = if patch.layout then patch.layout.Name else nil,
			columns = patch.columns,
			rows = patch.rows,
			speed = patch.speed,
			minimumRate = if patch.framerate then patch.framerate.Min else nil,
			maximumRate = if patch.framerate then patch.framerate.Max else nil,
			preserveFramerate = patch.preserveFramerate,
		}
		else nil

	return nextRecord
end

function Gallery.metadata(record: Record): (number?, number?, Flipbook.Patch?)
	local stored = record.flipbook
	local patch: Flipbook.Patch? = nil

	if type(stored) == "table" then
		local layout

		for _, value in Enum.ParticleFlipbookLayout:GetEnumItems() do
			if value.Name == stored.layout then
				layout = value
				break
			end
		end

		local low, high = stored.minimumRate, stored.maximumRate
		patch = {
			layout = layout,
			columns = if integerIn(stored.columns, Flipbook.maximumAxis) then stored.columns else nil,
			rows = if integerIn(stored.rows, Flipbook.maximumAxis) then stored.rows else nil,
			speed = if numberIn(stored.speed, 0, 3.4028234e38) then stored.speed else nil,
			framerate = if low
					and high
					and numberIn(low, 0, 3.4028234e38)
					and numberIn(high, low, 3.4028234e38)
				then NumberRange.new(low, high)
				else nil,
			preserveFramerate = stored.preserveFramerate == true,
		}
	end

	return assetId(record.createdAssetId), assetId(record.assetId), patch
end

return Gallery
