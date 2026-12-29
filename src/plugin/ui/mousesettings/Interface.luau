--!strict
-- What Mouse.new returns.

local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(mouse: Context.Context)
	local clearWarnings = mouse.clearWarnings
	local ensure = mouse.ensure

	return {
		ensure = ensure,

		builtins = function()
			return mouse.builtin
		end,

		setBuiltinExpanded = function(value: boolean)
			return mouse.setBuiltinExpanded(value)
		end,

		choose = mouse.choose,

		requestReset = function(anchor: TextButton?)
			ensure()
			return mouse.requestReset(anchor)
		end,

		swap = function(id: string)
			return mouse.resolve(id, "Swap")
		end,

		turnOtherOff = function(id: string)
			return mouse.resolve(id, "TurnOff")
		end,

		cancelConflict = function()
			clearWarnings()
			mouse.redraw()
		end,

		counter = function()
			return mouse.counter
		end,

		render = mouse.render,
		views = mouse.views,

		reset = function()
			return mouse.reset
		end,

		beginRecording = mouse.beginRecording,

		recording = function()
			return if mouse.recorder then mouse.recorder.current() else nil
		end,

		recordFrame = function()
			return mouse.recordFrame
		end,

		recordPress = function(event: InputObject)
			return mouse.recorder ~= nil and mouse.recorder.press(event)
		end,

		route = function(event: InputObject)
			return mouse.recorder ~= nil and mouse.recorder.route(event)
		end,

		key = function(name: string)
			return mouse.recorder ~= nil and mouse.recorder.key(name)
		end,

		close = function()
			if mouse.recorder then
				mouse.recorder.stop()
			end

			clearWarnings()
		end,
	}
end

return Interface
