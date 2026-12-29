--!strict
local HttpService = game:GetService("HttpService")
local EncodingService = game:GetService("EncodingService")
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Chords = require(script.Parent.Parent.Shared.curves.CurveChords)
local GridStorage = require(script.Parent.DocumentGridStorage)

local Store = {}
Store.version = 5
local floatBuffer = buffer.create(4)
function Store.float32(value: number): number
	buffer.writef32(floatBuffer, 0, value)
	return buffer.readf32(floatBuffer, 0)
end

function Store.id(): string
	return HttpService:GenerateGUID(false)
end

function Store.import(
	points: { Types.NativePoint },
	definition: Types.PropertyDefinition,
	generateId: (() -> string)?
): Types.Document
	local id = generateId or Store.id
	local value, envelope = {}, {}

	for _, p in points do
		local key: Types.Key = {
			id = id(),
			t = p.t,
			value = p.value,
			interpolation = "Linear",
			tangent = "Auto",
			inSlope = 0,
			outSlope = 0,
		}
		table.insert(value, key)

		local e = table.clone(key)
		e.value = p.envelope
		table.insert(envelope, e)
	end

	for _, keys in { value, envelope } do
		local curve = { id = "import", domain = definition.domain, keys = keys }
		local directions = Chords.visible(curve)

		for i, key in keys do
			Chords.freeze(key, directions[i])

			-- Absent weights are the canonical unweighted form in the existing
			-- seven-field codec. Materializing 1/3 twice on every imported key
			-- exhausted the unchanged byte budget for dense ordinary curves.
			key.interpolation = "Cubic"
		end
	end

	return {
		schema = 2,
		id = id(),
		property = definition.id,
		source = {
			kind = "NativeEnvelope",
			channels = {
				value = { id = id(), domain = table.clone(definition.domain), keys = value },
				envelope = { id = id(), domain = table.clone(definition.domain), keys = envelope },
			},
		},
	}
end

function Store.samePoints(a: { Types.NativePoint }, b: { Types.NativePoint }): boolean
	if #a ~= #b then
		return false
	end

	for i, p in a do
		local q = b[i]
		if p.t ~= q.t or p.value ~= q.value or p.envelope ~= q.envelope then
			return false
		end
	end

	return true
end

function Store.native(points: { Types.NativePoint }): Types.NativeSnapshot
	local copied = {}

	for _, p in points do
		table.insert(
			copied,
			{ t = Store.float32(p.t), value = Store.float32(p.value), envelope = Store.float32(p.envelope) }
		)
	end

	return { backend = "NativeNumberSequence", points = copied }
end

function Store.sameNative(a: Types.NativeSnapshot, b: Types.NativeSnapshot): boolean
	if a.backend == "NativeColorSequence" and b.backend == a.backend then
		local x, y = a.colorPoints, b.colorPoints
		if not x or not y or #x ~= #y then
			return false
		end

		for i, p in x do
			local q = y[i]
			if p.t ~= q.t or p.r ~= q.r or p.g ~= q.g or p.b ~= q.b then
				return false
			end
		end

		return true
	end

	return a.backend == b.backend and Store.samePoints(a.points, b.points)
end

function Store.colorNative(points: { Types.ColorPoint }): Types.NativeSnapshot
	local copy = {}

	for _, p in points do
		table.insert(
			copy,
			{ t = Store.float32(p.t), r = Store.float32(p.r), g = Store.float32(p.g), b = Store.float32(p.b) }
		)
	end

	return { backend = "NativeColorSequence", points = {}, colorPoints = copy }
end

