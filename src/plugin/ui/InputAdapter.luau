--!strict
local PanelScale = require(script.Parent.PanelScale)
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local Scope = require(script.Parent.Scope)
local Pointer = require(script.Parent.PointerGeometry)
local Cursor = require(script.Parent.CursorLease)
local WidgetCursor = require(script.Parent.WidgetCursor)
local Tooltip = require(script.Parent.Tooltip)
local WheelTypes = require(script.Parent.WheelTypes)
local Gestures = require(script.Parent.Parent.editor.MouseGestures)
local ButtonFeedback = require(script.Parent.ButtonFeedback)

local Input = {}
Input.__index = Input

type EventFence = typeof(setmetatable({} :: { [InputObject]: boolean }, { __mode = "k" }))
type PressRecord = { ended: boolean, claimed: boolean?, consumed: boolean? }
type PressRecords = typeof(setmetatable({} :: { [InputObject]: PressRecord }, { __mode = "k" }))
type Capture = { source: InputObject }

export type Input = typeof(setmetatable(
	{} :: {
		widget: DockWidgetPluginGui,
		root: Frame,
		scope: Scope.Scope,
		active: boolean,
		capture: Capture?,
		activeSurface: GuiObject?,
		resizeHost: GuiBase2d?,
		resizeExtent: Vector2?,
		button: Enum.UserInputType?,
		state: string,
		mouseSettings: { [string]: string }?,
		gestureEvent: InputObject?,
		gestureValue: Gestures.Gesture?,
		clickSurface: GuiObject?,
		clickAt: number,
		clickPoint: Vector2,
		clickSignature: string,
		modifiers: { [string]: boolean },
		modifierKeys: { [string]: InputObject },
		keyDown: (Enum.KeyCode) -> boolean?,
		blockedButton: Enum.UserInputType?,
		blockedInput: InputObject?,
		fenceConnection: RBXScriptConnection?,
		modals: { [GuiObject]: GuiObject },
		modalChanged: BindableEvent,
		pressedInput: InputObject?,
		consumedKeys: EventFence,
		pressRecords: PressRecords,
		cursor: Cursor.Lease?,
		priorityPress: ((InputObject, GuiObject?) -> boolean)?,
		heartbeat: RBXScriptConnection?,
		ended: RBXScriptConnection?,
		onFinish: ((boolean) -> ())?,
		wheel: WheelTypes.Controller?,
		wheelDiagnostics: WheelTypes.Observer?,
	},
	Input
))

function Input.new(
	widget: DockWidgetPluginGui,
	root: Frame,
	scope: Scope.Scope,
	pluginInstance: Plugin?,
	cursorArea: Frame?
): Input
	local pointer, hasMouse

	if pluginInstance then
		pointer, hasMouse = Cursor.fromPlugin(pluginInstance)
	end

	local modalChanged = Instance.new("BindableEvent")
	scope:own(modalChanged)

	local self: Input = setmetatable({
		widget = widget,
		root = root,
		scope = scope,
		active = false,
		button = nil,
		state = "Idle",
		clickAt = -math.huge,
		clickPoint = Vector2.zero,
		clickSignature = "",
		modifiers = {},
		modifierKeys = {},

		keyDown = function(key: Enum.KeyCode): boolean?
			local ok, down = pcall(UserInputService.IsKeyDown, UserInputService, key)
			return if ok then down else nil
		end,

		blockedButton = nil,
		blockedInput = nil,
		fenceConnection = nil,
		modals = {},
		modalChanged = modalChanged,
		pressedInput = nil,
		consumedKeys = setmetatable({} :: { [InputObject]: boolean }, { __mode = "k" }),
		pressRecords = setmetatable({} :: { [InputObject]: PressRecord }, { __mode = "k" }),
		cursor = pointer,
		heartbeat = nil,
		ended = nil,
		onFinish = nil,
		wheel = nil,
	}, Input)

	if pointer and hasMouse then
		WidgetCursor.bind(widget, cursorArea or root, scope, pointer, function(surface)
			return self:inside(surface)
		end)
	end

	ButtonFeedback.registerInput(if type(widget) == "table" then (widget :: any).container else widget, {
		blocked = function(event: InputObject?, button: GuiObject): boolean
			return if event then self:isBlocked(event, button) else self:modalBlocked(button)
		end,
	}, scope)

	scope:track(widget.WindowFocusReleased:Connect(function()
		self.pressedInput = nil
		table.clear(self.modifierKeys)
		table.clear(self.modifiers)
		self:clearFence()
		self:finish(true)
	end))

	scope:track(root.InputEnded:Connect(function(input)
		self:endPress(input)
	end))

	scope:track(root.InputBegan:Connect(function(input)
		if input.KeyCode == Enum.KeyCode.Escape and self.state ~= "Wheel" then
			self:finish(true)
		end
	end))

	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		-- The module rail resizes the editor itself; cancel its gesture only when its outer host changes.
		if self.resizeHost and PanelScale.logicalSize(self.resizeHost) == self.resizeExtent then
			return
		end

		if self.wheel then
			self.wheel.finish(false)
		end

		self:finish(true)
	end))

	return self
