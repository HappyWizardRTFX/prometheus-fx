--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Input = require(script.Parent.InputAdapter)
local Scope = require(script.Parent.Scope)
local Ladder = require(script.Parent.Parent.editor.ValueLadder)
local WheelTypes = require(script.Parent.WheelTypes)
local Draft = require(script.Parent.TextDraft)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)

local Numeric = {}

export type Options = {
	read: () -> number?,
	step: () -> number,
	clamp: (number) -> number,
	begin: () -> boolean,
	change: (number) -> boolean,
	finish: (boolean) -> (),
	beforeDrag: (() -> ())?,
	caption: GuiObject?,
	-- Excludes an inert field icon from the caption's interaction surface.
	captionHit: (() -> boolean)?,
	-- Configured caption reset. An unchanged value remains inert.
	captionRight: (() -> boolean?)?,
	gestureOnly: boolean?,
	selectAllOnClick: boolean?,
	format: ((number) -> string)?,
	steps: { number }?,
	initialStep: number?,
	wheel: WheelTypes.Extra?,
	context: (() -> Draft.Context?)?,
	clickClock: (() -> number)?,
	trace: ((string, string) -> ())?,
	visualChanged: (() -> ())?,
}

export type Control = {
	pressed: boolean,
	dragging: boolean,
	press: ((InputObject, boolean?) -> ())?,
	ladder: Frame?,
	options: Options,
	wheel: WheelTypes.Entry?,
}

function Numeric.selectAll(box: TextBox, valid: (() -> boolean)?)
	if not box.TextEditable then
		return
	end

	box:CaptureFocus()
	task.defer(function()
		if box.Parent and box:IsFocused() and (not valid or valid()) then
			box.CursorPosition = #box.Text + 1
			box.SelectionStart = 1
		end
	end)
end

