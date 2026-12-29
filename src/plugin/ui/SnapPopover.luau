--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Input = require(script.Parent.InputAdapter)
local Scope = require(script.Parent.Scope)
local Format = require(script.Parent.Parent.editor.NumberFormat)
local defaultStep = require(script.Parent.Parent.editor.Preferences).snapStepDefault
local WheelSteps = require(script.Parent.WheelSteps)
local Placement = require(script.Parent.PopoverPlacement)
local PopupScale = require(script.Parent.PopupScale)

local Snap = {}
function Snap.new(
	root: Frame,
	button: TextButton,
	input: Input.Input,
	scope: Scope.Scope,
	initial: number,
	preview: (number) -> (),
	save: (number) -> (),
	read: (() -> number)?
)
	local frame = Gui.scroller(root, {
		Name = "SnapPopover",
		Active = true,
		Visible = false,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Size = UDim2.fromOffset(224, 112),
		CanvasSize = UDim2.fromOffset(0, 112),
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		BackgroundTransparency = 0,
		ZIndex = 80,
	})
	Gui.corner(frame, 6)
	Gui.stroke(frame, Gui.tint("border", Gui.colors.border))

	Gui.label(frame, {
		Text = "Snap step",
		Position = UDim2.fromOffset(10, 6),
		Size = UDim2.new(1, -94, 0, 22),
		ZIndex = 81,
	})

	local value = Gui.label(frame, {
		Text = "",
		Position = UDim2.new(1, -74, 0, 6),
		Size = UDim2.fromOffset(64, 22),
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 81,
	})

	local track = Gui.frame(frame, {
		Name = "StepSlider",
		Active = true,
		Position = UDim2.fromOffset(14, 34),
		Size = UDim2.new(1, -28, 0, 24),
		BackgroundTransparency = 1,
		ZIndex = 81,
	})

	Gui.frame(track, {
		Interactable = false,
		Position = UDim2.fromOffset(0, 11),
		Size = UDim2.new(1, 0, 0, 2),
		BackgroundColor3 = Gui.tint("border", Gui.colors.border),
		ZIndex = 81,
	})

	for i = 0, 19 do
		Gui.frame(track, {
			Interactable = false,
			Position = UDim2.new(i / 19, 0, 0, 8),
			Size = UDim2.fromOffset(1, 8),
			BackgroundColor3 = Gui.tint("secondaryInk", Gui.colors.dim),
			ZIndex = 81,
		})
	end

	local knob = Gui.frame(track, {
		Name = "Knob",
		Active = true,
		Interactable = true,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(9, 18),
		BackgroundColor3 = Gui.tint("selectedStroke", Gui.colors.blue),
		ZIndex = 82,
	})
	Gui.corner(knob, 3)

	knob:SetAttribute("PFXControlKind", "Knob")
	Gui.label(frame, {
		Text = "0.01",
		Position = UDim2.fromOffset(12, 59),
		Size = UDim2.fromOffset(45, 14),
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
		ZIndex = 81,
	})

	Gui.label(frame, {
		Text = "0.20",
		Position = UDim2.new(1, -56, 0, 59),
		Size = UDim2.fromOffset(45, 14),
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
		ZIndex = 81,
	})

	local ok = Gui.button(
		frame,
		"OK",
		{ Name = "OK", Position = UDim2.fromOffset(142, 78), Size = UDim2.fromOffset(70, 26), ZIndex = 81 }
	)

	local reset = Gui.button(frame, "Default " .. Gui.number(defaultStep), {
		Name = "Reset",
		Position = UDim2.fromOffset(12, 78),
		Size = UDim2.fromOffset(112, 26),
		TextSize = 11,
		ZIndex = 81,
	})
	reset:SetAttribute("Hint", "Reset to " .. Gui.number(defaultStep))

	local step = initial
	local openingStep, lastOwned = initial, initial

	local function current(): number
		return if read then read() else step
	end

	local function paint(n: number)
		step = n
		value.Text = Format.display(step)
		knob.Position = UDim2.new(math.clamp((step * 100 - 1) / 19, 0, 1), 0, 0, 12)
	end

	local function setStep(n: number)
		if frame.Visible and current() ~= lastOwned then
			openingStep = current()
		end

		paint(math.clamp(math.round(n * 1000), 10, 200) / 1000)
		lastOwned = step
		preview(step)
	end

	local function close(cancel: boolean?)
		if not frame.Visible then
			return
		end

		input:finish(cancel == true)
		frame.Visible = false

		if current() == lastOwned then
			if cancel then
				setStep(openingStep)
			end

			save(step)
		else
			paint(current())
		end
	end

	local place: () -> ()
	local function open()
		if frame.Visible then
			return
		end

		input:finish(true)
		paint(current())
		openingStep, lastOwned = step, step
		frame.Visible = true
		place()
	end

	place = function()
		if not frame.Visible then
			return
		end

		if
			not button.Parent
			or not button.Visible
			or PanelScale.logicalSize(root).X < 64
			or PanelScale.logicalSize(root).Y < 32
		then
			close(true)
			return
		end

		local factor = PanelScale.scaleOf(frame) / PanelScale.scaleOf(root)
		local p = (PanelScale.logicalPosition(button, root)) / factor
		local rect = Placement.calculate(PanelScale.logicalSize(root) / factor, {
			x = p.X - 224 + PanelScale.logicalSize(button).X / factor,
			y = p.Y,
			width = PanelScale.logicalSize(button).X / factor,
			height = PanelScale.logicalSize(button).Y / factor,
		}, Vector2.new(224, 112))

		frame.Position, frame.Size =
			UDim2.fromOffset(rect.x * factor, rect.y * factor), UDim2.fromOffset(rect.width, rect.height)

		local compact = rect.width < 224
		reset.Position, reset.Size =
			UDim2.fromOffset(12, 78),
			if compact then UDim2.new(0.5, -16, 0, 26) else UDim2.fromOffset(112, 26)

		ok.Position, ok.Size =
			if compact then UDim2.new(0.5, 4, 0, 78) else UDim2.fromOffset(142, 78),
			if compact then UDim2.new(0.5, -16, 0, 26) else UDim2.fromOffset(70, 26)
	end

	PopupScale.attach(frame, input.root, scope, place, Vector2.new(224, 112))
	scope:track(frame:GetPropertyChangedSignal("Visible"):Connect(place))
	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(place))
	scope:track(button:GetPropertyChangedSignal("AbsolutePosition"):Connect(place))
	scope:track(button:GetPropertyChangedSignal("Visible"):Connect(place))

	scope:track(button.Destroying:Connect(function()
		close(true)
	end))

	local function updatePointer()
		if current() ~= lastOwned then
			input:finish(true)
			paint(current())
			return
		end

		local p = input:position(track)
		setStep(
			(1 + math.round(math.clamp(p.X / math.max(1, PanelScale.logicalSize(track).X), 0, 1) * 19)) / 100
		)
	end

	local function beginHold(event: InputObject): boolean
		if
			not frame.Visible
			or not Input.isButton(event, "Right")
			or input:isBlocked(event, frame)
			or not input:claimPress(event)
		then
			return false
		end

		local chosen = false
		input:begin(event, root, function()
			if input:inside(track) then
				chosen = true
				updatePointer()
			end
		end, function(cancel)
			local inside = input:inside(track)
			if cancel or (chosen and not inside) then
				close(true)
			elseif inside then
				updatePointer()
				close(false)
			end
		end, true)

		return true
	end

	local function press(event: InputObject)
		if
			not frame.Visible
			or event.UserInputType ~= Enum.UserInputType.MouseButton1
			or input:isBlocked(event, frame)
			or not input:claimPress(event)
		then
			return
		end

		input:finish(true)

		if current() ~= lastOwned then
			paint(current())
			openingStep, lastOwned = step, step
		end

		local before = step
		input:begin(event, track, function()
			updatePointer()
		end, function(cancel)
			if current() ~= lastOwned then
				paint(current())
			elseif cancel then
				setStep(before)
			else
				save(step)
			end
		end, true)

		updatePointer()
	end

	scope:track(track.InputBegan:Connect(press))
	scope:track(knob.InputBegan:Connect(press))

	scope:track(ok.Activated:Connect(function()
		close(false)
	end))

	scope:track(reset.Activated:Connect(function()
		setStep(defaultStep)
	end))

	scope:track(input.widget.WindowFocusReleased:Connect(function()
		close(true)
	end))

	scope:track(frame.Destroying:Connect(function()
		input:finish(true)
	end))

	setStep(initial)
	local wheelEntry = nil

	if input.wheel then
		local before = initial
		wheelEntry = input.wheel.attach({ button, value }, {
			showHoverStroke = false,

			steps = function()
				return WheelSteps.get("Snap")
			end,

			read = current,

			clamp = function(n)
				return math.clamp(n, 0.01, 0.2)
			end,

			begin = function()
				before = current()
				lastOwned = before
				return true
			end,

			valid = function()
				return current() == lastOwned
			end,

			change = function(n)
				setStep(n)
				return true
			end,

			finish = function(cancel)
				if current() == lastOwned then
					if cancel then
						paint(before)
						lastOwned = before
						preview(before)
					else
						save(step)
					end
				else
					paint(current())
				end
			end,

			format = function(n)
				return "Snap " .. Format.display(n)
			end,
		}, scope)
	end

	return {
		wheel = wheelEntry,
		frame = frame,
		open = open,
		close = close,
		setStep = setStep,

		sync = function()
			local observed = current()
			if observed ~= lastOwned then
				paint(observed)
				openingStep, lastOwned = step, step
			end
		end,

		press = press,
		beginHold = beginHold,

		key = function(name: string): boolean
			if not frame.Visible or (name ~= "Escape" and name ~= "Return" and name ~= "KeypadEnter") then
				return false
			end

			close(name == "Escape")
			return true
		end,

		getStep = function()
			return step
		end,

		ok = ok,
		reset = reset,
	}
end

return Snap