-- JSON is untrusted. Dynamic values are confined to this parser boundary.
function Store.validate(raw: any, definition: Types.PropertyDefinition): (Types.Document?, string?)
	if
		type(raw) ~= "table"
		or (raw.schema ~= 1 and raw.schema ~= 2)
		or type(raw.id) ~= "string"
		or #raw.id > 128
		or raw.property ~= definition.id
	then
		return nil, "Unknown or invalid document schema"
	end

	local source = raw.source

	if raw.pendingNative ~= nil and type(raw.pendingNative) ~= "boolean" then
		return nil, "Invalid native application state"
	end

	if
		raw.approvals ~= nil
		and (
			type(raw.approvals) ~= "table"
			or type(raw.approvals.envelope) ~= "boolean"
			or type(raw.approvals.steps) ~= "boolean"
		)
	then
		return nil, "Invalid approximation approvals"
	end

	if type(source) ~= "table" or type(source.channels) ~= "table" or type(source.kind) ~= "string" then
		return nil, "Invalid value source"
	end

	if (definition.valueType == "Color") ~= (source.kind == "ColorGradient") then
		return nil, "Source does not match the property value type"
	end

	if
		source.kind ~= "Constant"
		and source.kind ~= "Curve"
		and source.kind ~= "NativeEnvelope"
		and source.kind ~= "Channels"
		and source.kind ~= "ColorGradient"
	then
		return nil, "Unknown source semantics"
	end

	if
		source.kind == "Constant" and (type(source.constant) ~= "number" or not Curve.finite(source.constant))
	then
		return nil, "Invalid constant"
	end

	local count = 0

	for name, channel in source.channels do
		count += 1
		if
			count > 16
			or type(name) ~= "string"
			or type(channel) ~= "table"
			or type(channel.id) ~= "string"
			or #channel.id > 128
			or type(channel.keys) ~= "table"
			or type(channel.domain) ~= "table"
		then
			return nil, "Invalid channel"
		end

		local d = channel.domain
		if
			type(d.kind) ~= "string"
			or type(d.unit) ~= "string"
			or type(d.min) ~= "number"
			or type(d.max) ~= "number"
		then
			return nil, "Invalid domain"
		end

		if
			source.kind ~= "Channels"
			and (
				d.kind ~= definition.domain.kind
				or d.min ~= definition.domain.min
				or d.max ~= definition.domain.max
			)
		then
			return nil, "Channel domain does not match the property"
		end

		if
			source.kind ~= "Channels"
			and definition.valueType == "Scalar"
			and name ~= "value"
			and name ~= "envelope"
		then
			return nil, "Unsupported scalar channel"
		end

		for _, k in channel.keys do
			if
				type(k) ~= "table"
				or type(k.id) ~= "string"
				or #k.id > 128
				or type(k.t) ~= "number"
				or type(k.value) ~= "number"
				or type(k.interpolation) ~= "string"
				or type(k.tangent) ~= "string"
				or type(k.inSlope) ~= "number"
				or type(k.outSlope) ~= "number"
			then
				return nil, "Invalid key"
			end

			if
				(k.weighted ~= nil and type(k.weighted) ~= "boolean")
				or (k.inWeight ~= nil and type(k.inWeight) ~= "number")
				or (k.outWeight ~= nil and type(k.outWeight) ~= "number")
			then
				return nil, "Invalid tangent weights"
			end
		end

		local invalid = if source.kind ~= "ColorGradient"
			then Curve.validate(channel, definition.maxAuthorKeys)
			else nil
		if invalid then
			return nil, invalid
		end
	end

	if count == 0 and source.kind ~= "Constant" then
		return nil, "No channels"
	end

	local scalarKind = tostring(source.kind)
	if scalarKind == "ColorGradient" then
		local invalid = Gradient.validate(source, definition.maxAuthorKeys)
		if invalid then
			return nil, invalid
		end
	end

	if (scalarKind == "Curve" or scalarKind == "NativeEnvelope") and not source.channels.value then
		return nil, "Missing scalar value channel"
	end

	if scalarKind == "NativeEnvelope" then
		local v, e = source.channels.value, source.channels.envelope
		if not e or #v.keys ~= #e.keys then
			return nil, "Native Envelope requires a shared grid"
		end

		for i, k in v.keys do
			if k.id ~= e.keys[i].id or k.t ~= e.keys[i].t then
				return nil, "Mismatched Native Envelope grid"
			end
		end
	end

	return raw :: Types.Document, nil
end

