--!strict
local RunService = game:GetService("RunService")
local Gui = require(script.Parent.Gui)

local Bump = {}

export type Contact = { position: Vector2, side: number }

export type Controller = {
	start: (Vector2, number, GuiObject?) -> boolean,
	stop: () -> (),
	release: () -> (),
	sync: ({ Contact }) -> (),
	step: () -> (),
	active: () -> boolean,
	connected: () -> boolean,
	color: (Color3) -> (),
	frame: Frame,
	frames: { Frame },
}

type Slot = { frame: Frame, side: number?, started: number, live: boolean }

function Bump.new(parent: Frame, clock: (() -> number)?): Controller
	local now = clock or os.clock
	local slots: { Slot } = {}
	local frames: { Frame } = {}

	for _ = 1, 2 do
		local line = Gui.frame(parent, {
			Name = "LimitBump",
			Size = UDim2.fromOffset(44, 3),
			BackgroundColor3 = Gui.colors.limit,
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundTransparency = 1,
			Visible = false,
			Active = false,
			Interactable = false,
			InputSink = Enum.InputSink.None,
			ZIndex = 10,
		})

		local fade = Instance.new("UIGradient")
		fade.Transparency = NumberSequence.new({
			NumberSequenceKeypoint.new(0, 1),
			NumberSequenceKeypoint.new(0.25, 0.45),
			NumberSequenceKeypoint.new(0.5, 0),
			NumberSequenceKeypoint.new(0.75, 0.45),
			NumberSequenceKeypoint.new(1, 1),
		})
		fade.Parent = line

		table.insert(frames, line)
		table.insert(slots, { frame = line, side = nil, started = -math.huge, live = false })
	end

	local connection: RBXScriptConnection? = nil
	local controller: Controller

	local function active(): boolean
		return slots[1].live or slots[2].live
	end

	local function stop()
		for _, slot in slots do
			slot.live, slot.side = false, nil
			if slot.frame.Parent then
				slot.frame.Visible = false
			end
		end

		if connection then
			connection:Disconnect()
			connection = nil
		end
	end

	local function paint()
		for _, slot in slots do
			if not slot.live then
				continue
			end

			local elapsed = now() - slot.started
			if not slot.frame.Parent or elapsed >= 0.22 then
				slot.live = false
				if slot.frame.Parent then
					slot.frame.Visible = false
				end
			else
				slot.frame.BackgroundTransparency = math.clamp(elapsed / 0.22, 0, 1)
			end
		end

		if not active() and connection then
			connection:Disconnect()
			connection = nil
		end
	end

	local function start(position: Vector2, side: number, _decoration: GuiObject?): boolean
		for _, slot in slots do
			if slot.side == side then
				local prior = Vector2.new(slot.frame.Position.X.Offset, slot.frame.Position.Y.Offset)
				if (position - prior).Magnitude > 2 then
					slot.frame.Position = UDim2.fromOffset(position.X, position.Y)
				end

				return false
			end
		end

		local slot = if slots[1].side == nil then slots[1] else slots[2]
		if not slot.frame.Parent then
			return false
		end

		slot.side, slot.started, slot.live = side, now(), true
		slot.frame.Position = UDim2.fromOffset(position.X, position.Y)
		slot.frame.Visible = true
		controller.frame = slot.frame
		paint()

		if not connection then
			connection = RunService.Heartbeat:Connect(paint)
		end

		return true
	end

	controller = {
		frame = frames[1],
		frames = frames,
		stop = stop,
		step = paint,
		active = active,

		connected = function()
			return connection ~= nil
		end,

		color = function(color)
			for _, slot in slots do
				slot.frame.BackgroundColor3 = color
			end
		end,

		release = function()
			for _, slot in slots do
				slot.side = nil
			end
		end,

		start = start,

		sync = function(contacts)
			for _, slot in slots do
				local present = false

				for _, contact in contacts do
					present = present or slot.side == contact.side
				end

				if not present then
					slot.side = nil
				end
			end

			for i, contact in contacts do
				if i <= 2 then
					start(contact.position, contact.side, nil)
				end
			end
		end,
	}

	for _, line in frames do
		line.Destroying:Connect(stop)
	end

	return controller
end

return Bump
