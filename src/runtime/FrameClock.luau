--!strict
-- One shared engine fence while any Lifetime owner is alive. A manual step
-- never advances this clock; this connection performs no property writes.
local Run = game:GetService("RunService")

local Clock = { frame = 0, delta = 0, references = 0 }
local connection: RBXScriptConnection? = nil
function Clock.acquire(): () -> ()
	Clock.references += 1

	if not connection then
		connection = Run.Heartbeat:Connect(function(dt)
			Clock.frame += 1
			Clock.delta = dt
		end)
	end

	local closed = false

	return function()
		if closed then
			return
		end

		closed = true
		Clock.references -= 1
		if Clock.references == 0 and connection then
			connection:Disconnect()
			connection = nil
		end
	end
end

return Clock
