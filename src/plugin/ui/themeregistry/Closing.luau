--!strict
-- Forgets removed parts.
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Closing = {}

-- Connects removal and returns the table.
function Closing.create(registry: Context.Context)
	local root = registry.root

	local removing = root.DescendantRemoving:Connect(function(descendant)
		registry.rows[descendant], registry.textMinimums[descendant] = nil, nil
	end)

	local close = registry.object.close
	registry.object.close = function()
		removing:Disconnect()
		close()
	end

	Helpers.owners[root] = registry.object
	return registry.object
end

return Closing
