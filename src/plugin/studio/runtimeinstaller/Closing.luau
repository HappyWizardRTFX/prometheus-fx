--!strict
-- Stops watching the place.

local Context = require(script.Parent.Context)

local Closing = {}

-- Creates close.
function Closing.create(installer: Context.Context)
	local controller = installer.controller
	local connections = installer.connections
	local watched = installer.watched

	function controller:close(unloading: boolean?): boolean
		local ok, finished = pcall(controller.finish, controller)
		if not (ok and finished) and not unloading then
			return false
		end

		controller.closed = true

		for _, c in connections do
			c:Disconnect()
		end

		for _, c in watched do
			c:Disconnect()
		end

		table.clear(connections)
		table.clear(watched)
		return ok and finished == true
	end

	function controller:connectedCount(): number
		local count = 0

		for _, list in { connections, watched } do
			for _, c in list do
				if c.Connected then
					count += 1
				end
			end
		end

		return count
	end
end

return Closing
