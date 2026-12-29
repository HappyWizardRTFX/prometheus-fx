--!strict
-- What Search.new returns.

local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(search: Context.Context)
	return {
		box = search.box,
		header = search.header,
		results = search.results,
		overlay = search.overlay,
		dots = search.dots,
		rows = search.rows,
		entries = search.entries,
		count = search.count,
		clear = search.clear,
		footnote = search.footnote,

		active = function()
			return search.active
		end,

		activate = search.activate,
		deactivate = search.deactivate,
		close = search.close,
		key = search.key,
		place = search.place,
		render = search.refresh,

		pageY = function()
			return search.pageY, search.pageHeight, search.lightPage
		end,

		prefs = search.prefs,
	}
end

return Interface
