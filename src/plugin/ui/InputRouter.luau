--!strict
local Confirm = require(script.Parent.ConfirmDialog)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Scale = require(script.Parent.PanelScale)
local Shortcuts = require(script.Parent.Parent.editor.ShortcutController)
local RunService = game:GetService("RunService")

local Router = {}

export type Popups = {
	snap: GuiObject,
	snapAnchor: TextButton,
	closeSnap: (boolean?) -> (),
	snapKey: ((string) -> boolean)?,
	paths: {
		frame: GuiObject,
		anchor: GuiObject,
		close: (boolean?) -> (),
		key: (string, InputObject) -> boolean,
	}?,
	settings: Frame,
	settingsContains: (() -> boolean)?,
	settingsScaleInput: ((InputObject, GuiObject?) -> boolean)?,
	panelScaleInput: ((InputObject, GuiObject) -> boolean)?,
	settingsExamplePress: ((InputObject, GuiObject?) -> boolean)?,
	settingsControl: ((boolean) -> ())?,
	settingsAnchor: TextButton,
	settingsTyping: () -> boolean,
	settingsKey: (string, boolean, boolean, boolean) -> boolean,
	settingsSearchKey: ((string, boolean) -> boolean)?,
	quickKey: ((string, boolean, boolean, boolean) -> boolean)?,
	historyKey: ((string, boolean, boolean, boolean) -> boolean)?,
	closeSettings: () -> (),
	menu: GuiObject,
	closeMenu: () -> (),
	closeAll: (boolean?) -> (),
	moduleKey: ((string, InputObject) -> boolean)?,
	topEscape: (() -> boolean)?,
	modulePress: ((InputObject) -> boolean)?,
	moduleWheel: ((GuiObject, number) -> boolean)?,
	smallWheel: ((InputObject, GuiObject, number) -> boolean)?,
	activity: ((InputObject) -> ())?,
	railMove: ((InputObject) -> boolean)?,
	creation: {
		frame: Frame,
		close: () -> (),
		key: (string, boolean) -> boolean,
		wheel: ((InputObject) -> boolean)?,
	}?,
}

