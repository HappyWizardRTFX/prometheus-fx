--!strict
local Types = require(script.Parent.Parent.Types)
local Curve = require(script.Parent.ScalarCurve)

local ValueSource = {}

local function equal(a: any, b: any, ignoreIds: boolean?): boolean
	if rawequal(a, b) then
		return true
	end

	if type(a) ~= type(b) then
		return false
	end

	if type(a) ~= "table" then
		return a == b
	end

	for key, value in a do
		if ignoreIds and key == "id" then
			continue
		end

		local other = b[key]
		if not rawequal(value, other) and not equal(value, other, ignoreIds) then
			return false
		end
	end

	for key in b do
		if a[key] == nil and not (ignoreIds and key == "id") then
			return false
		end
	end

	return true
end

function ValueSource.same(a: Types.ValueSource, b: Types.ValueSource): boolean
	return equal(a, b)
end

function ValueSource.sameShape(a: Types.ValueSource, b: Types.ValueSource): boolean
	return equal(a, b, true)
end

-- Called only on a mutation candidate. Opening/rendering a curve must not
-- create metadata; the operation snapshot owns removal on cancellation.
function ValueSource.ensureEnvelope(source: Types.ValueSource, generateId: () -> string): Types.ScalarCurve?
	if source.channels.envelope then
		return source.channels.envelope
	end

	local value = source.channels.value
	if not value then
		return nil
	end

	local envelope = Curve.copy(value)
	envelope.id = generateId()
	for _, key in envelope.keys do
		key.value, key.inSlope, key.outSlope = 0, 0, 0
	end

	source.channels.envelope = envelope
	source.kind = "NativeEnvelope"
	return envelope
end

function ValueSource.copy(source: Types.ValueSource): Types.ValueSource
	local channels = {}
	for name, curve in source.channels do
		channels[name] = Curve.copy(curve)
	end

	return { kind = source.kind, channels = channels, constant = source.constant }
end

function ValueSource.evaluate(source: Types.ValueSource, t: number): { [string]: number }
	if source.kind == "Constant" then
		return { value = source.constant or 0 }
	end

	local result = {}

	for name, curve in source.channels do
		result[name] = Curve.evaluate(curve, t)
	end

	return result
end

function ValueSource.copyDocument(doc: Types.Document): Types.Document
	return {
		schema = doc.schema,
		id = doc.id,
		property = doc.property,
		source = ValueSource.copy(doc.source),
		approvals = if doc.approvals then table.clone(doc.approvals) else nil,
		pendingNative = doc.pendingNative,
	}
end

return ValueSource
