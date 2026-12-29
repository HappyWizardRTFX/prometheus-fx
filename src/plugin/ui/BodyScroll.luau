--!strict
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local PanelScale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)

local Body = {}
local owners: { [ScrollingFrame]: (GuiObject, boolean) -> () } = setmetatable({}, { __mode = "k" }) :: any

function Body.hold(frame: ScrollingFrame, surface: GuiObject, value: boolean): boolean
	local owner = owners[frame]
	if not owner or frame:GetAttribute("PFXBodyPassive") == true then
		return false
	end

	owner(surface, value)
	return true
end

function Body.bind(
	frame: ScrollingFrame,
	graph: GuiObject,
	input: Input.Input,
	scope: Scope.Scope,
	close: () -> ()
)
	local controlled = false
	local holds: { [GuiObject]: boolean } = {}
	local scrollers: { [ScrollingFrame]: boolean } = {}
	local previous = Vector2.zero
	local lastPoint: Vector2? = nil
	local lastActive, lastControl, lastModal = false, false, false

	local function add(instance: Instance)
		if instance:IsA("ScrollingFrame") then
			scrollers[instance] = true
		end
	end

	for _, instance in frame:GetDescendants() do
		add(instance)
	end

	scope:track(frame.DescendantAdded:Connect(add))
	scope:track(frame.DescendantRemoving:Connect(function(instance)
		if instance:IsA("ScrollingFrame") then
			scrollers[instance] = nil
		end
	end))

	local function inside(node: GuiObject, point: Vector2): boolean
		local origin = PanelScale.logicalPosition(node, frame)
		local size = if node:IsA("ScrollingFrame")
			then PanelScale.viewportSize(node)
			else PanelScale.logicalSize(node, frame)

		local offset = point - origin
		return offset.X >= 0 and offset.Y >= 0 and offset.X < size.X and offset.Y < size.Y
	end

	local function visible(node: GuiObject, point: Vector2): boolean
		local parent: Instance? = node
		while parent and parent ~= frame do
			if parent:IsA("GuiObject") then
				if not parent.Visible or (parent.ClipsDescendants and not inside(parent, point)) then
					return false
				end
			end

			parent = parent.Parent
		end

		return parent == frame
	end

	local function controlHeld(): boolean
		return input.modifiers.LeftControl == true or input.modifiers.RightControl == true
	end

	local function selectSurface(at: Vector2?): (string?, GuiObject?)
		local point = at or input:position(frame)
		if
			frame:GetAttribute("PFXBodyPassive") == true
			or not frame.Visible
			or not input.widget.Enabled
			or not inside(frame, point)
		then
			return nil, nil
		end

		local parent: Instance? = frame.Parent
		while parent do
			if parent:IsA("GuiObject") and not parent.Visible then
				return nil, nil
			end

			parent = parent.Parent
		end

		if controlHeld() or input.active then
			return "Held", nil
		end

		if input:modalBlocked(frame) then
			return "Modal", nil
		end

		for target in holds do
			if visible(target, point) and inside(target, point) then
				return "Number", target
			end
		end

		local numbers = input.wheel
		local field = if numbers and numbers.at then numbers.at(frame, point) else nil
		if field and visible(field, point) then
			return "Number", field
		end

		for nested in scrollers do
			if nested.Active and visible(nested, point) and inside(nested, point) then
				return "Nested", nested
			end
		end

		if visible(graph, point) and inside(graph, point) and not input:modalBlocked(graph) then
			return "Graph", graph
		end

		return nil, nil
	end

	local function extent(): number
		return math.max(
			0,
			((frame:GetAttribute("PFXContentHeight") :: number?) or 0) - PanelScale.logicalSize(frame).Y
		)
	end

	local function refresh(point: Vector2?)
		if scope.destroyed then
			return
		end

		local active = frame:GetAttribute("PFXBodyPassive") == false
		if not active and not controlled then
			return
		end

		controlled = active
		lastPoint = point or input:position(frame)
		lastActive, lastControl, lastModal = input.active, controlHeld(), input:modalBlocked(frame)
		local enabled = active
			and extent() > 0
			and not lastControl
			and not lastActive
			and selectSurface(lastPoint) == nil
		frame.ScrollingEnabled = enabled
		frame.ScrollBarThickness = if active and extent() > 0 then 5 else 0
	end

	local function reconcile()
		local current = PanelScale.canvasPosition(frame)
		local y = math.clamp(current.Y, 0, extent())
		if current.Y ~= y then
			PanelScale.setCanvasPosition(frame, Vector2.new(0, y))
		end

		refresh()
	end

	owners[frame] = function(surface, value)
		if value then
			holds[surface] = true
		else
			holds[surface] = nil
		end

		refresh()
	end

	scope:addCleanup(function()
		owners[frame] = nil
	end)

	scope:track(frame:GetPropertyChangedSignal("CanvasPosition"):Connect(function()
		local current = PanelScale.canvasPosition(frame)
		if (current - previous).Magnitude >= 1 and frame:GetAttribute("PFXBodyPassive") == false then
			close()
		end

		previous = current
		refresh()
	end))

	for _, name in { "PFXBodyPassive", "PFXContentHeight" } do
		scope:track(frame:GetAttributeChangedSignal(name):Connect(reconcile))
	end

	scope:track(frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(reconcile))
	scope:track(frame.MouseLeave:Connect(function()
		refresh()
	end))

	scope:track(UserInputService.TextBoxFocused:Connect(function(box)
		if frame:GetAttribute("PFXBodyPassive") == true or not box:IsDescendantOf(frame) then
			return
		end

		local top = PanelScale.logicalPosition(box, frame).Y
		local bottom = top + PanelScale.logicalSize(box).Y
		local height = PanelScale.logicalSize(frame).Y
		local delta = if top < 0 then top else math.max(0, bottom - height)
		if delta ~= 0 then
			PanelScale.setCanvasPosition(
				frame,
				Vector2.new(0, math.clamp(PanelScale.canvasPosition(frame).Y + delta, 0, extent()))
			)
		end
	end))

	scope:track(RunService.Heartbeat:Connect(function()
		-- Active captures can end outside the panel without another motion event.
		if controlled then
			local point = input:position(frame)
			if
				point ~= lastPoint
				or input.active ~= lastActive
				or controlHeld() ~= lastControl
				or input:modalBlocked(frame) ~= lastModal
			then
				refresh(point)
			end
		end
	end))

	return {
		refresh = refresh,
		surface = selectSurface,

		reset = function()
			PanelScale.setCanvasPosition(frame, Vector2.zero)
		end,
	}
end

return Body
