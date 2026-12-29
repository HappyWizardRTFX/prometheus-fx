--!strict
local Gui = require(script.Parent.Gui)
local Theme = require(script.Parent.ThemeRegistry)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Scale = require(script.Parent.PanelScale)
local PopupResize = require(script.Parent.PopupResize)
local PopupScale = require(script.Parent.PopupScale)
local Palette = require(script.Parent.SavedColorPalette)
local Picker = require(script.Parent.ColorPicker)
local ColorMath = require(script.Parent.Parent.editor.ColorMath)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Lines = require(script.Parent.Parent.editor.PathLines)
local pathWeights = require(script.Parent.Parent.editor.PathModel).thickness

local PathsPopover = {}

export type Values = {
	pathLines: number,
	pathThickness: number,
	pathColor: string,
	pathCustom: string?,
}

export type Ports = {
	read: () -> Values,
	preview: (Values?) -> (),
	commit: (Values, Values, string) -> boolean,
	count: () -> (number?, boolean),
	particle: () -> (ColorSequence?, Instance?, RBXScriptSignal?),
	on: () -> boolean,
	toggle: () -> boolean,
	enable: () -> (),
	accent: () -> Color3,
	beforeOpen: () -> (),
	anchor: (() -> GuiObject)?,
	hint: (GuiObject, string) -> (),
	palette: Palette.Port,
	rectangle: Picker.RectanglePort,
	pathRectangle: Picker.RectanglePort,
}

local width, height = 248, 310
local minimum = Vector2.new(216, 292)
local thicknessNames = { "Thin", "Normal", "Bold", "Heavy" }

-- Preserve the existing numeric color actions while putting Axes before Custom on screen.
local modes = { "Theme", "Particle", "Custom", "Axes" }
local white = Gui.colors.white

local axesSwatch = ColorSequence.new({
	ColorSequenceKeypoint.new(0, ColorMath.axisDirection(Vector3.xAxis)),
	ColorSequenceKeypoint.new(0.5, ColorMath.axisDirection(Vector3.yAxis)),
	ColorSequenceKeypoint.new(1, ColorMath.axisDirection(Vector3.zAxis)),
})

local function same(a: Values, b: Values): boolean
	return a.pathLines == b.pathLines
		and a.pathThickness == b.pathThickness
		and a.pathColor == b.pathColor
		and a.pathCustom == b.pathCustom
end