end

-- Best-effort state query at context/focus boundaries. Pointer InputObjects
-- remain authoritative for their own gestures, including widget hosts where
-- UserInputService does not supply focused-window delivery.
function Input.refreshModifiers(self: Input)
	for _, key in
		{
			Enum.KeyCode.LeftShift,
			Enum.KeyCode.RightShift,
			Enum.KeyCode.LeftControl,
			Enum.KeyCode.RightControl,
			Enum.KeyCode.LeftAlt,
			Enum.KeyCode.RightAlt,
		}
	do
		local down = self.keyDown(key)
		if down ~= nil then
			self.modifiers[key.Name] = down

			if not down then
				self.modifierKeys[key.Name] = nil
			end
		end
	end
end

function Input.position(self: Input, surface: GuiBase2d): Vector2
	return PanelScale.toLocal(self.widget:GetRelativeMousePosition(), surface)
end

function Input.inside(self: Input, surface: GuiBase2d): boolean
	return Pointer.contains(self:position(surface), PanelScale.logicalSize(surface))
end

local function ended(event: InputObject): boolean
	return event.UserInputState == Enum.UserInputState.End
		or event.UserInputState == Enum.UserInputState.Cancel
end

function Input.captureModifiers(self: Input, event: InputObject, useSnapshot: boolean?)
	local specs: { { key: Enum.ModifierKey, left: string, right: string } } = {
		{ key = Enum.ModifierKey.Shift, left = "LeftShift", right = "RightShift" },
		{ key = Enum.ModifierKey.Alt, left = "LeftAlt", right = "RightAlt" },
		{ key = Enum.ModifierKey.Ctrl, left = "LeftControl", right = "RightControl" },
	}

	local kind = event.UserInputType
	local releasedKey = if kind == Enum.UserInputType.Keyboard and ended(event)
		then event.KeyCode.Name
		else nil

	local function held(key: string): boolean
		local tracked: InputObject? = self.modifierKeys[key]
		return tracked ~= nil and not ended(tracked)
	end

	for _, spec in specs do
		local ok, down = pcall(function()
			return event:IsModifierKeyDown(spec.key)
		end)

		local left, right = spec.left, spec.right
		if releasedKey == left or releasedKey == right then
			-- A release snapshot can still include the released side.
			self.modifiers[left], self.modifiers[right] = held(left), held(right)
		elseif
			(not useSnapshot or not ok)
			and (kind == Enum.UserInputType.Keyboard or kind == Enum.UserInputType.MouseMovement)
		then
			-- Motion notifications can follow a newer keyboard notification.
			-- The live key owns that side until its release; the mouse snapshot
			-- supplies modifier state when the widget never got the key event.
			local leftHeld, rightHeld = held(left), held(right)
			self.modifiers[left] = leftHeld or (ok and down and not rightHeld)
			self.modifiers[right] = rightHeld
		elseif ok then
			-- A new button press or history chord is authoritative over a stale tracked key.
			if down then
				local rightHeld = held(right)
				self.modifiers[left], self.modifiers[right] = held(left) or not rightHeld, rightHeld
			else
				self.modifiers[left], self.modifiers[right] = false, false
				self.modifierKeys[left], self.modifierKeys[right] = nil, nil
			end
		end
	end
end

function Input.wheelDelta(event: InputObject): number
	return event.Position.Z
end

function Input.wheelPosition(event: InputObject): Vector3
	return event.Position
end

function Input.wheelPoint(event: InputObject): Vector2
	return Vector2.new(math.floor(event.Position.X), math.floor(event.Position.Y))
