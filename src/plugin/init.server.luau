--!strict
assert(plugin, "Prometheus FX must run as an installed Studio plugin")

if game:GetService("RunService"):IsRunning() then
	return
end

local App = require(script.App)
local Definitions = require(script.Shared.PropertyDefinitions)
local BuildInfo = require(script.BuildInfo)

App.mount(plugin, Definitions.Size, BuildInfo.id)

if workspace:GetAttribute("RTFXSandbox") == true then
	print("[Prometheus FX Product] loaded build " .. BuildInfo.id)
end