function PathsPopover.new(
	root: Frame,
	anchor: TextButton,
	input: Input.Input,
	scope: Scope.Scope,
	ports: Ports
)
	local shield = Gui.frame(root, {
		Name = "PathsShield",
		Visible = false,
		Active = true,
		InputSink = Enum.InputSink.All,
		BackgroundTransparency = 1,
		Size = UDim2.fromScale(1, 1),
		ZIndex = 79,
	})

	local frame = Gui.frame(root, {
		Name = "PathsPopover",
		Visible = false,
		Active = true,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		BackgroundTransparency = 0,
		Size = UDim2.fromOffset(width, height),

		ZIndex = 80,
	})
	Gui.corner(frame, 6)
	Gui.stroke(frame, Gui.tint("border", Gui.colors.border))

	input:addModal(shield, frame)
	local opening, lastOwned = ports.read(), ports.read()
	local draft: Values? = nil
	local paint = function() end
	local function preview(value: Values?)
		draft = value
		ports.preview(value)
		paint()
	end

	local function commit(card: boolean, before: Values, value: Values, title: string): boolean
		if same(value, before) then
			preview(nil)
			return true
		end

		if not card and not same(before, lastOwned) then
			opening = before
		end

		local ok = ports.commit(before, value, title)
		if ok and not card then
			ports.enable()
			lastOwned = ports.read()
		end

		preview(nil)
		return ok
	end

	local pickerBefore: Values? = nil
	local pickerCard, attempted = false, false

	local function withColor(before: Values, color: Color3): Values
		local value = table.clone(before)
		value.pathColor, value.pathCustom = "Custom", "#" .. string.upper(color:ToHex())
		return value
	end

	local picker = Picker.new(root, input, scope, function(color)
		local before = pickerBefore
		if before then
			if not attempted and not pickerCard then
				attempted = true
				ports.enable()
			end

			preview(withColor(before, color))
		end
	end, function(cancel, color)
		local before = pickerBefore
		pickerBefore = nil

		if not cancel and before then
			commit(pickerCard, before, withColor(before, color), "Paths color")
		else
			preview(nil)
		end
	end, nil, ports.palette, ports.rectangle, true)

	for _, object in { picker.shield, picker.bounds } do
		object.ZIndex += 20

		local function raise(child: Instance)
			if child:IsA("GuiObject") and child.ZIndex < 100 then
				child.ZIndex += 20
			end
		end

		for _, child in object:GetDescendants() do
			raise(child)
		end

		scope:track(object.DescendantAdded:Connect(raise))
	end

	local function controls(parent: GuiObject, card: boolean)
		local z = if card then 93 else 81
		local function label(name: string, y: number, extra: any?): TextLabel
			local props: { [string]: any } = {
				Name = name,
				Text = name,
				Position = UDim2.fromOffset(10, y),
				Size = UDim2.new(1, -20, 0, 18),
				TextSize = 12,
				TextColor3 = Gui.colors.muted,
				TextTruncate = Enum.TextTruncate.AtEnd,
				ZIndex = z,
			}

			for key, value in extra or {} do
				props[key] = value
			end

			return Gui.label(parent, props)
		end

		local function change(field: string, value: any, title: string): boolean
			local before = ports.read()
			local after: any = table.clone(before)
			after[field] = value

			return commit(card, before, after, title)
		end

		label("Particle paths", 6, {
			TextSize = 13,
			TextColor3 = Gui.colors.text,
			TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(10, 6),
			Size = UDim2.new(1, if card then -102 else -60, 0, 22),
		})

		local paintToggle = function(_tint: Theme.ColorRef) end

		if not card then
			local button = Gui.button(parent, "", {
				Name = "OnOff",
				Position = UDim2.new(1, -40, 0, 7),
				Size = UDim2.fromOffset(30, 16),
				ZIndex = z,
				AutoButtonColor = false,
			})
			Gui.corner(button, 8)

			local stroke = Gui.stroke(button, Gui.tint("border", Gui.colors.border))
			local knob = Gui.frame(
				button,
				{ Name = "Knob", Size = UDim2.fromOffset(12, 12), ZIndex = z + 1, Interactable = false }
			)
			Gui.corner(knob, 6)

			scope:track(button.Activated:Connect(ports.toggle))
			Registry.tag(button, "Emitter.TogglePaths")

			paintToggle = function(tint)
				local active = ports.on()
				Gui.paint(
					button,
					"BackgroundColor3",
					if active then tint else Gui.tint("buttonFill", Gui.colors.button)
				)

				Gui.paint(
					knob,
					"BackgroundColor3",
					if active then Gui.tint("onAccent", Gui.colors.onAccent) else Gui.colors.muted
				)

				knob.Position = UDim2.fromOffset(if active then 16 else 2, 2)
				stroke.Enabled = not active
			end
		end

		local y = if card then 36 else 34
		label("Lines", y, { Size = UDim2.fromOffset(44, 18) })

		local current = label("LinesValue", y, {
			Text = "",
			Position = UDim2.fromOffset(54, y),
			Size = UDim2.new(1, -64, 0, 18),
			TextColor3 = Gui.colors.text,
			TextXAlignment = Enum.TextXAlignment.Right,
		})

		local track = Gui.frame(parent, {
			Name = "LinesSlider",
			Active = true,
			Position = UDim2.fromOffset(if card then 16 else 14, if card then 54 else 52),
			Size = UDim2.new(1, if card then -32 else -28, 0, 24),
			BackgroundTransparency = 1,
			ZIndex = z,
		})

		Gui.frame(track, {
			Interactable = false,
			Position = UDim2.fromOffset(0, 11),
			Size = UDim2.new(1, 0, 0, 2),
			BackgroundColor3 = Gui.tint("border", Gui.colors.border),
			ZIndex = z,
		})

		for step = 0, 8 do
			local auto = step == 4
			Gui.frame(track, {
				Interactable = false,
				Position = UDim2.new(step / 8, 0, 0, if auto then 5 else 8),
				Size = if auto then UDim2.fromOffset(2, 14) else UDim2.fromOffset(1, 8),
				BackgroundColor3 = if auto then Gui.tint("accent", Gui.colors.accent) else Gui.colors.dim,
				ZIndex = z,
			})
		end

		local thumb = Gui.frame(track, {
			Name = "Knob",
			Active = true,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(9, 18),
			BackgroundColor3 = Gui.tint("selectedStroke", Gui.colors.accent),
			ZIndex = z + 1,
		})
		Gui.corner(thumb, 3)

		thumb:SetAttribute("PFXControlKind", "Knob")
		local below = if card then 84 else 82

		for i, name in { "Min", "Auto", tostring(Lines.maximum) } do
			label(name, below, {
				Position = UDim2.new(
					(i - 1) * 0.5,
					if i == 1 then 14 elseif i == 2 then -24 else -62,
					0,
					below
				),
				Size = UDim2.fromOffset(48, 12),
				TextSize = 10,
				TextColor3 = if i == 2 then Gui.colors.accent else Gui.colors.dim,
				TextXAlignment = if i == 1
					then Enum.TextXAlignment.Left
					elseif i == 2 then Enum.TextXAlignment.Center
					else Enum.TextXAlignment.Right,
			})
		end

		local function drag(event: InputObject)
			if
				not Input.isButton(event, "Left")
				or input:isBlocked(event, track)
				or not input:claimPress(event)
			then
				return
			end

			input:finish(true)
			local before, enabled = ports.read(), false
			local value = table.clone(before)
			local function update()
				local x = math.clamp(input:position(track).X / math.max(1, Scale.logicalSize(track).X), 0, 1)
				local nextLines = Lines.fromSlider(x)
				if nextLines ~= value.pathLines then
					if not card and not enabled then
						enabled = true
						ports.enable()
					end

					value.pathLines = nextLines
					preview(value)
				end
			end

			input:begin(event, track, update, function(cancel)
				if cancel then
					preview(nil)
				else
					commit(card, before, value, "Paths lines")
				end
			end, true)

			update()
		end

		scope:track(track.InputBegan:Connect(drag))
		scope:track(thumb.InputBegan:Connect(drag))

		local function chooseColor(index: number): boolean
			local mode = modes[index]
			local before = ports.read()
			if mode == "Custom" and (before.pathColor == "Custom" or not before.pathCustom) then
				pickerBefore, pickerCard, attempted = before, card, false
				picker.open(
					if before.pathCustom then ColorMath.fromSavedHex(before.pathCustom) else ports.accent()
				)

				return true
			end

			return change("pathColor", mode, "Paths color")
		end

		local function thickness(index: number): boolean
			return change("pathThickness", index, "Paths thickness")
		end

		local paints: { (Values, Theme.ColorRef) -> () } = {}
		local function chips(names: { string }, at: number, h: number, color: boolean)
			local columns = if color then 2 else #names
			local margin, gap = if card then 12 else 10, 6
			local inset = (2 * margin + (columns - 1) * gap) / columns
			local buttons: { [string]: TextButton } = {}
			local options: { Registry.Option } = {}
			local command = if color then "Settings.Choice.PathsColor" else "Settings.Choice.PathsThickness"

			for i, name in names do
				local slot = if name == "Axes" then 3 elseif name == "Custom" then 4 else i
				local column, row = (slot - 1) % columns, math.floor((slot - 1) / columns)
				local button = Gui.button(parent, "", {
					Name = name,
					Position = UDim2.new(
						column / columns,
						margin + column * (gap - inset),
						0,
						at + row * (h + gap)
					),
					Size = UDim2.new(1 / columns, -inset, 0, h),
					ZIndex = z,
					AutoButtonColor = false,
				})
				Gui.corner(button, 4)

				buttons[name] = button
				options[slot] = { value = name, title = name }

				if not card then
					Registry.tag(button, command, name)
				end

				local stroke = Gui.stroke(button, Gui.tint("accent", Gui.colors.accent))
				local sample = Gui.frame(button, {
					Name = "Swatch",
					Interactable = false,
					ZIndex = z + 1,
					Position = if color then UDim2.new(0, 7, 0.5, 0) else UDim2.new(0.5, 0, 0, 14),
					AnchorPoint = if color then Vector2.new(0, 0.5) else Vector2.new(0.5, 0.5),
					Size = if color
						then UDim2.fromOffset(if i == 3 then 12 else 11, if i == 3 then 12 else 11)
						elseif card then UDim2.fromOffset(29, pathWeights[i])
						else UDim2.new(28.5 / 46.5, 0, 0, pathWeights[i]),
				})
				Gui.corner(sample, if color and i == 3 then 2 else 6)

				local gradient: UIGradient? = nil
				local empty: UIStroke? = nil

				if name == "Theme" then
					ports.hint(button, "Theme color · Uses the current highlight color")
				elseif name == "Particle" then
					ports.hint(button, "Particle color · Follows the emitter's Color gradient over lifetime")
				end

				if name == "Particle" or name == "Axes" then
					local swatchGradient = Instance.new("UIGradient")
					swatchGradient.Parent = sample

					if name == "Axes" then
						sample.BackgroundColor3 = white
						swatchGradient.Color = axesSwatch

						ports.hint(
							button,
							"Local axes · +X red, -X cyan, +Y green, -Y magenta, +Z blue, -Z yellow"
						)
					else
						gradient = swatchGradient
					end
				elseif color and i == 3 then
					empty = Gui.stroke(sample, Gui.tint("border", Gui.colors.border))
				end

				local caption = Gui.label(button, {
					Name = "Caption",
					Text = name,
					Position = UDim2.fromOffset(if color then 19 else 0, if color then 0 else 25),
					Size = if color then UDim2.new(1, -38, 1, 0) else UDim2.new(1, 0, 0, 12),
					TextSize = if color then 11 else 10,
					TextTruncate = Enum.TextTruncate.AtEnd,
					TextXAlignment = Enum.TextXAlignment.Center,
					ZIndex = z + 1,
				})

				scope:track(button.Activated:Connect(function()
					if color then
						chooseColor(i)
					else
						thickness(i)
					end
				end))

				table.insert(paints, function(values, accent)
					local selected = if color then values.pathColor == name else values.pathThickness == i
					stroke.Enabled = selected

					Gui.paint(
						button,
						"BackgroundColor3",
						if selected
							then Gui.tint("textureSelection", Gui.colors.textureSelection)
							else Gui.tint("buttonFill", Gui.colors.button)
					)

					Gui.paint(caption, "TextColor3", if selected then Gui.colors.text else Gui.colors.muted)

					if not color then
						Gui.paint(sample, "BackgroundColor3", if selected then accent else Gui.colors.muted)
					elseif i == 1 then
						Gui.paint(sample, "BackgroundColor3", accent)
					elseif gradient then
						local sequence = ports.particle()
						gradient.Color = sequence or ColorSequence.new(white)
						sample.BackgroundColor3 = white
					elseif empty then
						local custom = values.pathCustom
						sample.BackgroundTransparency = if custom then 0 else 1
						empty.Enabled = custom == nil

						if custom then
							sample.BackgroundColor3 = ColorMath.fromSavedHex(custom)
						end

						local hint = if selected then "Change the custom color" else "Use a custom color"
						if button:GetAttribute("Hint") ~= hint then
							ports.hint(button, hint)
						end
					end
				end)
			end

			if card then
				Registry.options(
					parent,
					command,
					if color then "Paths color" else "Paths thickness",
					"Theme",
					buttons,
					options,
					function(value)
						local index = table.find(names, value)
						return index ~= nil and (if color then chooseColor(index) else thickness(index))
					end,
					function()
						local saved = ports.read()
						return if color then saved.pathColor else thicknessNames[saved.pathThickness]
					end
				)
			end
		end

		label("Thickness", if card then 106 else 100, { TextXAlignment = Enum.TextXAlignment.Center })
		chips(thicknessNames, if card then 126 else 119, 42, false)
		label("Color", if card then 180 else 169, { TextXAlignment = Enum.TextXAlignment.Center })
		chips(modes, if card then 200 else 188, 28, true)

		local reset = Gui.button(parent, "Default", {
			Name = "Default",
			Position = if card then UDim2.new(1, -82, 0, 6) else UDim2.new(0, 12, 1, -36),
			Size = if card then UDim2.fromOffset(70, 22) else UDim2.new(0.5, -16, 0, 26),
			ZIndex = z,
		})
		ports.hint(reset, "Reset Lines, Thickness and Color")

		local function default(): boolean
			local before = ports.read()
			local value = table.clone(before)
			value.pathLines, value.pathThickness, value.pathColor = Lines.auto, 2, "Theme"

			return commit(card, before, value, "Reset paths settings")
		end

		scope:track(reset.Activated:Connect(default))

		if card then
			Registry.control(
				reset,
				scope,
				"Settings.PathsDefault",
				"Reset paths settings",
				"Theme",
				nil,
				default
			)
		else
			Registry.tag(reset, "Settings.PathsDefault")
		end

		if card then
			local hint = label("PathsHint", 268, {
				Text = "Right-click Paths in the left column to change these while you look at the effect.",
				Position = UDim2.fromOffset(12, 268),
				TextXAlignment = Enum.TextXAlignment.Center,
				Size = UDim2.new(1, -24, 0, 42),
				TextSize = 11,
				TextColor3 = Gui.colors.dim,
			})

			hint.TextWrapped, hint.TextTruncate, hint.TextYAlignment =
				true, Enum.TextTruncate.None, Enum.TextYAlignment.Top
		end

		return {
			paint = function()
				local values = draft or ports.read()
				local n, limited = ports.count()

				local text = if values.pathLines == Lines.auto
					then "Auto"
					elseif values.pathLines == 0 then "Min"
					else ""

				local shown = n or (if values.pathLines == 0 then nil else values.pathLines)
				if shown then
					if text ~= "" then
						text ..= " · "
					end

					text ..= string.format(
						"%d %s%s",
						shown,
						if shown == 1 then "line" else "lines",
						if limited then " (limit)" else ""
					)
				end

				current.Text = text
				thumb.Position = UDim2.new(Lines.slider(values.pathLines), 0, 0, 12)
				local tint = Gui.tint("accent", Gui.colors.accent)
				paintToggle(tint)

				for _, update in paints do
					update(values, tint)
				end
			end,

			drag = drag,

			setLines = function(n: number)
				return Lines.valid(n) and change("pathLines", n, "Paths lines")
			end,

			thickness = thickness,
			color = chooseColor,
			default = default,
			reset = reset,
		}
	end

	local panel = controls(frame, false)
	local card: typeof(panel)? = nil
	local cardParent: Frame? = nil
	local colorTarget: Instance? = nil
	local colorConnection: RBXScriptConnection? = nil
	local function trackColor(target: Instance?, signal: RBXScriptSignal?)
		if colorTarget == target then
			return
		end

		if colorConnection then
			colorConnection:Disconnect()
		end

		colorTarget = target
		colorConnection = if signal
			then signal:Connect(function()
				paint()
			end)
			else nil
	end

	scope:addCleanup(function()
		trackColor(nil, nil)
	end)

	paint = function()
		local page = if cardParent then cardParent.Parent else nil
		local settings = if page then page:FindFirstAncestor("Settings") else nil
		local visibleCard = card ~= nil
			and page
			and page:IsA("GuiObject")
			and page.Visible
			and settings
			and settings:IsA("GuiObject")
			and settings.Visible

		if frame.Visible or visibleCard then
			local _, target, signal = ports.particle()
			trackColor(target, signal)
		else
			trackColor(nil, nil)
		end

		if frame.Visible then
			panel.paint()
		end

		if card and visibleCard then
			card.paint()
		end
	end

	local function close(cancel: boolean?)
		picker.close(true)

		if not frame.Visible then
			return
		end

		input:finish(cancel == true)
		frame.Visible, shield.Visible = false, false

		if cancel then
			local live = ports.read()
			if same(live, lastOwned) and not same(live, opening) then
				ports.commit(live, opening, "Paths settings")
			end
		end

		preview(nil)
	end

	local function outside(event: InputObject): boolean
		if not frame.Visible or picker.frame.Visible or not Input.isPress(event.UserInputType) then
			return false
		end

		if input:pressConsumed(event) then
			return true
		end

		if input:inside(frame) then
			return false
		end

		input:blockPress(event)
		close(false)
		return true
	end

	scope:track(shield.InputBegan:Connect(function(event)
		if not picker.press(event) then
			outside(event)
		end
	end))

	local ok = Gui.button(
		frame,
		"OK",
		{ Name = "OK", Size = UDim2.new(0.5, -16, 0, 26), Position = UDim2.new(0.5, 4, 1, -36), ZIndex = 81 }
	)

	scope:track(ok.Activated:Connect(function()
		close(false)
	end))

	local registry = Registry.of(ok)
	if registry then
		registry:exclude(ok, "Close paths settings", "Helper")
	end

	local function factor(): number
		return Scale.scaleOf(frame) / Scale.scaleOf(root)
	end

	local sizing = PopupResize.new(root, frame, scope, input, function()
		local size = ports.pathRectangle.read()
		return (if size.X > 0 and size.Y > 0 then size else Vector2.new(width, height)) * factor()
	end, function(size, position)
		ports.pathRectangle.write(size / factor(), position)
	end, function()
		local _, position = ports.pathRectangle.read()
		return position
	end, nil, minimum)
	sizing.handles.Move.Size = UDim2.new(1, -62, 0, 22)

	local function place()
		if not frame.Visible then
			return
		end

		local source = if ports.anchor then ports.anchor() else anchor
		if not source.Parent or not source.Visible then
			close(true)
			return
		end

		if sizing.active() then
			return
		end

		local _, saved = ports.pathRectangle.read()
		if saved.X >= 0 and saved.Y >= 0 then
			sizing.reconcile()
		else
			sizing.place(function(size)
				local edge = Scale.logicalPosition(source, root) + Scale.logicalSize(source)
				return Vector2.new(edge.X + 4 * factor(), edge.Y - size.Y)
			end)
		end
	end

	local function toggle(): boolean
		if frame.Visible then
			close(false)
		else
			ports.beforeOpen()
			opening = ports.read()
			lastOwned = opening
			frame.Visible, shield.Visible = true, true
			place()
			paint()
		end

		return true
	end

	local function press(event: InputObject): boolean
		if
			not input:matches("pathsSettings", event, "click", anchor)
			or input:isBlocked(event, if frame.Visible then frame else anchor)
			or not input:claimPress(event)
		then
			return false
		end

		return toggle()
	end

	scope:track(anchor.InputBegan:Connect(press))
	scope:track(input.widget.WindowFocusReleased:Connect(function()
		close(false)
	end))

	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(place))
	scope:track(anchor:GetPropertyChangedSignal("AbsolutePosition"):Connect(place))
	scope:track(anchor:GetPropertyChangedSignal("Visible"):Connect(place))
	PopupScale.attach(frame, input.root, scope, place, Vector2.new(width, height))

	return {
		frame = frame,
		sizing = sizing,
		picker = picker,
		close = close,
		refresh = paint,
		press = press,
		toggle = toggle,
		outside = outside,
		panel = panel,

		key = function(name: string, event: InputObject): boolean
			if picker.frame.Visible then
				return picker.key(event)
			end

			if not frame.Visible or (name ~= "Escape" and name ~= "Return" and name ~= "KeypadEnter") then
				return false
			end

			if name == "Escape" and sizing.active() then
				input:finish(true)
				return true
			end

			close(name == "Escape")
			return true
		end,

		card = function(parent: Frame)
			local made = controls(parent, true)
			card, cardParent = made, parent
			made.paint()

			return made
		end,
	}
end

return PathsPopover
