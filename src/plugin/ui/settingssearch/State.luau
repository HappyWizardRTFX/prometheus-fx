--!strict
-- What is searched now.
local Context = require(script.Parent.Context)
local Catalog = require(script.Parent.Catalog)

local State = {}

-- Sets the starting state.
function State.create(search: Context.Context)
	local port = search.port

	search.frame, search.scope, search.prefs = port.frame, port.scope, port.prefs
	search.entries = Catalog.list(port)
	search.active = false
	search.headerHovered = false
	search.escapeStamp = -1
	search.pageY, search.pageHeight, search.lightPage = 96, 300, false
end

return State
