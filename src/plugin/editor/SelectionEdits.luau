--!strict
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Shared.Types)
local Arithmetic = require(script.Parent.Arithmetic)
local Movement = require(script.Parent.KeyMovement)

local Edits = {}

export type Values = { [string]: { t: number?, value: number? } }

local invalidEnvelope = "Envelope exceeds the property range. Reduce Envelope before editing Value."
function Edits.valueRange(
	definition: Types.PropertyDefinition,
	center: number,
	envelope: number,
	channel: string
): (number?, number?, string?)
	if channel == "envelope" then
		return 0,
			math.max(
				0,
				math.min(
					center - (ValueRange.minimum(definition) or -math.huge),
					(ValueRange.maximum(definition) or math.huge) - center
				)
			),
			nil
	end

	local low, high =
		(ValueRange.minimum(definition) or -math.huge) + envelope,
		(ValueRange.maximum(definition) or math.huge) - envelope
	if low > high then
		return nil, nil, invalidEnvelope
	end

	return low, high, nil
end

function Edits.deltaBounds(
	doc: Types.Document,
	definition: Types.PropertyDefinition,
	ids: { [string]: boolean },
	channel: string,
	allowOutliers: boolean?
): (number?, number?, string?)
	local valueChannel = channel == "value"
	local center, curve, envelope =
		doc.source.channels.value, doc.source.channels[channel], doc.source.channels.envelope
	if not center or (not curve and channel ~= "envelope") then
		return nil, nil, "Missing scalar channel."
	end

	local low, high = -math.huge, math.huge

	for i, key in center.keys do
		if ids[key.id] then
			local spread = if envelope then envelope.keys[i].value else 0

			if allowOutliers and valueChannel then
				local propertyLow, propertyHigh = ValueRange.limits(definition)
				local _, projected = ValueRange.clamp(key.value, spread, propertyLow, propertyHigh)
				spread = projected
			end

			local a, b, err = Edits.valueRange(definition, key.value, spread, channel)
			if a == nil or b == nil then
				return nil, nil, err
			end

			local previous = if curve then curve.keys[i].value else 0
			local lower, upper = a - previous, b - previous

			if allowOutliers then
				lower, upper = math.min(0, lower), math.max(0, upper)
			end

			low, high = math.max(low, lower), math.min(high, upper)
		end
	end

	if low > high then
		return nil, nil, "Selected keys have no common change within the property range."
	end

	return low, high, nil
end

function Edits.edgeBounds(
	doc: Types.Document,
	ids: { [string]: boolean },
	channel: string,
	bottom: number,
	top: number
): (number, number)
	local value, envelope = doc.source.channels.value, doc.source.channels.envelope
	local low, high = -math.huge, math.huge

	if not value then
		return low, high
	end

	for i, key in value.keys do
		if not ids[key.id] then
			continue
		end

		if channel == "envelope" then
			local amount = if envelope then envelope.keys[i].value else 0
			low = math.max(low, -amount)
			high = math.min(high, math.max(0, math.min(key.value - bottom, top - key.value) - amount))
		else
			-- Existing off-screen data may return inward without jumping to an edge.
			low = math.max(low, math.min(0, bottom - key.value))
			high = math.min(high, math.max(0, top - key.value))
		end
	end

	return low, high
end

function Edits.ids(selection: { [string]: boolean }, active: string?): { [string]: boolean }
	return if next(selection) then table.clone(selection) else if active then { [active] = true } else {}
end

function Edits.same(a: { [string]: boolean }, b: { [string]: boolean }): boolean
	for id, selected in a do
		if selected ~= b[id] then
			return false
		end
	end

	for id, selected in b do
		if selected ~= a[id] then
			return false
		end
	end

	return true
end

function Edits.plan(
	doc: Types.Document,
	definition: Types.PropertyDefinition,
	ids: { [string]: boolean },
	active: string?,
	channel: string,
	time: boolean,
	text: string?,
	delta: number?,
	crossing: boolean
): (Values?, string?)
	local center, curve, envelope =
		doc.source.channels.value, doc.source.channels[channel], doc.source.channels.envelope
	if not center or (not curve and channel ~= "envelope") then
		return nil, "Missing scalar channel."
	end

	local result: Values = {}
	local shift = delta

	-- Evaluate Time at the active key, then translate the whole group by one
	-- bounded delta. Clamping each key independently would collapse its spacing.
	if time and text then
		if not active or not ids[active] then
			for _, key in center.keys do
				if ids[key.id] then
					active = key.id
					break
				end
			end
		end

		for _, key in center.keys do
			if key.id == active then
				local target, err = Arithmetic.evaluate(text, key.t)
				if target == nil then
					return nil, err
				end

				shift = target - key.t
				break
			end
		end
	end

	if time and shift then
		shift = Movement.resolve(center, ids, shift, crossing, nil, active)
		if shift == nil then
			return nil, "No free key time within the domain."
		end
	end

	if not time and shift ~= nil then
		local low, high, err = Edits.deltaBounds(doc, definition, ids, channel)
		if low == nil or high == nil then
			return nil, err
		end

		shift = math.clamp(shift, low, high)
	end

	for i, key in center.keys do
		if not ids[key.id] then
			continue
		end

		local original = if time then key.t else if curve then curve.keys[i].value else 0
		local value: number? = nil
		local err: string? = nil

		if shift ~= nil then
			value = original + shift
		else
			value, err = Arithmetic.evaluate(text or "", original)
		end

		if value == nil then
			return nil, err
		end

		if time then
			value = math.clamp(value, center.domain.min, center.domain.max)
		else
			local en = if envelope then envelope.keys[i].value else 0
			local low, high, rangeError = Edits.valueRange(definition, key.value, en, channel)
			if low == nil or high == nil then
				return nil, rangeError
			end

			value = math.clamp(value, low, high)
		end

		result[key.id] = if time then { t = value } else { value = value }
	end

	if not next(result) then
		return nil, "Select a key."
	end

	if time then
		local sorted = {}

		for _, key in center.keys do
			table.insert(
				sorted,
				{ id = key.id, t = if result[key.id] then result[key.id].t :: number else key.t }
			)
		end

		table.sort(sorted, function(a, b)
			return a.t < b.t
		end)

		for i = 2, #sorted do
			if sorted[i].t - sorted[i - 1].t < 0.999e-6 then
				return nil, "Selected time results overlap. Use a smaller change."
			end
		end

		if not crossing then
			for i, key in center.keys do
				if sorted[i].id ~= key.id then
					return nil, "Time edit would cross another key."
				end
			end
		end
	end

	return result, nil
end

return Edits
