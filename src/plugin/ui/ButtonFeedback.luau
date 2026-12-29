--!strict
local Theme = require(script.Parent.ThemeRegistry)
local Ink = require(script.Parent.ThemeTokens).dark
local Scope = require(script.Parent.Scope)
local TweenService = game:GetService("TweenService")
local RunService = game:GetService("RunService")

local Feedback = {}

type InputPort = { blocked: (InputObject?, GuiObject) -> boolean }

local inputs: { [Instance]: InputPort } = setmetatable({}, { __mode = "k" }) :: any
local controls: { [GuiButton]: any } = setmetatable({}, { __mode = "k" }) :: any

function Feedback.registerInput(root: Instance, input: InputPort, scope: Scope.Scope)
	inputs[root] = input
	scope:addCleanup(function()
		inputs[root] = nil
	end)
end

local function inputFor(button: Instance): InputPort?
	local node: Instance? = button
	while node do
		if inputs[node] then
			return inputs[node]
		end

		node = node.Parent
	end

	return nil
end

function Feedback.get(button: GuiButton): any
	return controls[button]
end

local function enabled(button: GuiButton): boolean
	local port = inputFor(button)

	return button.Active
		and button.Interactable
		and button:GetAttribute("Disabled") ~= true
		and (not port or not port.blocked(nil, button))
end

function Feedback.captionHover(button: TextButton, caption: TextLabel, scope: Scope.Scope)
	local function state(hover: boolean, pressed: boolean?)
		local bright = hover and not pressed and button.Visible and enabled(button)
		Theme.paint(caption, "TextColor3", if bright then Ink.text else Ink.muted)
	end

	controls[button] = { state = state }
	scope:track(button.MouseEnter:Connect(function()
		state(true)
	end))

	scope:track(button.MouseLeave:Connect(function()
		state(false)
	end))

	scope:track(button:GetPropertyChangedSignal("Visible"):Connect(function()
		if not button.Visible then
			state(false)
		end
	end))

	scope:track(button:GetAttributeChangedSignal("Disabled"):Connect(function()
		if not enabled(button) then
			state(false)
		end
	end))

	scope:addCleanup(function()
		controls[button] = nil
	end)

	state(false)
end

