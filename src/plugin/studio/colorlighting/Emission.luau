--!strict
-- Drags the light values.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Store = require(script.Parent.Parent.DocumentStore)
local History = require(script.Parent.Parent.History)
local Context = require(script.Parent.Context)

local Emission = {}

-- Creates beginEmission.
function Emission.create(light: Context.Context)
	local function beginEmission(): Context.EmissionGesture?
		local before, invalid = light.capture()
		if invalid or not light.dataOf(before) or light.emissionOwner then
			return nil
		end

		local history = History.new()
		local token = history.begin("Light emission")
		if not token then
			return nil
		end

		light.emissionOwner = before
		local expected = before
		local active = true

		return {
			move = function(value)
				if not active or not (value >= 0 and value <= 1) then
					return false
				end

				local ok, nextExposure =
					pcall(light.apply, expected, { { field = "emission", value = Store.float32(value) } })
				if ok then
					light.emissionOwner, expected = nextExposure, nextExposure
				end

				return ok
			end,

			finish = function(cancel)
				if not active then
					return
				end

				active, light.emissionOwner = false, nil

				if cancel then
					pcall(light.restore, before, expected, { "emission" })
				end

				local finished, problem = pcall(function()
					history.finish(token)
					return true
				end)
				if not finished then
					warn("PFX could not finish Light emission history: " .. ErrorText.clean(problem))
				end
			end,
		}
	end
	light.beginEmission = beginEmission
end

return Emission