function Store.encode(
	doc: Types.Document,
	snapshot: Types.NativeSnapshot,
	definition: Types.PropertyDefinition,
	checkOnly: boolean?
): (string?, string?)
	local valid, err = Store.validate(doc, definition)
	if not valid then
		return nil, err
	end

	-- Compact tuples keep 256 GUID-bearing keys per channel below the property
	-- byte budget. The in-memory authoring model remains explicit and typed.
	local channels = {}
	for name, curve in doc.source.channels do
		local keys: { { string | number } } = {}
		for _, k in curve.keys do
			local tuple: { string | number } =
				{ k.id, k.t, k.value, k.interpolation, k.tangent, k.inSlope, k.outSlope }

			if k.weighted or k.inWeight ~= nil or k.outWeight ~= nil then
				tuple[8] = if k.weighted then 1 else 0
				tuple[9] = k.inWeight or 1 / 3
				tuple[10] = k.outWeight or 1 / 3
			end

			table.insert(keys, tuple)
		end

		channels[name] = { id = curve.id, domain = curve.domain, keys = keys }
	end

	local packed = {
		schema = doc.schema,
		id = doc.id,
		property = doc.property,
		source = { kind = doc.source.kind, channels = channels, constant = doc.source.constant },
		approvals = doc.approvals,
		pendingNative = doc.pendingNative,
	}

	local version = if doc.source.kind == "ColorGradient" then 4 else 3
	if version == 3 then
		for _, curve in doc.source.channels do
			for _, key in curve.keys do
				if (key.inWeight or 1 / 3) > 1 or (key.outWeight or 1 / 3) > 1 then
					version = 5
				end
			end
		end
	end

	local ok, data = pcall(function()
		return HttpService:JSONEncode({
			version = version,
			encoding = "key-tuples-v2",
			document = packed,
			nativeSnapshot = snapshot,
		})
	end)

	if not ok then
		return nil, "Document serialization failed: " .. ErrorText.clean(data)
	end

	if #data > definition.maxDocumentBytes then
		return nil, "Property document exceeds 64 KiB"
	end

	if not checkOnly and #data > 512 then
		local compressed =
			EncodingService:CompressBuffer(buffer.fromstring(data), Enum.CompressionAlgorithm.Zstd, 1)
		local encoded = buffer.tostring(EncodingService:Base64Encode(compressed))
		local envelope =
			HttpService:JSONEncode({ version = version, encoding = "zstd-base64", payload = encoded })

		-- Dense documents can share their geometry across effect presets on disk.
		if #data >= 24 * 1024 then
			local grouped = GridStorage.encode(data, version)
			if grouped and #grouped < math.min(#data, #envelope) then
				return grouped, nil
			end
		end

		if #envelope < #data then
			return envelope, nil
		end
	end

	return data, nil
end

