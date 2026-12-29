--!strict
-- What Card.new returns.
local Input = require(script.Parent.Parent.InputAdapter)
local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(card: Context.Context)
	local input = card.input
	local root = card.root
	local viewport = card.viewport

	return {
		root = root,
		setVisible = card.updateVisibility,
		card = viewport,
		title = card.title,
		count = card.count,
		buttons = card.buttons,
		actions = card.actions,
		timer = card.timer,
		problem = card.problem,

		activity = function(event: InputObject, preserve: boolean?)
			if not root.Visible or input:modalBlocked() then
				return
			end

			if
				(event.UserInputType == Enum.UserInputType.Keyboard and event.KeyCode == Enum.KeyCode.Escape)
				or (Input.isPress(event.UserInputType) and not preserve and not input:inside(viewport))
			then
				card.listApi.clearSelection()
			end
		end,

		render = card.render,
		prepareRows = card.prepareRows,

		details = function()
			return card.detailRows
		end,

		list = card.listApi,
	}
end

return Interface