end

function Input.buttonOf(kind: Enum.UserInputType): string
	return if kind == Enum.UserInputType.MouseButton1
		then "Left"
		elseif kind == Enum.UserInputType.MouseButton2 then "Right"
		elseif kind == Enum.UserInputType.MouseButton3 then "Middle"
		elseif kind == Enum.UserInputType.MouseWheel then "Wheel"
		else ""
end

function Input.isButton(event: InputObject, name: string): boolean
	return Input.buttonOf(event.UserInputType) == name
end

function Input.rightClickSignal(button: GuiButton): RBXScriptSignal
	return button.MouseButton2Click
end

function Input.eventModifiers(event: InputObject): (boolean, boolean, boolean)
	local ok, ctrl, shift, alt = pcall(function()
		return event:IsModifierKeyDown(Enum.ModifierKey.Ctrl),
			event:IsModifierKeyDown(Enum.ModifierKey.Shift),
			event:IsModifierKeyDown(Enum.ModifierKey.Alt)
	end)

	return ok and ctrl == true, ok and shift == true, ok and alt == true
end

function Input.modified(self: Input, event: InputObject): boolean
	self:captureModifiers(event)
	local m = self.modifiers

	return m.LeftControl == true
		or m.RightControl == true
		or m.LeftShift == true
		or m.RightShift == true
		or m.LeftAlt == true
		or m.RightAlt == true
end

function Input.snapshot(
	self: Input,
	event: InputObject,
	action: string?,
	surface: GuiObject?
): Gestures.Gesture
	self:captureModifiers(event)
	local m = self.modifiers
	local g: Gestures.Gesture = {
		button = Input.buttonOf(event.UserInputType),
		action = action or "click",
		ctrl = m.LeftControl == true or m.RightControl == true,
		shift = m.LeftShift == true or m.RightShift == true,
		alt = m.LeftAlt == true or m.RightAlt == true,
	}

	if action or not Input.isPress(event.UserInputType) then
		return g
	end

	local cached = self.gestureValue
	if
		self.gestureEvent == event
		and cached
		and cached.ctrl == g.ctrl
		and cached.shift == g.shift
		and cached.alt == g.alt
		and self.clickSurface == (surface or self.root)
	then
		return cached
	end

	local target = surface or self.root
	local now, point = os.clock(), self:position(target)
	local signature = Gestures.format(g)
	if
		self.clickSurface == target
		and self.clickSignature == signature
		and now - self.clickAt <= 0.35
		and (point - self.clickPoint).Magnitude <= 4
	then
		g.action = "double-click"
		self.clickAt = -math.huge
	else
		self.clickAt = now
	end

	self.clickSurface, self.clickPoint, self.clickSignature = target, point, signature
	self.gestureEvent, self.gestureValue = event, g

	-- Native InputObjects can be reused for later presses. Cache only this delivery.
	task.defer(function()
		if self.gestureValue == g then
			self.gestureEvent, self.gestureValue = nil, nil
		end
	end)

	return g
end

function Input.forgetClick(self: Input, surface: GuiObject)
	if self.clickSurface == surface then
		self.clickAt = -math.huge
	end
end

function Input.matches(
	self: Input,
	id: string,
	event: InputObject,
	action: string?,
	surface: GuiObject?
): boolean
	return Gestures.matches(id, self:snapshot(event, action, surface), self.mouseSettings)
end

function Input.blur(self: Input)
	local host = self.root.Parent
	local focused = UserInputService:GetFocusedTextBox()
	if host and focused and focused:IsDescendantOf(host) then
		focused:ReleaseFocus(false)
	end
end

function Input.hideHints(self: Input, restartDelay: boolean?)
	local host = self.root.Parent
	if host and host:IsA("GuiBase2d") then
		Tooltip.hideHost(host, restartDelay)
	end

	local tooltip = if host then host:FindFirstChild("Tooltip") else nil
	if tooltip and tooltip:IsA("GuiObject") then
		tooltip.Visible = false
	end
end

function Input.isPress(kind: Enum.UserInputType): boolean
	return kind == Enum.UserInputType.MouseButton1
		or kind == Enum.UserInputType.MouseButton2
		or kind == Enum.UserInputType.MouseButton3
		or kind == Enum.UserInputType.Touch
end