function Router.new(
	root: Frame,
	input: Input.Input,
	scope: Scope.Scope,
	shortcuts: Shortcuts.Controller,
	typing: () -> boolean,
	dispatch: (string) -> (),
	popups: Popups,
	onInput: (() -> ())?,
	host: Instance?,
	readFrame: (() -> number)?
)
	local fallbackFrame = 0

	if not readFrame then
		scope:track(RunService.Heartbeat:Connect(function()
			fallbackFrame += 1
		end))
	end

	local function frame(): number
		return if readFrame then readFrame() else fallbackFrame
	end

	local surfaceRoot = host or root

	-- The host may be a DockWidget, which is not a GuiObject. Its highest
	-- owned Frame provides the GUI input signal for the complete panel.
	local wheelSurface: GuiObject = root

	if root ~= surfaceRoot and root:IsDescendantOf(surfaceRoot) then
		local ancestor = root.Parent
		while ancestor and ancestor ~= surfaceRoot do
			if ancestor:IsA("GuiObject") then
				wheelSurface = ancestor
			end

			ancestor = ancestor.Parent
		end
	end

	local modifiers = { control = false, alt = false }
	local lastKey, lastAction = "none", "none"
	local held: { [string]: { event: InputObject, connection: RBXScriptConnection } } = {}

	local function syncShift()
		shortcuts.leftShift = input.modifiers.LeftShift == true
		shortcuts.rightShift = input.modifiers.RightShift == true
	end

	local function syncModifiers(force: boolean?)
		local control = input.modifiers.LeftControl == true or input.modifiers.RightControl == true
		local change = control ~= modifiers.control
		modifiers.control = control
		modifiers.alt = input.modifiers.LeftAlt == true or input.modifiers.RightAlt == true
		syncShift()

		if (change or force) and popups.settingsControl then
			popups.settingsControl(control)
		end
	end

	local function release(key: string)
		local previous = held[key]
		if previous then
			previous.connection:Disconnect()
			held[key] = nil
		end

		input.modifiers[key] = false
		input.modifierKeys[key] = nil
		shortcuts:key(key, false)
	end

	local function releaseAll()
		for key in held do
			release(key)
		end

		syncModifiers()
	end

	scope:track(root.Destroying:Connect(releaseAll))

	local function updateModifier(name: string, down: boolean)
		input.modifiers[name] = down
		syncModifiers()
	end

	local function releaseEvent(event: InputObject)
		local key = event.KeyCode.Name
		release(key)
		input:captureModifiers(event)
		updateModifier(key, false)
	end

	local function inside(surface: GuiObject): boolean
		return input:inside(surface)
	end

	local function wheelReceiver(hit: GuiObject): boolean
		if hit:GetAttribute("PFXWheelPassThrough") == true then
			return false
		end

		local owns = input.wheel ~= nil and input.wheel.owns(hit)
		local passive = false
		local cursor: Instance? = hit
		while cursor and cursor ~= surfaceRoot do
			if cursor:IsA("GuiObject") and not cursor.Interactable then
				passive = true
			end

			if cursor:GetAttribute("PFXWheelOwner") ~= nil then
				owns = true
			end

			cursor = cursor.Parent
		end

		-- Passive feedback cannot mask the control beneath it. Explicit wheel
		-- owners remain authoritative even when their rendered child is passive.
		return owns or not passive
	end

	local function nativeSurface(surface: GuiObject, wheel: boolean?): GuiObject
		if scope.destroyed then
			return surface
		end

		local collector = surface:FindFirstAncestorWhichIsA("LayerCollector")
		if not collector then
			return surface
		end

		local point = Scale.mousePosition(input.widget)
		local ok, hits = pcall(function()
			return (collector :: any):GetGuiObjectsAtPosition(math.round(point.X), math.round(point.Y))
		end)
		if ok then
			for _, hit in hits do
				if
					(hit == surfaceRoot or hit:IsDescendantOf(surfaceRoot))
					and (
						if wheel then wheelReceiver(hit) else hit:GetAttribute("PFXPressPassThrough") ~= true
					)
				then
					return hit
				end
			end
		end

		return surface
	end

	type Delivery = { frame: number, position: Vector3 }

	local wheelOwners: { [InputObject]: Delivery } = setmetatable({}, { __mode = "k" }) :: any
	local function routeWheel(
		event: InputObject,
		surface: GuiObject,
		allowPanel: boolean?,
		panelOrigin: GuiObject?
	): boolean
		if
			scope.destroyed
			or not input.widget.Enabled
			or event.UserInputType ~= Enum.UserInputType.MouseWheel
		then
			return false
		end

		-- Native ancestor notifications can straddle task.defer within the same
		-- heartbeat. Keep that exact object/data delivery until the frame ends.
		-- Distinct InputObjects remain independent (R384); a reused device object
		-- with a new position/delta or in the next frame remains a new delivery.
		local previous = wheelOwners[event]
		local epoch, position = frame(), event.Position
		if previous and previous.frame == epoch and previous.position == position then
			return true
		end

		local routed = Confirm.route(input, event)
			or (popups.settingsExamplePress ~= nil and popups.settingsExamplePress(event, surface))
			or (popups.creation ~= nil and popups.creation.wheel ~= nil and popups.creation.wheel(event))
		if not routed then
			if popups.activity then
				popups.activity(event)
			end

			local sign = math.sign(Input.wheelDelta(event))
			if sign == 0 then
				return false
			end

			routed = if popups.smallWheel and popups.smallWheel(event, surface, sign)
				then true
				elseif popups.moduleWheel and not input:modalBlocked(surface) and popups.moduleWheel(
					surface,
					sign
				) then true
				elseif input.wheel and input.wheel.owns(surface) then input.wheel.route(event, surface)
				else (popups.settingsScaleInput ~= nil and popups.settingsScaleInput(event, surface))
					or (
						allowPanel ~= false
						and popups.panelScaleInput ~= nil
						and popups.panelScaleInput(event, panelOrigin or surface)
					)
		end

		if routed then
			wheelOwners[event] = { frame = epoch, position = position }
		end

		return routed
	end

	local function diagnosedWheel(
		event: InputObject,
		surface: GuiObject,
		allowPanel: boolean?,
		receiver: GuiObject
	): boolean
		local routed = routeWheel(event, surface, allowPanel)

		if input.wheelDiagnostics then
			input.wheelDiagnostics.record(event, receiver, routed)
		end

		return routed
	end

	-- Closes what the press was outside of and prepares the next gesture.
	local function pointerBegan(event: InputObject, origin: GuiObject?)
		if input.state == "Wheel" then
			input:finish(false)
		end

		if input.priorityPress and input.priorityPress(event, origin) then
			return
		end

		if popups.settings.Visible then
			local contained = if popups.settingsContains
				then popups.settingsContains()
				else inside(popups.settings)
			if not contained and not inside(popups.settingsAnchor) then
				if input:claimPress(event) then
					input:blockPress(event)
					popups.closeSettings()
				end
			end

			return
		end

		if popups.modulePress and popups.modulePress(event) then
			return
		end

		if input:isBlocked(event) then
			return
		end

		if origin and popups.panelScaleInput and popups.panelScaleInput(event, origin) then
			return
		end

		input:captureModifiers(event)

		-- A fresh selection click starts a new interaction. Missing key-up
		-- notifications from a previous focus surface must not latch its keys.
		for key in held do
			if
				not string.find(key, "Shift", 1, true)
				and not string.find(key, "Control", 1, true)
				and not string.find(key, "Alt", 1, true)
			then
				release(key)
			end
		end

		shortcuts:rearm()
		syncShift()

		if onInput then
			task.defer(onInput)
		end

		shortcuts.owned = true
		shortcuts.focused = true

		if popups.snap.Visible and not inside(popups.snap) and not inside(popups.snapAnchor) then
			popups.closeSnap()
		end

		local paths = popups.paths
		if paths and paths.frame.Visible and not inside(paths.frame) and not inside(paths.anchor) then
			paths.close(false)
		end

		if popups.settings.Visible and not inside(popups.settings) and not inside(popups.settingsAnchor) then
			popups.closeSettings()
		end

		if popups.menu.Visible and not inside(popups.menu) then
			popups.closeMenu()
		end
	end

	local function began(event: InputObject, origin: GuiObject?, receiver: GuiObject?)
		if event.UserInputType == Enum.UserInputType.MouseWheel then
			diagnosedWheel(event, origin or nativeSurface(root, true), false, receiver or root)
			return
		end

		if scope.destroyed or not input.widget.Enabled or Confirm.route(input, event) then
			return
		end

		input:observePress(event)

		if popups.settingsExamplePress and popups.settingsExamplePress(event, origin or receiver) then
			return
		end

		if popups.settingsScaleInput and popups.settingsScaleInput(event, nil) then
			return
		end

		local pressed = Input.isPress(event.UserInputType)
		if pressed or event.UserInputType == Enum.UserInputType.Keyboard then
			input:hideHints(pressed)

			if popups.activity then
				popups.activity(event)
			end
		end

		if
			event.UserInputType == Enum.UserInputType.MouseButton1
			or event.UserInputType == Enum.UserInputType.MouseButton2
			or event.UserInputType == Enum.UserInputType.MouseButton3
		then
			pointerBegan(event, origin)
			return
		end

		if event.UserInputType ~= Enum.UserInputType.Keyboard then
			return
		end

		local key = event.KeyCode.Name
		local previous = held[key]
		if previous and previous.event == event then
			return
		end

		release(key)

		local connection = event:GetPropertyChangedSignal("UserInputState"):Connect(function()
			if
				event.UserInputState == Enum.UserInputState.End
				or event.UserInputState == Enum.UserInputState.Cancel
			then
				if not held[key] or held[key].event ~= event then
					return
				end

				releaseEvent(event)
			end
		end)
		held[key] = { event = event, connection = connection }

		if
			string.find(key, "Shift", 1, true)
			or string.find(key, "Control", 1, true)
			or string.find(key, "Alt", 1, true)
		then
			input.modifierKeys[key] = event
		end

		-- A real keyboard notification from this widget is authoritative even
		-- when Studio omitted/ordered WindowFocused differently after a dialog.
		shortcuts.focused = true
		input:captureModifiers(event, key == "Z" or key == "Y")
		updateModifier(key, true)

		local shift = shortcuts.leftShift or shortcuts.rightShift

		if input.modifierKeys[key] then
			return
		end

		if key == "Escape" and input.state == "Wheel" then
			shortcuts.pressed[key] = true
			input:finish(true)
			return
		end

		-- Native GUI may notify both focused controls and their ancestors. One
		-- physical press must never toggle a mode twice or escape a modal twice.
		if key == "Escape" and popups.topEscape and popups.topEscape() then
			shortcuts.pressed[key] = true
			return
		end

		if not typing() then
			lastKey, lastAction = key, "none"

			if onInput then
				task.defer(onInput)
			end
		end

		if
			not typing()
			and popups.historyKey
			and popups.historyKey(key, shift, modifiers.control, modifiers.alt)
		then
			shortcuts.pressed[key] = true
			return
		end

		if
			popups.creation
			and (popups.creation.frame.Visible or not typing())
			and popups.creation.key(key, shift or modifiers.control or modifiers.alt)
		then
			shortcuts.pressed[key] = true
			return
		end

		if popups.creation and popups.creation.frame.Visible then
			shortcuts.pressed[key] = true

			if key == "Escape" then
				popups.creation.close()
			end

			return
		end

		if popups.paths and popups.paths.key(key, event) then
			shortcuts.pressed[key] = true
			return
		end

		if popups.snap.Visible then
			shortcuts.pressed[key] = true

			if popups.snapKey then
				popups.snapKey(key)
			elseif key == "Escape" or key == "Return" or key == "KeypadEnter" then
				popups.closeSnap(key == "Escape")
			end

			return
		end

		if popups.quickKey and popups.quickKey(key, shift, modifiers.control, modifiers.alt) then
			shortcuts.pressed[key] = true
			return
		end

		-- Settings search owns Ctrl+F and the Esc that leaves its focused field,
		-- so it runs before the typing guard below.
		if popups.settingsSearchKey and popups.settingsSearchKey(key, modifiers.control) then
			shortcuts.pressed[key] = true
			return
		end

		if
			not popups.settingsTyping()
			and popups.settingsKey(key, shift, modifiers.control, modifiers.alt)
		then
			shortcuts.pressed[key] = true
			return
		end

		if popups.moduleKey and popups.moduleKey(key, event) then
			shortcuts.pressed[key] = true
			return
		end

		shortcuts.typing = typing()
		if key == "Escape" and not shortcuts.typing then
			shortcuts.pressed[key] = true
			input:finish(true)
			popups.closeAll(true)

			return
		end

		local action = shortcuts:key(key, true, modifiers.control, modifiers.alt)
		if action then
			lastAction = action
			dispatch(action)
		end
	end

	local function ended(event: InputObject)
		input:endPress(event)

		if event.UserInputType == Enum.UserInputType.Keyboard then
			-- InputEnded's key is authoritative even when another GUI surface
			-- supplies a different InputObject from InputBegan.
			releaseEvent(event)
		end
	end

	local surfaces: { [GuiObject]: boolean } = {}
	local surfaceConnections: { [GuiObject]: { RBXScriptConnection } } = {}
	local beganEvents: { [InputObject]: Delivery } = setmetatable({}, { __mode = "k" }) :: any
	local changedEvents: { [InputObject]: Delivery } = setmetatable({}, { __mode = "k" }) :: any
	local endedEvents: { [InputObject]: Delivery } = setmetatable({}, { __mode = "k" }) :: any

	local function fresh(events: { [InputObject]: Delivery }, event: InputObject): boolean
		local previous = events[event]
		local epoch, position = frame(), event.Position
		if previous and previous.frame == epoch and previous.position == position then
			return false
		end

		events[event] = { frame = epoch, position = position }
		return true
	end

	local count = 0
	local function detach(object: GuiObject)
		local connections = surfaceConnections[object]
		if connections then
			for _, connection in connections do
				connection:Disconnect()
			end
		end

		surfaceConnections[object] = nil

		if surfaces[object] then
			count -= 1
			surfaces[object] = nil
		end
	end

	scope:track(root.Destroying:Connect(function()
		for object in surfaces do
			detach(object)
		end
	end))

	-- Shared with the semantic native test; this is the function used by GUI connections.
	local function changed(event: InputObject, object: GuiObject): boolean
		if event.UserInputType == Enum.UserInputType.MouseMovement and fresh(changedEvents, event) then
			if popups.railMove then
				popups.railMove(event)
			end

			input:captureModifiers(event)
			syncModifiers()
		end

		if event.UserInputType == Enum.UserInputType.MouseWheel then
			local hit = nativeSurface(object, true)
			local routed = routeWheel(event, hit, true)
			if not routed and hit ~= object and hit:IsDescendantOf(object) and wheelReceiver(object) then
				-- Ancestors may accept unhandled wheel input, while the actual
				-- hit still owns the panel scaling reservation.
				routed = routeWheel(event, object, true, hit)
			end

			if input.wheelDiagnostics then
				input.wheelDiagnostics.record(event, object, routed)
			end

			return routed
		end

		return false
	end

	local function attach(object: Instance)
		if not object:IsA("GuiObject") then
			return
		end

		-- Inactive markers, labels and icon strokes can be the native keyboard
		-- focus surface after a click too. Wiring only Active objects missed them.
		if surfaces[object] then
			return
		end

		surfaces[object] = true
		count += 1

		surfaceConnections[object] = {
			object.InputChanged:Connect(function(event)
				changed(event, object)
			end),
			object.InputBegan:Connect(function(event)
				if fresh(beganEvents, event) then
					began(
						event,
						if Input.isPress(event.UserInputType) then nativeSurface(object) else nil,
						object
					)
				end
			end),
			object.InputEnded:Connect(function(event)
				if fresh(endedEvents, event) then
					ended(event)
				end
			end),
			object.MouseEnter:Connect(function()
				shortcuts.hovered = true
			end),
			object.Destroying:Connect(function()
				detach(object)
			end),
		}
	end

	-- A native GUI receiver may own a blank area in any module. Deduplicate
	-- the InputObject before descendant/ancestor fanout can deliver a second notch.
	attach(surfaceRoot)

	for _, object in surfaceRoot:GetDescendants() do
		attach(object)
	end

	scope:track(surfaceRoot.DescendantAdded:Connect(attach))
	scope:track(surfaceRoot.DescendantRemoving:Connect(function(object)
		if object:IsA("GuiObject") then
			detach(object)
		end
	end))

	scope:track(root.MouseLeave:Connect(function()
		if not inside(root) then
			shortcuts.hovered = false
		end
	end))

	scope:track(input.widget.WindowFocused:Connect(function()
		input:refreshModifiers()
		syncModifiers(true)
		shortcuts.focused = true
	end))

	scope:track(input.widget.WindowFocusReleased:Connect(function()
		shortcuts:release()
		releaseAll()
		table.clear(input.modifiers)
		table.clear(beganEvents)
		table.clear(changedEvents)
		table.clear(endedEvents)

		syncModifiers()
		popups.closeAll()
	end))

	return {
		wheel = routeWheel,
		changed = changed,
		wheelSurface = wheelSurface,

		pick = function()
			return nativeSurface(wheelSurface)
		end,

		began = began,
		ended = ended,
		release = releaseAll,

		synchronize = function(subtree: Instance?)
			if scope.destroyed then
				return
			end

			local node = subtree or surfaceRoot
			attach(node)

			for _, object in node:GetDescendants() do
				attach(object)
			end
		end,

		destroy = function()
			releaseAll()

			for object in surfaces do
				detach(object)
			end
		end,

		describe = function()
			return string.format(
				"Last key: %s; action: %s; focus: %s; Fit binding: %s; typing: %s; Shift: %s; Ctrl: %s; Alt: %s",
				lastKey,
				lastAction,
				tostring(shortcuts.focused),
				shortcuts.bindings.FitSelection or "none",
				tostring(typing()),
				tostring(shortcuts.leftShift or shortcuts.rightShift),
				tostring(modifiers.control),
				tostring(modifiers.alt)
			)
		end,

		hasSurface = function(surface: GuiObject)
			return surfaces[surface] == true
		end,

		getSurfaceCount = function()
			return count
		end,
	}
end

return Router