function Numeric.attach(box: TextBox, input: Input.Input, scope: Scope.Scope, options: Options)
	local tooltip = require(script.Parent.Tooltip)

	-- The wheel controller paints the live Highlight for hover and focus.
	-- A second, neutral tooltip stroke can cover it in either draw order.
	if input.wheel and options.wheel then
		box:SetAttribute("HintOnly", true)
	end

	tooltip.gestures(box, "NumberField", box.Name, scope)

	if options.caption then
		options.caption:SetAttribute("HintOnly", true)
		tooltip.gestures(options.caption, "NumberCaption", options.caption.Name, scope)
	end

	scope:addCleanup(function()
		tooltip.suppress(box, false)
	end)

	local steps = options.steps or Ladder.steps
	local state: Control = { pressed = false, dragging = false, press = nil, ladder = nil, options = options }
	local lastLeftAt, lastLeftPoint, lastLeftContext = -math.huge, Vector2.zero, nil :: Draft.Context?
	local pressSequence = 0

	local function sameContext(a: Draft.Context?, b: Draft.Context?): boolean
		if not options.context then
			return true
		end

		return a ~= nil
			and b ~= nil
			and a.owner == b.owner
			and a.epoch == b.epoch
			and a.revision == b.revision
			and a.keyId == b.keyId
			and a.owner ~= nil
			and not a.owner.closed
	end

	local overlay = assert(input.root.Parent, "Numeric overlay requires a mounted widget") :: GuiBase2d
	local shield = Gui.button(overlay, "", {
		Name = "NumericCapture",
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 109,
		Visible = false,
		Active = true,
		AutoButtonColor = false,
	})

	local ladder = Gui.frame(overlay, {
		Name = "NumericLadder",
		BackgroundTransparency = 1,
		Visible = false,
		Active = true,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Size = UDim2.fromOffset(Ladder.width, #steps * Ladder.rowHeight + 2),
		ZIndex = 110,
	})
	Gui.corner(ladder, 6)

	state.ladder = ladder
	scope:own(shield)
	scope:own(ladder)

	local backdrop = Gui.frame(ladder, {
		Name = "Backdrop",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.colors.white,
		BackgroundTransparency = 0.3,
		Interactable = false,
		ZIndex = 110,
	})
	Gui.corner(backdrop, 6)

	local shading = Instance.new("UIGradient")
	shading.Rotation, shading.Parent = 90, backdrop
	local outline = Gui.stroke(ladder, Gui.tint("curve", Gui.colors.curve))
	outline.BorderStrokePosition = Enum.BorderStrokePosition.Inner

	local selected = 1
	local rowHeight = Ladder.rowHeight
	local function paintSelection()
		local base = ladder.BackgroundColor3
		local active = base:Lerp(outline.Color, 0.28)

		-- One paint surface keeps the same alpha through the highlighted row.
		local top = (1 + (selected - 1) * rowHeight) / ladder.Size.Y.Offset
		local bottom = (1 + selected * rowHeight) / ladder.Size.Y.Offset
		local keys = { ColorSequenceKeypoint.new(0, if selected == 1 then active else base) }

		if selected > 1 then
			table.insert(keys, ColorSequenceKeypoint.new(top - 0.0001, base))
			table.insert(keys, ColorSequenceKeypoint.new(top, active))
		end

		if selected < #steps then
			table.insert(keys, ColorSequenceKeypoint.new(bottom, active))
			table.insert(keys, ColorSequenceKeypoint.new(bottom + 0.0001, base))
		end

		table.insert(keys, ColorSequenceKeypoint.new(1, if selected == #steps then active else base))
		shading.Color = ColorSequence.new(keys)
	end

	scope:track(ladder:GetPropertyChangedSignal("BackgroundColor3"):Connect(paintSelection))
	scope:track(outline:GetPropertyChangedSignal("Color"):Connect(paintSelection))
	paintSelection()

	local rows = {}

	for i, step in steps do
		table.insert(
			rows,
			Gui.label(ladder, {
				Text = Gui.number(step),
				Position = UDim2.fromOffset(1, 1 + (i - 1) * Ladder.rowHeight),
				Size = UDim2.fromOffset(Ladder.width - 2, Ladder.rowHeight),
				TextXAlignment = Enum.TextXAlignment.Center,
				ZIndex = 111,
			})
		)
	end

	local function press(event: InputObject, caption: boolean?)
		if input.state == "Wheel" and Input.isPress(event.UserInputType) then
			input:finish(false)
		end

		if input:isBlocked(event, box) then
			return
		end

		if caption and options.captionHit and not options.captionHit() then
			return
		end

		if
			input.active and ((input.button ~= nil and input.button ~= event.UserInputType) or state.pressed)
		then
			return
		end

		local clickContext = if options.context then options.context() else nil
		local sequence = pressSequence + 1
		local function canSelect(): boolean
			return sequence == pressSequence
				and sameContext(clickContext, if options.context then options.context() else nil)
		end

		local middle = input:matches("stepLadder", event, "drag", if caption then options.caption else box)

		if
			input:matches(
				if caption then "resetValue" else "allText",
				event,
				nil,
				if caption then options.caption else box
			)
		then
			lastLeftAt = -math.huge
			pressSequence = sequence
			input:finish(false)

			if caption then
				if options.captionRight then
					options.captionRight()
				end

				input:blockPress(event)
				return
			end

			if options.read() ~= nil then
				Numeric.selectAll(box, canSelect)
				input:blockPress(event)
			end

			return
		end

		if caption and not middle then
			return
		end

		if not box.TextEditable and not options.gestureOnly then
			return
		end

		if not middle and event.UserInputType ~= Enum.UserInputType.MouseButton1 then
			return
		end

		local value = options.read()
		if not value then
			return
		end

		local pressedAt = if options.clickClock then options.clickClock() else os.clock()
		local start = input:position(box)
		local canDoubleClick = not middle
			and pressedAt - lastLeftAt <= 0.28
			and (start - lastLeftPoint).Magnitude <= 4
			and sameContext(lastLeftContext, clickContext)

		lastLeftAt = -math.huge
		pressSequence = sequence
		input:finish(true)

		local lease = if options.context then options.context() else nil
		local function current(): boolean
			if not options.context then
				return true
			end

			local now = options.context()
			local reason = if not lease
				then "Lease missing"
				elseif not now then "Context missing"
				elseif now.owner ~= lease.owner then "Owner changed"
				elseif now.epoch ~= lease.epoch then "Epoch changed"
				elseif now.revision ~= lease.revision then "Revision changed"
				elseif now.keyId ~= lease.keyId then "Field changed"
				elseif not now.owner then "Owner missing"
				elseif now.owner.closed then "Owner closed"
				else "Current"

			if options.trace then
				options.trace("Numeric.current", reason)
			end

			return reason == "Current"
		end

		local editable = box.TextEditable
		state.pressed = true

		if options.visualChanged then
			options.visualChanged()
		end

		local previous = 0
		local remainder = 0
		local model: Ladder.Model? = nil
		local function highlight()
			local selectedRow = if model then model.selected else 1
			if selected ~= selectedRow then
				selected = selectedRow
				paintSelection()
			end

			for i, label in rows do
				local highlighted = model ~= nil and i == model.selected
				label.TextColor3 = if highlighted then Gui.colors.curve else Gui.colors.muted
				Gui.textMinimum(label, if highlighted then 4.5 else 3)
				label.BackgroundTransparency = 1
			end
		end

		if middle then
			local p = input:position(overlay)
			local m =
				Ladder.new(p, PanelScale.logicalSize(overlay), options.step(), steps, options.initialStep)
			model = m
			rowHeight = m.rowHeight
			ladder.Size = UDim2.fromOffset(m.width, #steps * rowHeight + 2)

			for i, label in rows do
				label.Position = UDim2.fromOffset(1, 1 + (i - 1) * rowHeight)
				label.Size = UDim2.fromOffset(m.width - 2, rowHeight)
			end

			selected = m.selected
			paintSelection()
			ladder.Position = UDim2.fromOffset(m.position.X, m.position.Y - 1)
			ladder.Visible = true
			shield.Visible = true
			box:SetAttribute("NumericCapture", true)
			box.TextEditable = false

			-- No hint may appear while the step ladder is held.
			tooltip.suppress(box, true)
			highlight()
		end

		local function move(position: Vector2, delta: Vector2)
			if not current() then
				input:finish(true)
				return
			end

			local amount: number

			if model then
				amount = model.update(PanelScale.mapPoint(position, box, overlay))
				highlight()
			else
				remainder += delta.X - previous
				previous = delta.X
				local ticks = if remainder >= 0 then math.floor(remainder / 4) else math.ceil(remainder / 4)
				remainder -= ticks * 4
				amount = ticks * options.step()
			end

			if amount == 0 then
				return
			end

			if not state.dragging then
				if options.beforeDrag then
					options.beforeDrag()
				end

				if not options.begin() then
					input:finish(true)
					return
				end

				state.dragging = true

				if options.visualChanged then
					options.visualChanged()
				end

				lastLeftAt = -math.huge

				if input.active and input.cursor then
					input.cursor.start()
				end
			end

			local candidate =
				options.clamp(Arithmetic.cleanStep((value :: number) + amount, value :: number, amount))
			if options.change(candidate) then
				lease = if options.context then options.context() else nil
				value = candidate
				box.Text = if options.format then options.format(candidate) else Gui.number(candidate)
			end
		end

		input:begin(event, box, move, function(cancel)
			local position = input:position(box)
			local delta = position - start

			-- The button can release between two Heartbeats. Apply its last
			-- horizontal movement before deciding whether this was a click.
			if not cancel and not middle and math.abs(delta.X) >= 4 and current() then
				move(position, delta)
			end

			local stationary = not cancel and not middle and not state.dragging and delta.Magnitude < 4
			ladder.Visible = false
			shield.Visible = false

			if middle then
				box:SetAttribute("NumericCapture", nil)
				box.TextEditable = editable
				tooltip.suppress(box, false)
			end

			state.pressed = false
			if state.dragging then
				options.finish(cancel)
			end

			state.dragging = false

			if options.visualChanged then
				options.visualChanged()
			end

			if stationary and canSelect() then
				if canDoubleClick or options.selectAllOnClick then
					Numeric.selectAll(box, canSelect)
				else
					lastLeftAt, lastLeftPoint, lastLeftContext = pressedAt, start, clickContext

					if
						not caption
						and box.TextEditable
						and not options.gestureOnly
						and not box:IsFocused()
					then
						box:CaptureFocus()
					end
				end
			end
		end, true)

		if middle then
			if options.beforeDrag then
				options.beforeDrag()
			end

			if input.cursor then
				input.cursor.start()
			end
		end
	end

	scope:track(box.InputBegan:Connect(function(event)
		press(event)
	end))

	if options.caption then
		scope:track(options.caption.InputBegan:Connect(function(event)
			press(event, true)
		end))
	end

	scope:track(box.Destroying:Connect(function()
		shield.Visible = false
		ladder.Visible = false

		if input.activeSurface == box then
			input:finish(true)

			if input.cursor then
				input.cursor.stop()
			end
		end
	end))

	state.press = press

	if input.wheel and options.wheel then
		local extra = options.wheel
		local targets: { GuiObject } = { box }

		if options.caption and extra.caption ~= false then
			table.insert(targets, options.caption)
		end

		state.wheel = input.wheel.attach(targets, {
			read = options.read,
			begin = options.begin,

			change = function(n)
				return if extra.change then extra.change(n) else options.change(n)
			end,

			finish = options.finish,

			clamp = function(n)
				return if extra.clamp then extra.clamp(n) else options.clamp(n)
			end,

			steps = extra.steps,
			hoverColor = extra.hoverColor,
			showFocusStroke = extra.showFocusStroke,
			showBadge = extra.showBadge,
			prepare = extra.prepare,
			valid = extra.valid,
			pending = extra.pending,
			format = options.format,
		}, scope)
	end

	return state
end

return Numeric
