--!strict
-- Changes one light value.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Definitions = require(script.Parent.Parent.Parent.Shared.PropertyDefinitions)
local Compiler = require(script.Parent.Parent.Parent.Shared.compile.ColorBrightness)
local Color = require(script.Parent.Parent.Parent.Shared.compile.NativeColorSequence)
local Store = require(script.Parent.Parent.DocumentStore)
local History = require(script.Parent.Parent.History)
local Batch = require(script.Parent.Parent.BatchEdit)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local LightValues = {}

-- Creates the functions that change a light value.
function LightValues.create(light: Context.Context)
	local dataOf = light.dataOf
	local gradient = light.gradient

	local function lightingChanges(
		before: Context.Exposure,
		data: Context.Decoded,
		name: string,
		value: number
	): { Context.Change }
		if name == "LightEmission" then
			return { { field = "emission", value = Store.float32(value) } }
		end

		local changes: { Context.Change } = { { field = "influence", value = value } }
		local state = data.state
		if not state or before.influence == value then
			return changes
		end

		local ownsColor = before.color == state.color
		local ownsBrightness = before.brightness == state.brightness
		local useSceneLight = value > 0
		if
			(useSceneLight and (not state.active or not (ownsColor or ownsBrightness)))
			or (not useSceneLight and not (ownsColor and ownsBrightness))
		then
			return changes
		end

		local after = table.clone(before)
		local encodedGain = state.encodedGain

		if useSceneLight then
			if ownsColor then
				local result = Color.compile(gradient(before), Definitions.Color, 0)
				assert(result.colorPoints, table.concat(result.diagnostics, " "))
				after.color = Helpers.sequence(result.colorPoints)
			end

			if ownsBrightness then
				after.brightness = state.baseBrightness
			end
		else
			local authored = light.authorCurve(Definitions.Brightness, before)
			local result = Compiler.compile(
				gradient(before).source,
				authored.source.channels.value,
				Definitions.Color,
				0
			)

			if result.colorPoints and result.brightness then
				after.color, after.brightness = Helpers.sequence(result.colorPoints), result.brightness
				encodedGain = true
			elseif state.bakedColor and state.bakedBrightness then
				after.color, after.brightness = state.bakedColor, state.bakedBrightness
			else
				error(table.concat(result.diagnostics, " "), 0)
			end
		end

		table.insert(changes, { field = "color", value = after.color })
		table.insert(changes, { field = "brightness", value = after.brightness })

		light.appendPacked(changes, before, {
			mode = Helpers.readMode(light.emitter),
			curve = data.curveWire,
			gradient = light.gradientWire(before, data),
			state = Helpers.projection(
				after,
				if useSceneLight then after.brightness else state.baseBrightness,
				if useSceneLight then before else nil,
				encodedGain
			),
		})

		return changes
	end

	local function lighting(name: string, value: number): (boolean, string?)
		if
			value ~= value
			or value < 0
			or value > 1
			or (name ~= "LightInfluence" and name ~= "LightEmission")
		then
			return false, "Invalid lighting value"
		end

		if name == "LightInfluence" and value ~= 0 and value ~= 1 then
			return false, "Choose 0 or 1"
		end

		local before, invalid = light.capture()
		local data = dataOf(before)
		if invalid or not data then
			return false, "Invalid Color authoring storage"
		end

		local prepared, changes = pcall(lightingChanges, before, data, name, value)
		if not prepared then
			return false, ErrorText.clean(changes)
		end

		local changed = false

		for _, change in changes do
			changed = changed or light.field(before, change.field) ~= change.value
		end

		if not changed then
			return true, nil
		end

		local history = History.new()
		local token = history.begin(if name == "LightInfluence" then "Light influence" else "Light emission")
		if not token then
			return false, "Another history recording is active"
		end

		local ok, problem = pcall(function()
			light.apply(before, changes)
			return ""
		end)

		local closed, failure = pcall(function()
			history.finish(token)
			return ""
		end)
		if not closed then
			return false, ErrorText.clean(failure)
		end

		return ok, if ok then nil else ErrorText.clean(problem)
	end
	light.lighting = lighting

	local function groupLighting(before: Context.Exposure, name: string, value: number): Batch.Plan
		assert(value >= 0 and value <= 1, "Invalid group lighting value")
		assert(name == "LightEmission" or name == "LightInfluence", "Invalid group lighting control")
		local data = assert(dataOf(before), "Missing Color exposure for group lighting")

		return light.batchPlan(before, lightingChanges(before, data, name, value))
	end
	light.groupLighting = groupLighting
end

return LightValues
