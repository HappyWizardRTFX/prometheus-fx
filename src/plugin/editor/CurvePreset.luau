--!strict
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)
local Http = game:GetService("HttpService")
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Store = require(script.Parent.Parent.studio.DocumentStore)
local Constraint = require(script.Parent.EnvelopeConstraint)
local Grid = require(script.Parent.CurveGrid)
local Safe = require(script.Parent.Parent.studio.SafePayload)

local Preset = {}

export type Data = { version: number, keys: { { any } }, mirrorMin: number, mirrorMax: number }

local domain = { kind = "ParticleAge01", min = 0, max = 1, unit = "normalized particle age" }
function Preset.curve(raw: any): (Types.ScalarCurve?, string?)
	if
		not Safe.fields(raw, { version = true, keys = true, mirrorMin = true, mirrorMax = true })
		or raw.version ~= 1
		or not Safe.array(raw.keys, 256)
		or type(raw.mirrorMin) ~= "number"
		or type(raw.mirrorMax) ~= "number"
		or not Curve.finite(raw.mirrorMin)
		or not Curve.finite(raw.mirrorMax)
		or raw.mirrorMin > raw.mirrorMax
		or not Curve.finite(raw.mirrorMax - raw.mirrorMin)
		or #raw.keys < 1
		or #raw.keys > 256
	then
		return nil, "Unsupported saved curve; original preserved"
	end

	local keys: { Types.Key } = {}
	for i, tuple in raw.keys do
		if
			not Safe.array(tuple, 9)
			or #tuple ~= 9
			or type(tuple[1]) ~= "number"
			or type(tuple[2]) ~= "number"
			or type(tuple[3]) ~= "string"
			or type(tuple[4]) ~= "string"
			or type(tuple[5]) ~= "number"
			or type(tuple[6]) ~= "number"
			or type(tuple[7]) ~= "boolean"
			or type(tuple[8]) ~= "number"
			or type(tuple[9]) ~= "number"
		then
			return nil, "Invalid saved curve key; original preserved"
		end

		table.insert(
			keys,
			{
				id = tostring(i),
				t = tuple[1],
				value = tuple[2],
				interpolation = tuple[3],
				tangent = tuple[4],
				inSlope = tuple[5],
				outSlope = tuple[6],
				weighted = tuple[7],
				inWeight = tuple[8],
				outWeight = tuple[9],
			} :: Types.Key
		)
	end

	local curve = { id = "saved", domain = table.clone(domain), keys = keys }
	local invalid = Curve.validate(curve, 256)
	return if invalid then nil else curve, invalid
end

function Preset.capture(doc: Types.Document, definition: Types.PropertyDefinition): (Data?, string?)
	local checked, problem = Store.validate(doc, definition)
	local original = doc.source.channels.value
	if not checked or definition.valueType ~= "Scalar" or not original then
		return nil, problem or "Open an editable numeric curve first"
	end

	local curve, span = Curve.copy(original), definition.domain.max - definition.domain.min
	local keys: { { any } } = {}
	for _, key in curve.keys do
		key.t = (key.t - definition.domain.min) / span
		key.inSlope, key.outSlope = key.inSlope * span, key.outSlope * span
		local tuple: { any } = {
			key.t,
			key.value,
			key.interpolation,
			key.tangent,
			key.inSlope,
			key.outSlope,
			key.weighted == true,
			key.inWeight or 1 / 3,
			key.outWeight or 1 / 3,
		}
		table.insert(keys, tuple)
	end

	curve.domain = table.clone(domain)
	local lo, hi = Curve.range(curve, 0, 1)
	if not Curve.finite(lo) or not Curve.finite(hi) or not Curve.finite(hi - lo) then
		return nil, "Cannot determine finite saved curve bounds"
	end

	local mirrorMin, mirrorMax = lo, hi

	if lo >= 0 and hi <= 1 then
		mirrorMin, mirrorMax = 0, 1
	elseif lo == hi then
		mirrorMin, mirrorMax = math.min(0, lo), math.max(0, hi)
	end

	local data = { version = 1, keys = keys, mirrorMin = mirrorMin, mirrorMax = mirrorMax }
	if #Http:JSONEncode(data) > definition.maxDocumentBytes then
		return nil, "Saved curve exceeds 64 KiB"
	end

	local valid, invalid = Preset.curve(data)
	return if valid then data else nil, invalid
end

