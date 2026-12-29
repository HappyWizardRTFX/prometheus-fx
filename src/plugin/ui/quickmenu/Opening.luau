--!strict
-- Opens the menu.
local Scale = require(script.Parent.Parent.PanelScale)
local Context = require(script.Parent.Context)

local Opening = {}

-- Creates open.
function Opening.create(quick: Context.Context)
	local input = quick.input
	local ports = quick.ports

	local function open()
		if ports.modal() or ports.typing() or input.active or not ports.before() then
			return false
		end

		local started = os.clock()
		quick.model:refresh()
		ports.snapshot()
		quick.timings.storage = (os.clock() - started) * 1000
		quick.clearSubmenus()
		quick.openEpoch += 1

		quick.opened, quick.shield.Visible, quick.main.root.Visible = true, true, true
		quick.anchor, quick.selected, quick.observed, quick.windowFirst =
			input:position(quick.parent), 0, nil, -1
		Scale.setCanvasPosition(quick.body, Vector2.zero)
		quick.redraw()

		return true
	end
	quick.open = open
end

return Opening