function Input.pressIsLive(self: Input): boolean
	local event = self.pressedInput
	return event ~= nil and not ended(event)
end

local function pressRecord(self: Input, event: InputObject): PressRecord?
	if not Input.isPress(event.UserInputType) then
		return nil
	end

	local record = self.pressRecords[event]
	local terminal = ended(event)

	-- A deferred observer can see End twice. Only the transition back to a live state
	-- begins another delivery for a reused InputObject.
	if not record or (record.ended and not terminal) then
		local fresh: PressRecord = { ended = terminal }
		self.pressRecords[event] = fresh
		return fresh
	end

	record.ended = terminal
	return record
end

function Input.observePress(self: Input, event: InputObject)
	local previous = self.blockedInput
	if
		not previous
		or previous == event
		or ended(previous)
		or event.UserInputType ~= self.blockedButton
		or event.UserInputType == Enum.UserInputType.Touch
		or event.UserInputState ~= Enum.UserInputState.Begin
	then
		return
	end

	local record = self.pressRecords[event]
	if record and not record.ended and (record.claimed or record.consumed) then
		return
	end

	-- Another Begin for this mouse button means the old press ended outside
	-- our input surface. Keep its consumed record for queued callbacks.
	self:clearFence()

	if self.pressedInput == previous then
		self.pressedInput = nil
	end

	if self.gestureEvent == previous then
		self.gestureEvent, self.gestureValue = nil, nil
	end

	if self.capture and self.capture.source == previous then
		self:finish(true)
	end
end

function Input.claimPress(self: Input, event: InputObject): boolean
	self:observePress(event)
	local record = pressRecord(self, event)
	if record and record.claimed then
		return false
	end

	local old = self.pressedInput
	if
		old
		and (not record or old ~= event)
		and not Pointer.claim(old.UserInputType, old.UserInputState, event.UserInputType)
	then
		return false
	end

	if record then
		if self.state == "Wheel" then
			self:finish(false)
		end

		record.claimed = true
	end

	self.pressedInput = event
	self:hideHints()
	return true
end

function Input.addModal(self: Input, shield: GuiObject, content: GuiObject, ownerScope: Scope.Scope?)
	self.modals[shield] = content
	local lifetime = ownerScope or self.scope

	local function changed()
		if shield.Visible then
			self:hideHints()
		end

		self.modalChanged:Fire()
	end

	lifetime:track(shield:GetPropertyChangedSignal("Visible"):Connect(changed))

	if shield.Visible then
		changed()
	end

	lifetime:addCleanup(function()
		self.modals[shield] = nil

		if not self.scope.destroyed then
			self.modalChanged:Fire()
		end
	end)
end

function Input.modalBlocked(self: Input, surface: GuiObject?): boolean
	local top = -math.huge
	local blocked = false

	for shield, content in self.modals do
		if shield.Visible and shield.ZIndex >= top then
			local outside = not surface or (surface ~= content and not surface:IsDescendantOf(content))
			blocked = if shield.ZIndex == top then blocked or outside else outside
			top = shield.ZIndex
		end
	end

	return blocked
end

function Input.clearFence(self: Input)
	if self.fenceConnection then
		self.fenceConnection:Disconnect()
		self.fenceConnection = nil
	end

	self.blockedButton, self.blockedInput = nil, nil
end

function Input.pressConsumed(self: Input, event: InputObject): boolean
	local record = pressRecord(self, event)
	return record ~= nil and record.consumed == true
end

function Input.blockPress(self: Input, event: InputObject)
	local record = pressRecord(self, event)
	if not record then
		return
	end

	record.consumed = true

	-- Deferred delivery can reach dismissal after this input already ended.
	-- Consume that event without taking ownership of a future press.
	if record.ended then
		return
	end

	self:clearFence()
	self.blockedButton, self.blockedInput = event.UserInputType, event
	self.fenceConnection = event:GetPropertyChangedSignal("UserInputState"):Connect(function()
		if self.blockedInput == event and ended(event) then
			record.ended = true
			self:clearFence()
		end
	end)
end

function Input.consumeKey(self: Input, event: InputObject)
	if event.UserInputType == Enum.UserInputType.Keyboard then
		self.consumedKeys[event] = true
	end
end

