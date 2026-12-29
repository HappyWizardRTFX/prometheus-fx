--!strict
-- What the page shows now.
local EmptyField = require(script.Parent.Parent.EmptyField)
local PageContext = require(script.Parent.PageContext)

local State = {}

-- Sets the starting state.
function State.create(page: PageContext.Context)
	page.empty = EmptyField.new(page.scroll, { variant = "Emitter" })
	page.wasEmpty = false
	page.layout = nil
	page.layouts = {}
	page.currentLayout = ""
	page.generation = 0
	page.observedEpoch = page.binding.epoch
	page.renderCount = 0
	page.rendering = false

	page.footer = nil
	page.popup = nil
	page.header = nil
	page.controls = {}
	page.fields = {}
end

return State
