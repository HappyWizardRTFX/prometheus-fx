--!strict
-- Changes the emitter and restores it.
local Definitions = require(script.Parent.Parent.Parent.Shared.PropertyDefinitions)
local Metadata = require(script.Parent.Parent.AuthoringMetadata)
local Store = require(script.Parent.Parent.DocumentStore)
local Storage = require(script.Parent.Parent.BrightnessStorage)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Writing = {}

-- Creates the functions that write.
function Writing.create(light: Context.Context)
	local emitter = light.emitter
	local capture = light.capture

	local write = {
		color = function(value: ColorSequence)
			emitter.Color = value
		end,

		brightness = function(value: number)
			emitter.Brightness = value
		end,

		influence = function(value: number)
			emitter.LightInfluence = value
		end,

		emission = function(value: number)
			emitter.LightEmission = value
		end,

		gradient = function(value: string?)
			Metadata.write(emitter, Definitions.Color, value)
		end,

		curve = function(value: string?)
			emitter:SetAttribute(Helpers.curveAttribute, value)
		end,

		brightnessPayload = function(value: string?)
			Metadata.write(emitter, Helpers.payloadDefinition, value)
		end,

		projection = function(value: string?)
			emitter:SetAttribute(Helpers.projectionAttribute, value)
		end,

		colorMode = function(value: string?)
			emitter:SetAttribute(Helpers.modeAttribute, value)
		end,
	} :: { [string]: (any) -> () }
	light.write = write

	local function field(state: Context.Exposure, key: string): any
		return (state :: any)[key]
	end
	light.field = field

	local fields = {
		"color",
		"brightness",
		"influence",
		"emission",
		"gradient",
		"curve",
		"brightnessPayload",
		"projection",
		"colorMode",
	}
	light.fields = fields

	light.emissionOwner = nil

	local function samePair(left: Context.Exposure, right: Context.Exposure): boolean
		for _, name in fields do
			if field(left, name) ~= field(right, name) then
				return false
			end
		end

		return true
	end
	light.samePair = samePair

	local function restore(before: Context.Exposure, owned: Context.Exposure, restoreFields: { string })
		for i = #restoreFields, 1, -1 do
			local name = restoreFields[i]
			pcall(function()
				local live = capture()
				if field(live, name) == field(owned, name) and field(owned, name) ~= field(before, name) then
					write[name](field(before, name))
				end
			end)
		end
	end
	light.restore = restore

	local function apply(before: Context.Exposure, changes: { Context.Change }): Context.Exposure
		local expected = table.clone(before)
		local written: { string } = {}

		local function confirm()
			assert(emitter:IsDescendantOf(game), "The emitter was removed during the edit")
			local live, invalid = capture()
			assert(not invalid, "Invalid Color authoring storage")

			for _, name in fields do
				assert(field(live, name) == field(expected, name), "External " .. name .. " change preserved")
			end
		end

		local ok, problem = pcall(function()
			confirm()

			for _, change in changes do
				if field(expected, change.field) ~= change.value then
					(expected :: any)[change.field] = change.value
					table.insert(written, change.field)

					if change.field == "gradient" or change.field == "brightnessPayload" then
						local definition = if change.field == "gradient"
							then Definitions.Color
							else Helpers.payloadDefinition
						Metadata.write(emitter, definition, change.value, confirm)
					else
						write[change.field](change.value)
						confirm()
					end
				end
			end
		end)

		if not ok then
			restore(before, expected, written)
			error(problem, 0)
		end

		return expected
	end
	light.apply = apply
end

-- Creates the functions that write saved records.
function Writing.createRecords(light: Context.Context)
	local function appendPacked(changes: { Context.Change }, before: Context.Exposure, record: Storage.Record)
		table.insert(changes, { field = "curve", value = Storage.summary(record) })
		table.insert(changes, { field = "brightnessPayload", value = Storage.pack(record) })

		if before.projection then
			table.insert(changes, { field = "projection", value = nil })
		end

		if before.colorMode then
			table.insert(changes, { field = "colorMode", value = nil })
		end

		if before.gradient then
			table.insert(changes, { field = "gradient", value = nil })
		end
	end
	light.appendPacked = appendPacked

	local function gradientWire(start: Context.Exposure, data: Context.Decoded): string
		local original = light.gradient(start)
		if original == data.gradient and data.gradientWire then
			return data.gradientWire
		end

		local wire, reason = Store.encode(original, light.nativeSnapshot(start.color), Definitions.Color)
		return assert(wire, reason)
	end
	light.gradientWire = gradientWire

	local function nativeProjection(exposure: Context.Exposure): Storage.Projection
		local state = Helpers.projection(exposure, exposure.brightness)
		state.active = exposure.influence == 0
		return state
	end
	light.nativeProjection = nativeProjection
end

return Writing
