--!strict
-- What Quick.new returns.

local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(quick: Context.Context)
	return {
		open = quick.open,
		close = quick.close,
		key = quick.key,
		press = quick.press,
		render = quick.redraw,
		model = quick.model,

		timings = function()
			return table.clone(quick.timings)
		end,

		isOpen = function()
			return quick.opened
		end,

		actionPoint = function()
			return if quick.applying then quick.anchor + Vector2.new(12, 12) else nil
		end,

		applyingChoice = function()
			return quick.applying
		end,

		typing = function()
			return quick.numberEdit ~= nil and quick.numberEdit.box:IsFocused()
		end,

		root = quick.main.root,
		body = quick.body,
		empty = quick.empty,
		context = quick.source.root,
		itemContext = quick.item.root,
		choices = quick.choices.root,
		showContext = quick.contextMenu,
	}
end

return Interface