function Feedback.attach(button: GuiButton, scope: Scope.Scope?, style: "Outline"?)
	if controls[button] then
		return controls[button]
	end

	local overlay = Instance.new("Frame")
	overlay.Name, overlay.Size = "Feedback", UDim2.fromScale(1, 1)
	overlay.BorderSizePixel, overlay.Interactable = 0, false
	overlay.BackgroundTransparency, overlay.ZIndex = 1, button.ZIndex
	overlay.Parent = button

	local corner = Instance.new("UICorner")

	if style == "Outline" then
		button:SetAttribute("PFXOwnHoverStroke", true)
	end

	corner.Parent = overlay
	local stroke = Instance.new("UIStroke")
	stroke.ApplyStrokeMode, stroke.Thickness, stroke.Transparency = Enum.ApplyStrokeMode.Border, 1, 1
	stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner
	stroke.Parent = overlay

	local connections: { RBXScriptConnection } = {}
	local animation: RBXScriptConnection? = nil
	local held: RBXScriptConnection? = nil
	local inside, down, closed = false, false, false
	local emitStyle, pressedPose, releaseUntil = false, false, 0
	local basePosition, baseSize = button.Position, button.Size
	local hoverStroke: UIStroke? = nil
	local diskStroke: UIStroke? = nil
	local preset = false
	local presetPreview: GuiObject? = nil

	local function pose(pressed: boolean)
		pressedPose = pressed

		if emitStyle then
			button.Size = baseSize - UDim2.fromOffset(if pressed then 2 else 0, if pressed then 2 else 0)
			button.Position = basePosition
				+ (
					if pressed
						then UDim2.fromOffset(1 - 2 * button.AnchorPoint.X, 1 - 2 * button.AnchorPoint.Y)
						else UDim2.new()
				)
		end
	end

	local function track(c: RBXScriptConnection?)
		if c then
			table.insert(connections, c)
		end
	end

	local padding: UIPadding? = nil
	local paddingScope: Scope.Scope? = nil
	local function updatePadding()
		if closed then
			return
		end

		local current = button:FindFirstChildOfClass("UIPadding")
		if current ~= padding then
			if paddingScope then
				paddingScope:destroy()
				paddingScope = nil
			end

			padding = current

			if current then
				local watcher = Scope.new()
				paddingScope = watcher

				for _, property in { "PaddingLeft", "PaddingRight", "PaddingTop", "PaddingBottom" } do
					watcher:track(current:GetPropertyChangedSignal(property):Connect(updatePadding))
				end
			end
		end

		if presetPreview then
			return
		end

		if current then
			local left, right = current.PaddingLeft.Offset, current.PaddingRight.Offset
			local top, bottom = current.PaddingTop.Offset, current.PaddingBottom.Offset
			overlay.Position = UDim2.fromOffset(-left, -top)
			overlay.Size = UDim2.new(1, left + right, 1, top + bottom)
		else
			overlay.Position, overlay.Size = UDim2.new(), UDim2.fromScale(1, 1)
		end
	end

	local radiusConnection: RBXScriptConnection? = nil
	local function watchCorner()
		if radiusConnection then
			radiusConnection:Disconnect()
			radiusConnection = nil
		end

		local source = button:FindFirstChildOfClass("UICorner")
		local function sync()
			if not presetPreview then
				corner.CornerRadius = if source then source.CornerRadius else UDim.new()
			end
		end

		if source then
			radiusConnection = source:GetPropertyChangedSignal("CornerRadius"):Connect(sync)
		end

		sync()
	end

	local function shapeChanged(child: Instance)
		if child:IsA("UIPadding") then
			updatePadding()
		elseif child:IsA("UICorner") then
			watchCorner()
		end
	end

	track(button.ChildAdded:Connect(shapeChanged))
	track(button.ChildRemoved:Connect(shapeChanged))
	watchCorner()
	updatePadding()

	local function stopTweens()
		if animation then
			animation:Disconnect()
			animation = nil
		end
	end

	local function repaint()
		Theme.paint(
			overlay,
			"BackgroundColor3",
			if emitStyle and pressedPose then Ink.black else Theme.ref("text", Ink.text)
		)

		Theme.paint(stroke, "Color", Theme.ref("accent", Ink.accent))
		local a, b = stroke.Color, button.BackgroundColor3
		if math.max(math.abs(a.R - b.R), math.abs(a.G - b.G), math.abs(a.B - b.B)) <= 0.08 then
			Theme.paint(stroke, "Color", Theme.ref("text", Ink.text))
		end
	end

	local function state(hover: boolean, pressed: boolean, animate: boolean?)
		if closed then
			return
		end

		if emitStyle and down and not pressed and animate then
			releaseUntil = os.clock() + 0.12
		end

		inside, down = hover, pressed
		stopTweens()
		local active = enabled(button) and (not preset or button.Visible)
		if not active then
			releaseUntil = 0
		end

		pose(active and (down or (emitStyle and os.clock() < releaseUntil)))
		local hovering = active and inside and not pressedPose
		local transparency = if not active or style == "Outline"
			then 1
			elseif pressedPose then 0.84
			elseif hovering then (if preset then 0.82 else if diskStroke then 0.88 else 0.92)
			else 1

		local outline = if active and pressedPose
			then 0
			elseif (preset or style == "Outline") and hovering then 0.55
			else 1

		repaint()

		if presetPreview then
			overlay.ZIndex = math.max(button.ZIndex + 1, presetPreview.ZIndex + 1)
		end

		if hoverStroke then
			hoverStroke.Enabled = hovering
		end

		if diskStroke and button:IsA("TextButton") then
			Theme.paint(button, "TextColor3", if hovering then Ink.text else Ink.muted)
			Theme.paint(
				diskStroke,
				"Color",
				if hovering then Theme.ref("text", Ink.text) else Ink.textureStroke
			)

			diskStroke.Transparency = if hovering then 0.45 else 0
		end

		if emitStyle and not down and os.clock() < releaseUntil then
			overlay.BackgroundTransparency, stroke.Transparency = transparency, outline
			animation = RunService.Heartbeat:Connect(function()
				if os.clock() >= releaseUntil then
					state(inside, false)
				end
			end)
		elseif animate and active and not emitStyle then
			-- The plugin's shared clock owns a0.12s Quad Out and its lifetime.
			local started, fromFill, fromStroke =
				os.clock(), overlay.BackgroundTransparency, stroke.Transparency

			animation = RunService.Heartbeat:Connect(function()
				local fraction = math.clamp((os.clock() - started) / 0.12, 0, 1)
				local alpha = TweenService:GetValue(fraction, Enum.EasingStyle.Quad, Enum.EasingDirection.Out)
				overlay.BackgroundTransparency = fromFill + (transparency - fromFill) * alpha
				stroke.Transparency = fromStroke + (outline - fromStroke) * alpha

				if fraction >= 1 then
					stopTweens()
				end
			end)
		else
			overlay.BackgroundTransparency, stroke.Transparency = transparency, outline
		end
	end

	local function raise(node: Instance)
		if
			node:IsA("GuiObject")
			and node ~= overlay
			and not node:IsDescendantOf(overlay)
			and node.ZIndex <= button.ZIndex
		then
			node.ZIndex = button.ZIndex + 1
		end
	end

	for _, node in button:GetDescendants() do
		raise(node)
	end

	track(button.DescendantAdded:Connect(raise))
	track(button:GetPropertyChangedSignal("ZIndex"):Connect(function()
		overlay.ZIndex = button.ZIndex

		for _, node in button:GetDescendants() do
			raise(node)
		end

		if presetPreview then
			state(inside, down)
		end
	end))

	track(button.MouseEnter:Connect(function()
		state(true, down, diskStroke ~= nil)
	end))

	track(button.MouseLeave:Connect(function()
		state(false, emitStyle and down, true)
	end))

	local function release()
		if held then
			held:Disconnect()
			held = nil
		end

		state(inside, false, true)
	end

	track(button.InputBegan:Connect(function(event)
		local port = inputFor(button)
		if
			event.UserInputType ~= Enum.UserInputType.MouseButton1
			or not enabled(button)
			or (port and port.blocked(event, button))
		then
			return
		end

		if held then
			held:Disconnect()
		end

		state(true, true)
		held = event:GetPropertyChangedSignal("UserInputState"):Connect(function()
			if
				event.UserInputState == Enum.UserInputState.End
				or event.UserInputState == Enum.UserInputState.Cancel
			then
				release()
			end
		end)
	end))

	track(button.InputEnded:Connect(function(event)
		if event.UserInputType == Enum.UserInputType.MouseButton1 then
			release()
		end
	end))

	for _, property in { "Active", "Interactable", "BackgroundColor3" } do
		track(button:GetPropertyChangedSignal(property):Connect(function()
			state(inside, down)
		end))
	end

	track(button:GetAttributeChangedSignal("Disabled"):Connect(function()
		state(inside, down)
	end))

	track(Theme.observe(button, function()
		state(inside, down)
	end))

	local function cleanup()
		if closed then
			return
		end

		closed = true
		stopTweens()

		if radiusConnection then
			radiusConnection:Disconnect()
			radiusConnection = nil
		end

		if paddingScope then
			paddingScope:destroy()
			paddingScope, padding = nil, nil
		end

		if held then
			held:Disconnect()
			held = nil
		end

		for _, connection in connections do
			connection:Disconnect()
		end

		table.clear(connections)
		controls[button] = nil
	end

	track(button.Destroying:Connect(cleanup))

	if scope then
		scope:addCleanup(cleanup)
	end

	local control = {
		state = state,

		presetHover = function(preview: GuiObject?)
			preset, presetPreview = true, preview

			if preview then
				overlay.Position, overlay.Size = preview.Position, preview.Size
				corner.CornerRadius = UDim.new(0, 4)

				track(preview:GetPropertyChangedSignal("ZIndex"):Connect(function()
					state(inside, down)
				end))
			else
				updatePadding()
			end

			overlay:SetAttribute("PFXPressPassThrough", true)
			overlay:SetAttribute("PFXWheelPassThrough", true)

			track(button:GetPropertyChangedSignal("Visible"):Connect(function()
				if not button.Visible then
					state(false, false)
				end
			end))

			state(false, false)
		end,

		emitStyle = function()
			emitStyle = true
			basePosition, baseSize = button.Position, button.Size
			state(inside, down)
		end,

		railHover = function()
			if hoverStroke then
				return
			end

			local border = Instance.new("UIStroke")
			border.Name, border.ApplyStrokeMode, border.Thickness =
				"HoverStroke", Enum.ApplyStrokeMode.Border, 1
			border.BorderStrokePosition, border.Enabled = Enum.BorderStrokePosition.Inner, false
			border.Parent = button
			Theme.paint(
				border,
				"Color",
				Theme.ref("border", require(script.Parent.DesignTokens).colors.hoverStroke)
			)

			hoverStroke = border
			track(button.AncestryChanged:Connect(function()
				state(false, false)
			end))

			track(button:GetPropertyChangedSignal("Visible"):Connect(function()
				if not button.Visible then
					state(false, false)
				end
			end))

			state(false, false)
		end,

		diskHover = function(border: UIStroke)
			diskStroke = border
			state(inside, down)
		end,

		layout = function(position: UDim2, size: UDim2)
			basePosition, baseSize = position, size
			pose(pressedPose)
		end,

		overlay = overlay,
		stroke = stroke,
		close = cleanup,

		snapshot = function()
			return { inside = inside, down = down, tween = if animation then "Playing" else "none" }
		end,
	}

	controls[button] = control
	repaint()
	return control
end

function Feedback.emit(button: GuiButton): any
	local control = Feedback.attach(button)
	control.emitStyle()
	return control
end

function Feedback.enabled(button: GuiButton, active: boolean)
	button.Active = active
	local opacity = if active then 0 else 0.55

	if button:IsA("TextButton") then
		button:SetAttribute("PFXDisabledInk", not active)
		button.TextTransparency = opacity
	end

	for _, child in button:GetDescendants() do
		if child:IsA("GuiObject") then
			child:SetAttribute("PFXDisabledInk", not active)

			-- The pinned Luau solver requires separate class refinements here.
			-- selene: allow(if_same_then_else)
			if child:IsA("TextLabel") then
				child.TextTransparency = opacity
			elseif child:IsA("TextButton") then
				child.TextTransparency = opacity
			elseif child:IsA("ImageLabel") then
				child.ImageTransparency = opacity
			end
		end
	end

	local control = controls[button]
	if control then
		local current = control.snapshot()
		control.state(current.inside, current.down)
	end
end

return Feedback