function Input.isBlocked(
	self: Input,
	event: InputObject,
	surface: GuiObject?,
	skipPriority: boolean?
): boolean
	self:observePress(event)

	if self.blockedInput and ended(self.blockedInput) then
		self:clearFence()
	end

	return self:modalBlocked(surface)
		or self.consumedKeys[event] == true
		or self:pressConsumed(event)
		or (not skipPriority and self.priorityPress ~= nil and self.priorityPress(event))
		or (Input.isPress(event.UserInputType) and self.blockedButton == event.UserInputType)
end

function Input.finish(self: Input, cancel: boolean)
	if cancel and self.wheel then
		self.wheel.clearHover()
	end

	if self.cursor then
		self.cursor.stop()
	end

	if self.heartbeat then
		self.heartbeat:Disconnect()
		self.heartbeat = nil
	end

	if self.ended then
		self.ended:Disconnect()
		self.ended = nil
	end

	local callback = self.onFinish
	self.onFinish = nil
	self.active = false
	self.capture = nil
	self.activeSurface = nil
	self.resizeHost = nil
	self.resizeExtent = nil
	self.button = nil
	self.state = if cancel then "Cancel" else "Commit"

	if callback then
		callback(cancel)
	end

	self.state = "Idle"
end

function Input.endPress(self: Input, event: InputObject)
	if not ended(event) or not pressRecord(self, event) then
		return
	end

	local function ownsRelease(owner: InputObject?): boolean
		return owner ~= nil and owner.UserInputType == event.UserInputType and ended(owner)
	end

	if ownsRelease(self.gestureEvent) then
		self.gestureEvent, self.gestureValue = nil, nil
	end

	if ownsRelease(self.pressedInput) then
		self.pressedInput = nil
	end

	if ownsRelease(self.blockedInput) then
		self:clearFence()
	end

	local capture = self.capture
	if capture and ownsRelease(capture.source) then
		self:finish(capture.source.UserInputState == Enum.UserInputState.Cancel)
	end
end

function Input.releaseButton(self: Input, button: Enum.UserInputType)
	if self.gestureEvent and self.gestureEvent.UserInputType == button then
		self.gestureEvent, self.gestureValue = nil, nil
	end

	if self.pressedInput and self.pressedInput.UserInputType == button then
		self.pressedInput = nil
	end

	if self.blockedButton == button then
		self:clearFence()
	end

	if self.active and self.button == button then
		self:finish(false)
	end
end

function Input.begin(
	self: Input,
	input: InputObject,
	surface: GuiObject,
	move: (Vector2, Vector2, number) -> (),
	finish: (boolean) -> (),
	unclamped: boolean?,
	releaseWhen: (() -> boolean)?,
	continuous: boolean?,
	resizeHost: GuiBase2d?
)
	self:finish(true)
	local start = self:position(surface)
	local previous = start
	local capture: Capture = { source = input }

	self.active = true
	self.capture = capture
	self.activeSurface = surface
	self.resizeHost = resizeHost
	self.resizeExtent = if resizeHost then PanelScale.logicalSize(resizeHost) else nil
	self.button = input.UserInputType
	self.state = "Pressed"
	self.onFinish = finish
	self.ended = input:GetPropertyChangedSignal("UserInputState"):Connect(function()
		if self.capture == capture then
			self:endPress(input)
		end
	end)

	self.heartbeat = RunService.Heartbeat:Connect(function(seconds)
		if self.capture ~= capture then
			return
		end

		if not self.widget.Enabled or self.scope.destroyed then
			self:finish(true)
			return
		end

		-- Other Studio panels do not give trustworthy UIS button polls. The
		-- lifetime state of this native input and focus loss own termination.
		local outcome = Pointer.release(input.UserInputState, false, nil, false)

		if releaseWhen and releaseWhen() then
			outcome = "Commit"
		end

		if outcome ~= "Continue" then
			self:finish(outcome == "Cancel")
			return
		end

		local p = self:position(surface)
		local size = PanelScale.logicalSize(surface)

		if not unclamped then
			p = Vector2.new(math.clamp(p.X, 0, math.max(0, size.X)), math.clamp(p.Y, 0, math.max(0, size.Y)))
		end

		local delta = p - start
		if self.state == "Pressed" and delta.Magnitude < (if unclamped then 4 else 6) then
			return
		end

		self.state = "Dragging"

		if p == previous and not continuous then
			return
		end

		previous = p
		move(p, delta, seconds)
	end)
end

return Input
