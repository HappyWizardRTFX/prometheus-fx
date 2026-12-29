--!strict
-- What the opened editors may ask from the list.

local Context = require(script.Parent.Context)

local ListInterface = {}

-- Creates the table for the editors.
function ListInterface.create(card: Context.Context)
	local opened = card.opened
	local picked = card.picked

	card.listApi = {
		frame = card.list,

		rows = function(): { Context.RowData }
			return card.rows
		end,

		views = function(): { Context.RowView }
			return card.views
		end,

		editors = function(emitter: any?)
			local owner = opened[emitter or card.lastOpen]
			return if owner then owner.editors() else {}
		end,

		owner = function(emitter: any)
			return opened[emitter]
		end,

		open = card.toggleOpen,

		opened = function(): any
			return card.lastOpen
		end,

		solo = card.solo,
		press = card.rowPress,
		selection = card.selectedMembers,
		usePrimary = card.ports.usePrimary,

		clearSelection = function()
			card.lastPress = nil

			if next(picked) == nil then
				return
			end

			table.clear(picked)
			card.anchor = nil
			card.render()
		end,
	}
end

return ListInterface