function Store.decode(
	text: string,
	definition: Types.PropertyDefinition
): (Types.Document?, Types.NativeSnapshot?, string?)
	if #text > definition.maxDocumentBytes then
		return nil, nil, "Property document exceeds 64 KiB"
	end

	local ok, data: any = pcall(function()
		return HttpService:JSONDecode(text)
	end)
	if not ok or type(data) ~= "table" then
		return nil, nil, "Corrupted authoring metadata"
	end

	if
		data.version ~= 1
		and data.version ~= 2
		and data.version ~= 3
		and data.version ~= 4
		and data.version ~= Store.version
	then
		return nil, nil, "Unknown metadata version; original preserved"
	end

	if data.encoding == "zstd-base64" or data.encoding == GridStorage.name then
		local decompressed, raw = pcall(function()
			assert(
				(data.version == 2 or data.version == 3 or data.version == 4 or data.version == 5)
					and type(data.payload) == "string",
				"Invalid compressed envelope"
			)

			if data.encoding == GridStorage.name then
				return HttpService:JSONDecode(GridStorage.decode(data, definition.maxDocumentBytes))
			end

			local compressed = EncodingService:Base64Decode(buffer.fromstring(data.payload))
			local size = EncodingService:GetDecompressedBufferSize(compressed, Enum.CompressionAlgorithm.Zstd)
			assert(size and size <= definition.maxDocumentBytes, "Uncompressed document exceeds 64 KiB")

			local decoded =
				buffer.tostring(EncodingService:DecompressBuffer(compressed, Enum.CompressionAlgorithm.Zstd))

			return HttpService:JSONDecode(decoded)
		end)

		if not decompressed or type(raw) ~= "table" or raw.version ~= data.version then
			return nil, nil, "Corrupted compressed authoring metadata"
		end

		data = raw
	end

	if data.encoding ~= nil and data.encoding ~= "key-tuples-v1" and data.encoding ~= "key-tuples-v2" then
		return nil, nil, "Unknown document encoding; original preserved"
	end

	if data.encoding == "key-tuples-v1" or data.encoding == "key-tuples-v2" then
		local raw = data.document
		if type(raw) ~= "table" or type(raw.source) ~= "table" or type(raw.source.channels) ~= "table" then
			return nil, nil, "Invalid packed document"
		end

		for _, curve in raw.source.channels do
			if type(curve) ~= "table" or type(curve.keys) ~= "table" then
				return nil, nil, "Invalid packed channel"
			end

			local keys = {}
			for _, tuple in curve.keys do
				if type(tuple) ~= "table" or (#tuple ~= 7 and #tuple ~= 10) then
					return nil, nil, "Invalid packed key"
				end

				if #tuple == 10 and tuple[8] ~= 0 and tuple[8] ~= 1 then
					return nil, nil, "Invalid packed tangent flag"
				end

				table.insert(keys, {
					id = tuple[1],
					t = tuple[2],
					value = tuple[3],
					interpolation = tuple[4],
					tangent = tuple[5],
					inSlope = tuple[6],
					outSlope = tuple[7],
					weighted = if #tuple == 10 then tuple[8] == 1 else nil,
					inWeight = tuple[9],
					outWeight = tuple[10],
				})
			end

			curve.keys = keys
		end
	end

	local doc, err = Store.validate(data.document, definition)
	if not doc then
		return nil, nil, err
	end

	doc.schema = 2
	local snapshot = data.nativeSnapshot
	if type(snapshot) ~= "table" then
		return nil, nil, "Invalid native snapshot"
	end

	if definition.valueType == "Color" and snapshot.backend ~= "NativeColorSequence" then
		return nil, nil, "Native snapshot does not match the property"
	end

	if snapshot.backend == "NativeColorSequence" then
		local points = snapshot.colorPoints
		if type(points) ~= "table" or #points < 2 or #points > 20 then
			return nil, nil, "Invalid color snapshot"
		end

		local previous = -1

		for _, p in points do
			if type(p) ~= "table" then
				return nil, nil, "Invalid color snapshot point"
			end

			for _, name in { "t", "r", "g", "b" } do
				if type(p[name]) ~= "number" or not Curve.finite(p[name]) or p[name] < 0 or p[name] > 1 then
					return nil, nil, "Invalid color snapshot component"
				end
			end

			if p.t < previous then
				return nil, nil, "Unordered color snapshot"
			end

			previous = p.t
		end

		if points[1].t ~= 0 or points[#points].t ~= 1 or doc.source.kind ~= "ColorGradient" then
			return nil, nil, "Invalid color snapshot boundaries"
		end

		return doc, Store.colorNative(points), nil
	end

	if snapshot.backend ~= nil then
		if snapshot.backend ~= "NativeNumberSequence" then
			return nil, nil, "Unsupported native snapshot"
		end

		if type(snapshot.data) == "string" then
			local parsed, tuples = pcall(function()
				return HttpService:JSONDecode(snapshot.data)
			end)
			if not parsed or type(tuples) ~= "table" then
				return nil, nil, "Invalid legacy native snapshot"
			end

			local points = {}

			for _, tuple in tuples do
				if type(tuple) ~= "table" or #tuple ~= 3 then
					return nil, nil, "Invalid native tuple"
				end

				table.insert(points, { t = tuple[1], value = tuple[2], envelope = tuple[3] })
			end

			snapshot = points
		else
			snapshot = snapshot.points
		end
	end

	-- Upgrade the initial expanded v1 snapshot without overwriting the source.
	if type(snapshot) ~= "table" or #snapshot < 2 or #snapshot > 20 then
		return nil, nil, "Invalid legacy native snapshot"
	end

	for _, p in snapshot do
		if
			type(p) ~= "table"
			or type(p.t) ~= "number"
			or type(p.value) ~= "number"
			or type(p.envelope) ~= "number"
			or not Curve.finite(p.t)
			or not Curve.finite(p.value)
			or not Curve.finite(p.envelope)
			or not Curve.finite(Store.float32(p.t))
			or not Curve.finite(Store.float32(p.value))
			or not Curve.finite(Store.float32(p.envelope))
		then
			return nil, nil, "Invalid native snapshot"
		end
	end

	local native = Store.native(snapshot)
	local previous = -1

	for _, point in native.points do
		if point.t < 0 or point.t > 1 or point.t < previous or point.envelope < 0 then
			return nil, nil, "Invalid native snapshot point"
		end

		previous = point.t
	end

	if native.points[1].t ~= 0 or native.points[#native.points].t ~= 1 then
		return nil, nil, "Invalid native snapshot boundaries"
	end

	return doc, native, nil
end

-- A Properties edit supersedes the saved display shape. A valid saved
-- document still belongs to its author and must be guarded during writes.
function Store.effectiveAuthoring(
	text: string,
	definition: Types.PropertyDefinition,
	current: Types.NativeSnapshot,
	keepAuthored: (() -> boolean?)?
): (Types.Document?, string?)
	local document, original, problem = Store.decode(text, definition)
	if not document or not original then
		return nil, problem or "Unreadable document; original preserved"
	end

	local keep = if keepAuthored then keepAuthored() else nil
	if keep == nil then
		keep = Store.sameNative(original, current)
	end

	return if keep then document else nil, nil
end

return Store
