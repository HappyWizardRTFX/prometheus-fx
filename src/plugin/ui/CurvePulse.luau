--!strict
local RunService = game:GetService("RunService")
local Gui = require(script.Parent.Gui)
local Raster = require(script.Parent.ExampleRaster)

local Pulse = {}

export type Target = { id: string, position: Vector2, diameter: number }
export type TargetProvider = { Target } | (() -> { Target })
type Cue = { frame: Frame, image: ImageLabel, id: string?, started: number, deadline: number }

export type Controller = {
	start: ({ [string]: boolean }, Color3) -> (),
	stop: () -> (),
	active: () -> boolean,
	connected: () -> boolean,
	remaining: () -> number,
	rebind: (TargetProvider, Color3) -> (),
	step: () -> (),
	objects: () -> { Frame },
}

function Pulse.new(parent: Frame, clock: (() -> number)?): Controller
	local now = clock or os.clock
	local layer = Gui.frame(parent, {
		Name = "ModeFeedback",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Active = false,
		Interactable = false,
		InputSink = Enum.InputSink.None,
		ZIndex = 6,
	})
	layer:SetAttribute("PFXPressPassThrough", true)

	local pool: { Cue } = {}
	local template: any = nil
	local expansion = 1
	local targets: { [string]: Target } = {}
	local provider: (() -> { Target })? = nil

	local function bind(nextTargets: { Target })
		table.clear(targets)

		for _, target in nextTargets do
			targets[target.id] = target
		end
	end

	local byId: { [string]: Cue } = {}
	local connection: RBXScriptConnection? = nil
	local duration = 0.24

	local function release(cue: Cue)
		if cue.id then
			byId[cue.id] = nil
		end

		cue.id = nil
		if cue.frame.Parent then
			cue.frame.Visible = false
		end
	end

	local function stop()
		for _, cue in pool do
			release(cue)
		end

		if connection then
			connection:Disconnect()
			connection = nil
		end
	end

	local function paint()
		local time, count = now(), 0

		for _, cue in pool do
			if not cue.id then
				continue
			end

			local target = targets[cue.id]
			if not target or not layer.Parent or time >= cue.deadline then
				release(cue)
				continue
			end

			count += 1
			cue.frame.Visible = true
			cue.frame.Position = UDim2.fromOffset(target.position.X, target.position.Y)
			local t = math.clamp((time - cue.started) / duration, 0, 1)
			local diameter = target.diameter * (1 + (expansion - 1) * (1 - (1 - t) ^ 2))
			local fade = if t < 0.15 then t / 0.15 else (1 - t) / 0.85
			fade = fade * fade * (3 - 2 * fade)

			cue.frame.Size = UDim2.fromOffset(diameter, diameter)
			cue.image.ImageTransparency = 1 - fade
		end

		if count == 0 then
			stop()
		end
	end

	local imageUnavailable = false
	local function acquire(): Cue?
		for _, cue in pool do
			if not cue.id then
				return cue
			end
		end

		if #pool >= 256 then
			local oldest = pool[1]

			for _, cue in pool do
				if cue.started < oldest.started then
					oldest = cue
				end
			end

			release(oldest)
			return oldest
		end

		if not template then
			if imageUnavailable then
				return nil
			end

			local data = require(script.Parent.StudioGraphMasterData) :: any

			local ok, image = pcall(Raster.new, { data.ripple })
			if not ok then
				imageUnavailable = true
				return nil
			end

			template = image
			expansion = data.rippleGeometry.size / (2 * data.rippleGeometry.keyRadius)
		end

		local frame = Gui.frame(layer, {
			Name = "KeyModeRipple",
			Visible = false,
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundTransparency = 1,
			Active = false,
			Interactable = false,
			Selectable = false,
			InputSink = Enum.InputSink.None,
			ZIndex = 6,
		})
		frame:SetAttribute("PFXPressPassThrough", true)

		local image = Instance.new("ImageLabel")
		image.Name, image.Size, image.BackgroundTransparency, image.ZIndex =
			"Trail", UDim2.fromScale(1, 1), 1, 6

		image.Active, image.Interactable, image.Selectable, image.InputSink =
			false, false, false, Enum.InputSink.None
		image:SetAttribute("PFXPressPassThrough", true)
		image.ImageContent, image.Parent = Content.fromObject(template.image), frame
		local cue: Cue = { frame = frame, image = image, id = nil, started = 0, deadline = 0 }
		table.insert(pool, cue)

		return cue
	end

	local function color(cue: Cue, value: Color3)
		cue.image.ImageColor3 = value
	end

	layer.Destroying:Connect(function()
		provider = nil
		stop()

		if template then
			template.close()
			template = nil
		end
	end)

	return {
		stop = stop,
		step = paint,

		active = function()
			return next(byId) ~= nil
		end,

		connected = function()
			return connection ~= nil and connection.Connected
		end,

		remaining = function()
			local deadline = 0

			for _, cue in byId do
				deadline = math.max(deadline, cue.deadline)
			end

			return math.max(0, deadline - now())
		end,

		objects = function()
			local frames = {}

			for _, cue in pool do
				table.insert(frames, cue.frame)
			end

			return frames
		end,

		rebind = function(nextTargets: TargetProvider, value: Color3)
			if type(nextTargets) == "function" then
				provider = nextTargets
			else
				provider = nil
				bind(nextTargets)
			end

			if next(byId) == nil then
				return
			end

			if provider then
				bind(provider())
			end

			for _, cue in byId do
				color(cue, value)
			end

			paint()
		end,

		start = function(ids: { [string]: boolean }, value: Color3)
			if not layer.Parent then
				return
			end

			if provider then
				bind(provider())
			end

			local time = now()

			for id, selected in ids do
				if selected and targets[id] then
					local cue = byId[id] or acquire()
					if not cue then
						continue
					end

					cue.id, cue.started, cue.deadline = id, time, time + duration
					cue.frame:SetAttribute("KeyId", id)
					color(cue, value)
					byId[id] = cue
				end
			end

			paint()

			if next(byId) and not connection then
				connection = RunService.Heartbeat:Connect(paint)
			end
		end,
	}
end

return Pulse