function Preset.canonical(data: Data): string
	-- Array order is fixed. Names, generated IDs and display samples do not participate.
	local fields: { any } = { data.version, data.keys, data.mirrorMin, data.mirrorMax }
	return Http:JSONEncode(fields)
end

function Preset.mirror(data: Data): Data
	local result: Data =
		{ version = data.version, keys = {}, mirrorMin = data.mirrorMin, mirrorMax = data.mirrorMax }

	for _, tuple in data.keys do
		local key = table.clone(tuple)
		key[2], key[5], key[6] = data.mirrorMin + (data.mirrorMax - key[2]), -key[5], -key[6]
		table.insert(result.keys, key)
	end

	return result
end

function Preset.apply(
	data: Data,
	definition: Types.PropertyDefinition,
	source: Types.ValueSource?,
	preserveEnvelope: boolean?,
	mirrored: boolean?
): (Types.Document?, string?, boolean?)
	local value, problem = Preset.curve(data)
	if not value or definition.valueType ~= "Scalar" then
		return nil, problem or "Numeric curves only"
	end

	if mirrored then
		local reflected, invalid = Preset.curve(Preset.mirror(data))
		if not reflected then
			return nil, invalid
		end

		value = reflected
	end

	local lo, hi = Curve.range(value, 0, 1)
	if not Curve.finite(lo) or not Curve.finite(hi) then
		return nil, "Cannot determine finite curve bounds"
	end

	local normalized = lo < (ValueRange.minimum(definition) or -math.huge)
		or hi > (ValueRange.maximum(definition) or math.huge)
	if normalized then
		local span = hi - lo
		if not Curve.finite(span) then
			return nil, "Curve range exceeds the numeric format"
		end

		if span == 0 then
			for _, key in value.keys do
				key.value = math.clamp(
					lo,
					ValueRange.minimum(definition) or -math.huge,
					ValueRange.maximum(definition) or math.huge
				)
				key.inSlope, key.outSlope = 0, 0
			end
		else
			if
				(ValueRange.minimum(definition) or -math.huge) > 0
				or (ValueRange.maximum(definition) or math.huge) < 1
			then
				return nil, "The standard curve range is unavailable for this property"
			end

			for _, key in value.keys do
				key.value, key.inSlope, key.outSlope =
					(key.value - lo) / span, key.inSlope / span, key.outSlope / span
			end
		end
	end

	local d = definition.domain
	local timeSpan = d.max - d.min
	value.domain, value.id = table.clone(d), Store.id()
	for _, key in value.keys do
		key.id, key.t = Store.id(), d.min + key.t * timeSpan
		key.inSlope, key.outSlope = key.inSlope / timeSpan, key.outSlope / timeSpan
	end

	local envelope = Curve.copy(value)
	envelope.id = Store.id()
	for _, key in envelope.keys do
		key.value, key.inSlope, key.outSlope = 0, 0, 0
	end

	if preserveEnvelope and source and source.channels.envelope then
		local original = source.channels.envelope
		local times, ids, seen = {}, {}, {}

		for _, curve in { value, original } do
			for _, key in curve.keys do
				if not seen[key.t] then
					seen[key.t] = true
					table.insert(times, key.t)
				end
			end
		end

		table.sort(times)

		if #times > definition.maxAuthorKeys then
			return nil, "Preserving Envelope would exceed 256 author keys"
		end

		for _ in times do
			table.insert(ids, Store.id())
		end

		local refined, invalid = Grid.refine(value, times, ids)
		local band, bandError = Grid.refine(original, times, ids)
		if not refined or invalid or not band or bandError then
			return nil, invalid or bandError
		end

		value, envelope = refined, band
	end

	local doc: Types.Document = {
		schema = 2,
		id = Store.id(),
		property = definition.id,
		source = { kind = "NativeEnvelope", channels = { value = value, envelope = envelope } },
	}
	local valid, invalid = Store.validate(doc, definition)

	if not valid then
		return nil, invalid
	end

	local proof = Constraint.certify(doc.source, definition)
	if proof.status == "Unproven" then
		return nil, proof.message or "Cannot certify curve bounds"
	end

	if proof.status ~= "Valid" then
		if
			not Constraint.repairEnvelope(envelope)
			or Constraint.certify(doc.source, definition).status ~= "Valid"
		then
			return nil, "Cannot certify the preserved Envelope."
		end
	end

	local encoded, encodingError =
		Store.encode(doc, { backend = "NativeNumberSequence", points = {} }, definition, true)
	if not encoded then
		return nil, encodingError
	end

	return doc, nil, normalized
end

return Preset
