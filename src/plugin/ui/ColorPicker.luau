--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local FieldOutline = require(script.Parent.FieldOutline)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Numeric = require(script.Parent.NumericControl)
local WheelSteps = require(script.Parent.WheelSteps)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)
local Draft = require(script.Parent.TextDraft)
local Palette = require(script.Parent.SavedColorPalette)
local PopupResize = require(script.Parent.PopupResize)
local Tooltip = require(script.Parent.Tooltip)

local Picker = {}

export type RectanglePort = {
	read: () -> (Vector2, Vector2),
	write: (Vector2, Vector2) -> (),
}

function Picker.new(
	root: Frame,
	input: Input.Input,
	scope: Scope.Scope,
	change: (Color3) -> (),
	done: (boolean, Color3) -> (),
	context: (() -> Draft.Context?)?,
	palettePort: Palette.Port?,
	rectanglePort: RectanglePort?,
	dismissInvalidOutside: boolean?
)
	local offset = if palettePort then 56 else 0
	local shield = Gui.frame(root, {
		Name = "ColorModal",
		Visible = false,
		Active = true,
		InputSink = Enum.InputSink.All,
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.colors.black,
		BackgroundTransparency = 0.7,
		ZIndex = 79,
	})

	local initial = Vector2.new(280, 292 + offset)
	local shell = if rectanglePort
		then Gui.frame(root, {
			Name = "ColorPickerBounds",
			Visible = false,
			Active = true,
			Size = UDim2.fromOffset(initial.X, initial.Y),
			BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
			ZIndex = 80,
		})
		else nil

	local frame = Gui.frame(shell or root, {
		Name = "ColorPicker",
		Visible = false,
		Active = true,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(280, 292 + offset),
		ZIndex = 80,
	})
	frame:SetAttribute("PFXWheelOwner", "Color")

	Gui.corner(shell or frame, 6)
	Gui.stroke(shell or frame, Gui.tint("border", Gui.colors.border))
	input:addModal(shield, shell or frame)

	local sizing: typeof(PopupResize.new(root, frame, scope, input, function()
		return initial
	end, function() end))? =
		nil

	-- Scales the contents with the resizable shell around them.
	local function followShell(outer: Frame, port: RectanglePort)
		frame.BackgroundTransparency = 1
		local transform = Instance.new("UIScale")
		transform.Name, transform.Parent = "ColorContentsScale", frame

		local function layout()
			local dimensions = outer.Size
			local factor =
				math.max(0.01, math.min(dimensions.X.Offset / initial.X, dimensions.Y.Offset / initial.Y))

			PanelScale.invalidate()
			transform.Scale = factor
		end

		local resize = PopupResize.new(
			root,
			outer,
			scope,
			input,
			function()
				local size = port.read()
				return if size.X > 0 and size.Y > 0 then size else initial
			end,
			port.write,
			function()
				local _, position = port.read()
				return position
			end,
			nil,
			initial * 0.75
		)

		sizing = resize
		local handle = resize.handles.Move
		handle.Name, handle.Visible = "MoveColorPicker", false
		scope:track(outer:GetPropertyChangedSignal("Size"):Connect(layout))
		layout()
	end

	if shell and rectanglePort then
		followShell(shell, rectanglePort)
	end

	local errorLabel = Gui.label(frame, {
		Name = "DraftError",
		Text = "",
		TextSize = 10,
		TextColor3 = Gui.colors.curve,
		Position = UDim2.fromOffset(12, 277 + offset),
		Size = UDim2.fromOffset(256, 14),
		ZIndex = 82,
	})

	local color = Gui.colors.white
	local hue, saturation, value = 0, 0, 1
	local boxes: { TextBox } = {}
	local drafts: { any } = {}
	local settle: () -> boolean

	-- The square that chooses saturation and value.
	local function addColorField(): (Frame, Frame, UIGradient)
		local sv = Gui.frame(frame, {
			Name = "SaturationValue",
			Position = UDim2.fromOffset(12, 46 + offset),
			Size = UDim2.fromOffset(220, 100),
			BackgroundColor3 = Gui.colors.white,
			ZIndex = 81,
			Active = true,
		})

		local white = Instance.new("UIGradient")
		white.Color = ColorSequence.new(Gui.colors.white, Color3.fromHSV(0, 1, 1))
		white.Parent = sv

		local shade =
			Gui.frame(sv, { Size = UDim2.fromScale(1, 1), BackgroundColor3 = Gui.colors.black, ZIndex = 82 })

		local dark = Instance.new("UIGradient")
		dark.Rotation = 90
		dark.Transparency =
			NumberSequence.new({ NumberSequenceKeypoint.new(0, 1), NumberSequenceKeypoint.new(1, 0) })
		dark.Parent = shade

		local cursor = Gui.frame(sv, {
			Size = UDim2.fromOffset(6, 6),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundTransparency = 1,
			ZIndex = 84,
		})
		Gui.stroke(cursor, Gui.colors.text, 2)
		Gui.corner(cursor, 3)

		return sv, cursor, white
	end

	local sv, cursor, white = addColorField()

	-- The strip that chooses the hue.
	local function addHueBar(): (Frame, Frame)
		local hueBar = Gui.frame(frame, {
			Name = "Hue",
			Position = UDim2.fromOffset(244, 46 + offset),
			Size = UDim2.fromOffset(22, 100),
			BackgroundColor3 = Gui.colors.white,
			ZIndex = 81,
			Active = true,
		})

		local hueMarker = Gui.frame(hueBar, {
			Name = "HueMarker",
			Size = UDim2.new(1, 0, 0, 1),
			AnchorPoint = Vector2.new(0, 0.5),
			BackgroundColor3 = Gui.colors.white,
			BackgroundTransparency = 0.25,
			Interactable = false,
			ZIndex = 84,
		})
		hueMarker:SetAttribute("PFXUserColor", true)

		local hueGradient = Instance.new("UIGradient")
		hueGradient.Rotation = 90
		local huePoints = {}

		for i = 0, 6 do
			table.insert(huePoints, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(i / 6, 1, 1)))
		end

		hueGradient.Color = ColorSequence.new(huePoints)
		hueGradient.Parent = hueBar

		return hueBar, hueMarker
	end

	local hueBar, hueMarker = addHueBar()

	local hueParts = { "R", "G", "B" }
	local oldSwatch = Gui.frame(frame, {
		Name = "Old",
		Position = UDim2.fromOffset(12, 152 + offset),
		Size = UDim2.fromOffset(123, 20),
		ZIndex = 81,
	})
	oldSwatch:SetAttribute("PFXUserColor", true)

	local oldCaption = Gui.label(oldSwatch, {
		Text = "Old",
		Size = UDim2.fromScale(1, 1),
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextStrokeTransparency = 0.4,
		ZIndex = 82,
	})

	local swatch = Gui.button(frame, "New - drag to save", {
		Name = "New",
		Position = UDim2.fromOffset(143, 152 + offset),
		Size = UDim2.fromOffset(123, 20),
		TextSize = 10,
		TextStrokeTransparency = 0.4,
		ZIndex = 82,
	})
	swatch:SetAttribute("PFXUserColor", true)

	Tooltip.attach(swatch, "New color — Drag onto a Saved colors slot below to save it.", scope)
	sv:SetAttribute("PFXUserColor", true)
	hueBar:SetAttribute("PFXUserColor", true)

	local function captionStroke(ink: Color3): number
		return if ink.R * 0.2126 + ink.G * 0.7152 + ink.B * 0.0722 < 0.5 then 1 else 0.4
	end

	-- Outlines the words on both swatches when their color turns light.
	local function keepCaptionsReadable()
		scope:track(oldCaption:GetPropertyChangedSignal("TextColor3"):Connect(function()
			oldCaption.TextStrokeTransparency = captionStroke(oldCaption.TextColor3)
		end))

		scope:track(swatch:GetPropertyChangedSignal("TextColor3"):Connect(function()
			swatch.TextStrokeTransparency = captionStroke(swatch.TextColor3)
		end))
	end

	keepCaptionsReadable()

	local ranges = { 360, 100, 100, 255, 255, 255 }

	local function component(i: number): number
		return if i == 1
			then hue * 360
			else if i == 2
				then saturation * 100
				else if i == 3
					then value * 100
					else if hueParts[i - 3] == "R"
						then color.R * 255
						else if i == 5 then color.G * 255 else color.B * 255
	end

	local hex = Gui.textbox(frame, {
		Name = "Hex",
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.fromOffset(112, 28),
		ZIndex = 82,
	})
	FieldOutline.attach(hex, input, scope)

	local function render()
		white.Color = ColorSequence.new(Gui.colors.white, Color3.fromHSV(hue, 1, 1))
		Gui.paint(swatch, "BackgroundColor3", color)
		cursor.Position = UDim2.fromScale(saturation, 1 - value)
		hueMarker.Position = UDim2.new(0, 0, hue, 0.5 - hue)

		for i, box in boxes do
			if
				not box:IsFocused()
				and (not drafts[i] or (not drafts[i].editing() and not drafts[i].retain()))
			then
				box.Text = Gui.number(component(i))
			end
		end

		if not hex:IsFocused() and (not drafts[7] or not drafts[7].retain()) then
			hex.Text = "#" .. color:ToHex()
		end
	end

	local function publish(c: Color3)
		color = c
		hue, saturation, value = c:ToHSV()
		render()
		change(color)
	end

	local function setComponent(i: number, n: number)
		n = math.clamp(n, 0, ranges[i])

		if i <= 3 then
			if i == 1 then
				hue = n / 360
			elseif i == 2 then
				saturation = n / 100
			else
				value = n / 100
			end

			color = Color3.fromHSV(hue, saturation, value)
			render()
			change(color)
		else
			publish(
				Color3.new(
					if i == 4 then n / 255 else color.R,
					if i == 5 then n / 255 else color.G,
					if i == 6 then n / 255 else color.B
				)
			)
		end
	end

	-- Adds the field of one color component.
	local function addComponent(i: number, name: string)
		local x = 12 + ((i - 1) % 3) * 86
		local y = 178 + offset + math.floor((i - 1) / 3) * 49
		Gui.label(frame, {
			Text = name,
			Position = UDim2.fromOffset(x, y),
			Size = UDim2.fromOffset(75, 16),
			TextSize = 10,
			ZIndex = 82,
		})

		local box = Gui.textbox(frame, {
			Name = name,
			Position = UDim2.fromOffset(x, y + 17),
			Size = UDim2.fromOffset(78, 28),
			ZIndex = 82,
		})
		table.insert(boxes, box)

		local scrubbing = false
		local before = color
		local number = Numeric.attach(box, input, scope, {
			wheel = {
				showFocusStroke = true,

				steps = function()
					return WheelSteps.get("Picker")
				end,

				prepare = function()
					return frame.Visible and settle()
				end,

				valid = function()
					return frame.Visible and scrubbing
				end,
			},

			read = function()
				if not frame.Visible then
					return nil
				end

				return component(i)
			end,

			step = function()
				return 1
			end,

			beforeDrag = function()
				if drafts[i] then
					drafts[i].cancel()
				end

				box:ReleaseFocus(false)
			end,

			clamp = function(n)
				return math.clamp(n, 0, ranges[i])
			end,

			begin = function()
				before = color
				scrubbing = true
				return true
			end,

			change = function(n)
				setComponent(i, n)
				return true
			end,

			finish = function(cancel)
				if cancel then
					publish(before)
				end

				scrubbing = false
				render()
			end,
		})

		drafts[i] = Draft.bind(box, scope, function()
			return if frame.Visible and not scrubbing and context then context() else nil
		end, function(text)
			local n = Arithmetic.evaluate(text, component(i))
			if not n then
				return false
			end

			if math.abs(n - component(i)) > 1e-12 then
				setComponent(i, n)
			end

			return true
		end, function()
			return component(i)
		end)

		local typed = table.clone(number.options)
		typed.begin = function()
			before = color
			return frame.Visible
		end

		typed.finish = function(cancel)
			if cancel and frame.Visible then
				publish(before)
			end
		end

		drafts[i].enableLive(typed)
	end

	for i, name in { "H", "S", "V", "R", "G", "B" } do
		addComponent(i, name)
	end

	drafts[7] = Draft.bind(hex, scope, function()
		return if frame.Visible and context then context() else nil
	end, function(text)
		local ok, c = pcall(Color3.fromHex, text)
		if not ok then
			return false
		end

		if c ~= color then
			publish(c)
		end

		return true
	end)

	settle = function(): boolean
		for _, draft in drafts do
			if not draft.lease.cancel and not draft.commit() then
				errorLabel.Text = "Correct the invalid value or choose Cancel."
				return false
			end
		end

		for _, draft in drafts do
			draft.cancel()
		end

		for _, box in boxes do
			if box:IsFocused() then
				box:ReleaseFocus(false)
			end
		end

		if hex:IsFocused() then
			hex:ReleaseFocus(false)
		end

		return true
	end

	local palette = if palettePort
		then Palette.new(
			frame,
			swatch,
			input,
			scope,
			palettePort,
			function()
				return color
			end,
			settle,
			publish,
			function()
				return if context then context() else nil
			end,
			errorLabel
		)
		else nil

	if palette then
		palette.root.Position = UDim2.fromOffset(0, 42)
	end

	local colorDrag: InputObject? = nil

	local function close(cancel: boolean, force: boolean?): boolean
		if not frame.Visible then
			return true
		end

		for _, draft in drafts do
			if cancel then
				draft.cancel()
			elseif not draft.lease.cancel and not draft.commit() and not force then
				errorLabel.Text = "Correct the invalid value or choose Cancel."
				return false
			end
		end

		-- Native FocusLost can be deferred beyond a rebind. Completed/dismissed
		-- leases must never try to apply against that later owner.
		for _, draft in drafts do
			draft.cancel()
		end

		for _, box in boxes do
			if box:IsFocused() then
				box:ReleaseFocus(false)
			end
		end

		if hex:IsFocused() then
			hex:ReleaseFocus(false)
		end

		if palette then
			palette.cancel()
		end

		input:finish(cancel)
		frame.Visible = false

		if shell then
			shell.Visible = false
		end

		shield.Visible = false
		done(cancel, color)
		return true
	end

	local function key(event: InputObject): boolean
		if event.UserInputType ~= Enum.UserInputType.Keyboard then
			return false
		end

		-- This modal owns its keys; only content above it may block them.
		if input:isBlocked(event, frame) then
			return true
		end

		local name = event.KeyCode.Name
		if not frame.Visible or (name ~= "Escape" and name ~= "Return" and name ~= "KeypadEnter") then
			return false
		end

		input:consumeKey(event)
		close(name == "Escape")
		return true
	end

	local fields = table.clone(boxes)
	table.insert(fields, hex)

	for _, box in fields do
		scope:track(box.InputBegan:Connect(key))
		scope:track(box.FocusLost:Connect(function(enter, cause)
			if enter and frame.Visible then
				if cause then
					key(cause)
				else
					close(false)
				end
			end
		end))
	end

	local buttons: { [string]: TextButton } = {}
	local function press(e: InputObject): boolean
		if not frame.Visible or not Input.isPress(e.UserInputType) then
			return false
		end

		local bounds = shell or frame

		if input:pressConsumed(e) then
			return true
		end

		if input:modalBlocked(bounds) then
			return false
		end

		if not input:inside(bounds) then
			input:blockPress(e)

			if not close(Input.isButton(e, "Right")) and dismissInvalidOutside then
				close(true)
			end

			return true
		end

		if
			Input.isButton(e, "Right")
			and colorDrag
			and input.active
			and input.button == Enum.UserInputType.MouseButton1
			and colorDrag.UserInputState ~= Enum.UserInputState.End
			and colorDrag.UserInputState ~= Enum.UserInputState.Cancel
		then
			input:blockPress(e)
			return close(false)
		end

		local resize = sizing
		if resize and Input.isButton(e, "Left") and not input.active then
			if input:inside(sv) or input:inside(hueBar) or input:inside(swatch) then
				return false
			end

			local groups: { any } = { fields, buttons, resize.handles, if palette then palette.slots else {} }
			for _, group in groups do
				for _, control: GuiObject in group do
					if control.Visible and input:inside(control) then
						return false
					end
				end
			end

			if palette and input:inside(palette.trash) then
				return false
			end

			resize.press("Move", e)
			return resize.active()
		end

		return false
	end

	scope:track(shield.InputBegan:Connect(press))
	scope:track((shell or frame).InputBegan:Connect(press))
	local actions: { [string]: () -> boolean } = {}

	-- Adds OK or Cancel.
	local function addAction(i: number, name: string)
		local button = Gui.button(frame, name, {
			Name = name,
			Position = UDim2.fromOffset(130 + (i - 1) * 70, 8),
			Size = UDim2.fromOffset(64, 28),
			ZIndex = 82,
		})
		buttons[name] = button

		local function activate(): boolean
			return close(i == 2)
		end

		actions[name] = activate
		scope:track(button.Activated:Connect(activate))

		Tooltip.attach(
			button,
			if name == "OK"
				then "OK — Apply this color."
				else "Cancel — Close and keep the previous color.",
			scope
		)
	end

	for i, name in { "OK", "Cancel" } do
		addAction(i, name)
	end

	local function drag(surface: Frame, event: InputObject, isHue: boolean)
		if
			event.UserInputType ~= Enum.UserInputType.MouseButton1
			or not frame.Visible
			or input:isBlocked(event, surface)
			or not input:claimPress(event)
			or not settle()
		then
			return
		end

		local before = color

		local function update(p: Vector2)
			if isHue then
				hue = math.clamp(p.Y / math.max(1, PanelScale.logicalSize(surface).Y), 0, 1)
			else
				saturation = math.clamp(p.X / math.max(1, PanelScale.logicalSize(surface).X), 0, 1)
				value = 1 - math.clamp(p.Y / math.max(1, PanelScale.logicalSize(surface).Y), 0, 1)
			end

			color = Color3.fromHSV(hue, saturation, value)
			render()
			change(color)
		end

		input:begin(event, surface, function(p)
			update(p)
		end, function(cancel)
			colorDrag = nil

			if cancel then
				publish(before)
			end
		end)

		colorDrag = event
		update(input:position(surface))
	end

	local svHit = Gui.frame(sv, {
		Name = "SVHit",
		Active = true,
		InputSink = Enum.InputSink.All,
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = 85,
	})

	scope:track(svHit.InputBegan:Connect(function(e)
		drag(sv, e, false)
	end))

	scope:track(hueBar.InputBegan:Connect(function(e)
		drag(hueBar, e, true)
	end))

	return {
		typing = function()
			if hex:IsFocused() then
				return true
			end

			for _, box in boxes do
				if box:IsFocused() then
					return true
				end
			end

			return false
		end,

		frame = frame,
		bounds = shell or frame,
		shield = shield,
		sizing = sizing,
		buttons = buttons,
		actions = actions,

		settle = function()
			return settle()
		end,

		press = press,
		key = key,
		drag = drag,
		palette = palette,
		drafts = drafts,
		close = close,

		open = function(c: Color3)
			if palette then
				palette.cancel()
				palette.render()
			end

			errorLabel.Text = ""

			for _, draft in drafts do
				draft.cancel()
			end

			color = c
			Gui.paint(oldSwatch, "BackgroundColor3", c)
			hue, saturation, value = c:ToHSV()
			render()

			if shell and sizing then
				sizing.reconcile()
				shell.Visible = true
			end

			frame.Visible = true
			shield.Visible = true
		end,
	}
end

return Picker
