--!strict
local Input = require(script.Parent.InputAdapter)
local Scope = require(script.Parent.Scope)
local Gestures = require(script.Parent.Parent.editor.MouseGestures)

local Recorder = {}

type Target = { id: string, row: Frame, area: Frame, message: TextLabel, kind: string }
type Pending = { gesture: Gestures.Gesture, at: number, epoch: number }

function Recorder.new(
	input: Input.Input,
	scope: Scope.Scope,
	submit: (string, string) -> (),
	closed: () -> ()
)
	local target: Target? = nil
	local pending: Pending? = nil
	local epoch = 0
	local pressed: InputObject? = nil
	local captureScope: Scope.Scope? = nil
	local function stop(): boolean
		if not target then
			return false
		end

		local previous = target
		target, pending, pressed = nil, nil, nil
		epoch += 1

		if captureScope then
			captureScope:destroy()
			captureScope = nil
		end

		if input.activeSurface == previous.area then
			input:finish(true)
		end

		closed()
		return true
	end

	local function commit(state: Target, gesture: Gestures.Gesture)
		if target ~= state or scope.destroyed then
			return
		end

		local id, value = state.id, Gestures.format(gesture)
		stop()
		submit(id, value)
	end

	local function press(event: InputObject): boolean
		local state = target
		if not state or not Input.isPress(event.UserInputType) or not input:inside(state.area) then
			return false
		end

		if pressed == event then
			return true
		end

		if input:isBlocked(event, state.area) or not input:claimPress(event) then
			return true
		end

		local gesture = input:snapshot(event, "click", state.area)
		if gesture.button == "" or gesture.button == "Wheel" then
			return true
		end

		local previous = pending
		pending = nil
		pressed = event

		local moved = false
		input:begin(event, state.area, function(_, delta)
			moved = moved or delta.Magnitude >= 4
		end, function(cancel)
			pressed = nil

			if cancel or target ~= state then
				return
			end

			if state.kind == "drag" then
				if not moved then
					state.message.Text = "This one needs a drag."
					return
				end

				gesture.action = "drag"
				commit(state, gesture)
				return
			end

			if moved then
				state.message.Text = "This one needs a click."
				return
			end

			local now = os.clock()
			local double = previous ~= nil
				and now - previous.at <= 0.35
				and previous.gesture.button == gesture.button
				and previous.gesture.ctrl == gesture.ctrl
				and previous.gesture.shift == gesture.shift
				and previous.gesture.alt == gesture.alt

			if double then
				gesture.action = "double-click"
				commit(state, gesture)
				return
			end

			local waiting: Pending = { gesture = gesture, at = now, epoch = epoch }
			pending = waiting
			task.delay(0.35, function()
				if
					target == state
					and pending == waiting
					and epoch == waiting.epoch
					and not scope.destroyed
				then
					commit(state, gesture)
				end
			end)
		end, true)

		return true
	end

	scope:addCleanup(stop)

	return {
		start = function(id: string, row: Frame, area: Frame, message: TextLabel, kind: string)
			stop()
			epoch += 1
			target = { id = id, row = row, area = area, message = message, kind = kind }
			captureScope = Scope.new()
			input:addModal(area, area, captureScope)
		end,

		stop = stop,
		press = press,

		current = function(): string?
			return if target then target.id else nil
		end,

		key = function(name: string): boolean
			if not target then
				return false
			end

			if name == "Escape" then
				stop()
			end

			return true
		end,

		route = function(event: InputObject): boolean
			local state = target
			if not state then
				return false
			end

			if event.UserInputType == Enum.UserInputType.Keyboard then
				if event.KeyCode == Enum.KeyCode.Escape then
					input:consumeKey(event)
					stop()
				end

				return true
			end

			if Input.isPress(event.UserInputType) and not input:inside(state.row) then
				input:blockPress(event)
				stop()
				return true
			end

			press(event)
			return true
		end,
	}
end

export type Controller = typeof(Recorder.new(nil :: any, nil :: any, nil :: any, nil :: any))

return Recorder
