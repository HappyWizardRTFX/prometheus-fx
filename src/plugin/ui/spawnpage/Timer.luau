--!strict
-- The playing time.

local PageContext = require(script.Parent.PageContext)

local Timer = {}

-- Creates paintTimer.
function Timer.create(page: PageContext.Context)
	local options = page.options

	local function paintTimer()
		local show, elapsed, state, running = false, 0, "Before", false

		if options.timer then
			show, elapsed, state, running = options.timer()
		end

		page.header.setTimer(show, elapsed, state)
		page.timeline.paint(elapsed, running)
	end
	page.paintTimer = paintTimer
end

return Timer
