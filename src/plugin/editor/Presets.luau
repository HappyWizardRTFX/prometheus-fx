--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Store = require(script.Parent.Parent.studio.DocumentStore)

local Presets = {}
Presets.names = {
	"Linear Up",
	"Linear Down",
	"Ease Out Up",
	"Ease In Down",
	"Smooth Up",
	"Smooth Down",
	"Ease In Up",
	"Ease Out Down",
	"Peak",
	"Zero",
	"One",
}

Presets.graph1Id = "builtin:graph-1"

export type Entry = { id: string, name: string, legacyIndex: number?, icon: string?, glyph: string? }

local catalog: { Entry } = {}
local byId: { [string]: Entry } = {}

for _, index in { 5, 6, 1, 2, 3, 4, 7, 8, 9, 0, 10, 11 } do
	local entry: Entry = if index == 0
		then { id = Presets.graph1Id, name = "Valley", icon = "Preset10" }
		else {
			id = "builtin:" .. index,
			name = Presets.names[index],
			legacyIndex = index,
			icon = if index < 10 then "Preset" .. index else nil,
			glyph = if index >= 10 then tostring(index - 10) else nil,
		}
	table.freeze(entry)
	table.insert(catalog, entry)

	byId[entry.id] = entry
end

Presets.catalog = table.freeze(catalog)

function Presets.describe(id: string): Entry?
	return byId[id]
end

local function graph1Value(t: number): (number, number)
	if t == 0 or t == 1 then
		return 1, 0
	end

	if t == 0.1 or t == 0.9 then
		return 0, 0
	end

	if t <= 0.1 then
		local u = t / 0.1
		return 1 - 3 * u * u + 2 * u * u * u, (-6 * u + 6 * u * u) / 0.1
	elseif t >= 0.9 then
		local u = (t - 0.9) / 0.1
		return 3 * u * u - 2 * u * u * u, (6 * u - 6 * u * u) / 0.1
	end

	return 0, 0
end

function Presets.value(index: number, t: number): (number, number)
	if index == 10 or index == 11 then
		return index - 10, 0
	elseif index == 1 then
		return t, 1
	elseif index == 2 then
		return 1 - t, -1
	elseif index == 3 then
		return 1 - (1 - t) ^ 2, 2 * (1 - t)
	elseif index == 4 then
		return 1 - t * t, -2 * t
	elseif index == 5 then
		return 3 * t * t - 2 * t * t * t, 6 * t * (1 - t)
	elseif index == 6 then
		return 1 - 3 * t * t + 2 * t * t * t, -6 * t * (1 - t)
	elseif index == 7 then
		return t * t, 2 * t
	elseif index == 8 then
		return (1 - t) ^ 2, -2 * (1 - t)
	else
		local u = if t < 0.5 then 2 * t else 2 * (1 - t)
		return 3 * u * u - 2 * u * u * u, (if t < 0.5 then 2 else -2) * 6 * u * (1 - u)
	end
end

local function make(
	index: number,
	definition: Types.PropertyDefinition,
	source: Types.ValueSource?,
	preserveEnvelope: boolean?,
	mirrored: boolean?,
	graph1: boolean?
): Types.Document
	local d = definition.domain
	local minimum, maximum = 0, 1
	local points = {}

	local times: { number } = if graph1
		then { 0, 0.1, 0.9, 1 }
		else if index == 9 then { 0, 0.5, 1 } else { 0, 1 }

	if index < 10 and preserveEnvelope and source and source.channels.envelope then
		for _, k in source.channels.envelope.keys do
			table.insert(times, (k.t - d.min) / (d.max - d.min))
		end
	end

	table.sort(times)
	local previous: number? = nil

	for _, u in times do
		if previous and math.abs(previous - u) < 1e-9 then
			continue
		end

		previous = u
		local t = d.min + (d.max - d.min) * u
		local v = if graph1 then graph1Value(u) else Presets.value(index, u)
		local value = minimum + (maximum - minimum) * (if mirrored then 1 - v else v)

		local e = if index < 10
				and preserveEnvelope
				and source
				and source.channels.envelope
			then Curve.evaluate(source.channels.envelope, t)
			else 0

		table.insert(points, {
			t = t,
			value = value,
			envelope = math.clamp(
				e,
				0,
				math.max(
					0,
					math.min(
						value - (ValueRange.minimum(definition) or -math.huge),
						(ValueRange.maximum(definition) or math.huge) - value
					)
				)
			),
		})
	end

	local doc = Store.import(points, definition)
	local keys = doc.source.channels.value.keys
	for _, k in keys do
		if graph1 or (index >= 3 and index <= 9) then
			local derivative: number

			if graph1 then
				local _, slope = graph1Value((k.t - d.min) / (d.max - d.min))
				derivative = slope
			else
				local _, slope = Presets.value(index, (k.t - d.min) / (d.max - d.min))
				derivative = slope
			end

			k.interpolation = "Cubic"
			k.tangent = if graph1 then "User" else "Broken"

			if graph1 then
				k.weighted = false
			end

			k.inSlope = derivative * (if mirrored then -1 else 1) * (maximum - minimum) / (d.max - d.min)
			k.outSlope = k.inSlope
		end
	end

	-- Matching Bezier time and bounded Envelope control points certify that the
	-- whole band stays valid, including near a zero-sized smooth endpoint.
	local envelope = doc.source.channels.envelope

	for i = 1, #keys - 1 do
		local a, b = keys[i], keys[i + 1]
		if a.interpolation ~= "Cubic" then
			continue
		end

		local ea, eb = envelope.keys[i], envelope.keys[i + 1]
		local h = b.t - a.t
		local c1, c2 = a.value + a.outSlope * h / 3, b.value - b.inSlope * h / 3
		local e1 = math.clamp(
			ea.value + (eb.value - ea.value) / 3,
			0,
			math.max(
				0,
				math.min(
					c1 - (ValueRange.minimum(definition) or -math.huge),
					(ValueRange.maximum(definition) or math.huge) - c1
				)
			)
		)

		local e2 = math.clamp(
			eb.value - (eb.value - ea.value) / 3,
			0,
			math.max(
				0,
				math.min(
					c2 - (ValueRange.minimum(definition) or -math.huge),
					(ValueRange.maximum(definition) or math.huge) - c2
				)
			)
		)

		ea.interpolation = "Cubic"
		ea.tangent = "Broken"
		eb.tangent = "Broken"
		ea.outSlope = (e1 - ea.value) * 3 / h
		eb.inSlope = (eb.value - e2) * 3 / h
	end

	return doc
end

function Presets.make(
	index: number,
	definition: Types.PropertyDefinition,
	source: Types.ValueSource?,
	preserveEnvelope: boolean?
): Types.Document
	return make(index, definition, source, preserveEnvelope, false, false)
end

function Presets.makeId(
	id: string,
	definition: Types.PropertyDefinition,
	source: Types.ValueSource?,
	preserveEnvelope: boolean?,
	mirrored: boolean?
): (Types.Document?, string?)
	local entry = byId[id]
	if not entry then
		return nil, "Unknown curve preset"
	end

	local ok, result = pcall(
		make,
		entry.legacyIndex or 0,
		definition,
		source,
		preserveEnvelope,
		mirrored,
		id == Presets.graph1Id
	)

	if not ok then
		return nil, "Could not prepare curve preset: " .. ErrorText.clean(result)
	end

	return Store.validate(result, definition)
end

return Presets
