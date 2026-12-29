--!strict
local Layout = require(script.Parent.Parent.editor.ColorRampLayout)
local Scale = require(script.Parent.PanelScale)
local Input = require(script.Parent.InputAdapter)
local Scope = require(script.Parent.Scope)
local Confirm = require(script.Parent.ConfirmDialog)
local Menu = require(script.Parent.SingleActionMenu)
local Gui = require(script.Parent.Gui)
local Cursor = require(script.Parent.CursorLease)
local RunService = game:GetService("RunService")
local TextService = game:GetService("TextService")

local Resize = {}

export type Port = {
	read: () -> Layout.Saved?,
	write: (Layout.Saved?, Layout.Saved?) -> (),
}

function Resize.new(
	root: Frame,
	ramp: Frame,
	overlay: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	changed: (Layout.Rect, boolean, boolean) -> (),
	port: Port?
)
	local stored: Layout.Saved? = nil
	local draft: Layout.Saved? = nil
	local dragging = Vector2.zero
	local lit = Vector2.zero
	local lease: Cursor.Lease? = nil
	local watch: RBXScriptConnection? = nil
	local original: Layout.Rect? = nil

	local highlight = Gui.frame(root, {
		Name = "ResizeHighlight",
		Visible = false,
		Active = false,
		Interactable = false,
		BackgroundTransparency = 1,
		ZIndex = ramp.ZIndex + 2,
	})

	local window = Gui.frame(highlight, {
		Name = "Window",
		Active = false,
		Interactable = false,
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		ZIndex = highlight.ZIndex,
	})

	local outline = Gui.frame(window, {
		Name = "Outline",
		Active = false,
		Interactable = false,
		BackgroundTransparency = 1,
		ZIndex = highlight.ZIndex + 1,
	})
	Gui.corner(outline, 8)

	Gui.stroke(outline, Gui.tint("accent", Gui.colors.accent), 2).BorderStrokePosition =
		Enum.BorderStrokePosition.Inner

	local readout = Gui.label(root, {
		Name = "ResizeReadout",
		Visible = false,
		Interactable = false,
		Text = "",
		TextSize = 11,
		TextColor3 = Gui.colors.text,
		TextXAlignment = Enum.TextXAlignment.Center,
		AnchorPoint = Vector2.new(0.5, 0.5),
		BackgroundColor3 = Gui.colors.background,
		BackgroundTransparency = 0.12,
		ZIndex = highlight.ZIndex + 2,
	})

	Gui.corner(readout, 9)
	Gui.stroke(readout, Gui.tint("accent", Gui.colors.accent), 1)
	local cursors: { [string]: Cursor.Lease } = {}

	if input.cursor then
		for _, name in { "SizeNS", "SizeEW", "SizeNWSE", "SizeNESW" } do
			cursors[name] = input.cursor.fork("rbxasset://SystemCursors/" .. name)
		end
	end

	local function available(): boolean
		return root.Visible and ramp.Visible and input.widget.Enabled and not input:modalBlocked(ramp)
	end

	local function sideAt(point: Vector2, size: Vector2): Vector2
		if point.X < 0 or point.Y < 0 or point.X > size.X or point.Y > size.Y then
			return Vector2.zero
		end

		return Vector2.new(
			if point.X <= 6 then -1 elseif point.X >= size.X - 6 then 1 else 0,
			if point.Y <= 6 then -1 elseif point.Y >= size.Y - 6 then 1 else 0
		)
	end

	local function geometry()
		if lit == Vector2.zero then
			return
		end

		highlight.AnchorPoint, highlight.Position, highlight.Size = ramp.AnchorPoint, ramp.Position, ramp.Size
		local size = Scale.logicalSize(ramp)
		local w, h = size.X, size.Y
		local x, y, width, height = 0, 0, w, h

		if lit.X ~= 0 and lit.Y ~= 0 then
			x = if lit.X < 0 then -2 else w - 18
			y = if lit.Y < 0 then -2 else h - 18
			width, height = 20, 20
		elseif lit.X ~= 0 then
			x, width = if lit.X < 0 then -2 else w - 4, 6
		else
			y, height = if lit.Y < 0 then -2 else h - 4, 6
		end

		x, y = math.round(x), math.round(y)
		window.Position, window.Size =
			UDim2.fromOffset(x, y), UDim2.fromOffset(math.round(width), math.round(height))

		outline.Position, outline.Size =
			UDim2.fromOffset(-x, -y), UDim2.fromOffset(math.round(w), math.round(h))
	end

	scope:track(ramp:GetPropertyChangedSignal("AbsoluteSize"):Connect(geometry))

	local function light(side: Vector2)
		if side == lit then
			return
		end

		local wasLit = lit ~= Vector2.zero
		lit = side
		highlight.Visible = side ~= Vector2.zero

		if lease then
			lease.stop()
			lease = nil
		end

		if side == Vector2.zero then
			if watch then
				watch:Disconnect()
				watch = nil
			end

			return
		end

		local name = if side.X == 0
			then "SizeNS"
			elseif side.Y == 0 then "SizeEW"
			elseif side.X == side.Y then "SizeNWSE"
			else "SizeNESW"
		lease = cursors[name]
		if lease then
			lease.start()
		end

		geometry()

		if not wasLit then
			watch = RunService.Heartbeat:Connect(function()
				if not available() then
					if dragging ~= Vector2.zero then
						input:finish(true)
					else
						light(Vector2.zero)
					end
				end
			end)
		end
	end

	local function showReadout(rect: Layout.Rect, extent: number)
		local side = dragging
		if side == Vector2.zero then
			readout.Visible = false
			return
		end

		local width, height = math.round(rect.width), math.round(rect.height)
		local text = if side.X == 0
			then "Height " .. height
			elseif side.Y == 0 then "Width " .. width
			else width .. " × " .. height

		local start = original :: Layout.Rect
		local minimum = math.min(140, math.max(1, extent - 20), start.width)
		local atMin = (side.Y ~= 0 and math.abs(rect.height - Layout.minHeight) < 1e-5)
			or (side.X ~= 0 and math.abs(rect.width - minimum) < 1e-5)

		local atMax = (side.Y ~= 0 and math.abs(rect.height - Layout.maxHeight) < 1e-5)
			or (side.X < 0 and rect.x <= 10)
			or (side.X > 0 and rect.x + rect.width >= extent - 10)
		text ..= if atMin then " (min)" elseif atMax then " (max)" else ""
		readout.Text = text
		readout.Size =
			UDim2.fromOffset(TextService:GetTextSize(text, 11, readout.Font, Vector2.new(300, 18)).X + 22, 18)
		readout.Position = UDim2.fromOffset(rect.x + rect.width / 2, rect.y + rect.height / 2)
		readout.Visible = true
	end

	local function read(): Layout.Saved?
		return if port then port.read() else stored
	end

	local function render(fromGesture: boolean?)
		local size = draft or read()
		local extent = Scale.logicalSize(root).X
		local rect = Layout.rect(extent, size)
		changed(rect, size ~= nil, fromGesture == true)
		geometry()
		showReadout(rect, extent)
	end

	local function write(nextSize: Layout.Saved?, expected: Layout.Saved?)
		if port then
			port.write(nextSize, expected)
		elseif stored == expected then
			stored = nextSize
		end

		render(true)
	end

	local dialog = Confirm.get(input)
	local reset = Menu.new(overlay, scope, input, "Restore default size", 68, function()
		local before = read()

		return dialog.show(
			ramp,
			"Restore the default gradient size?",
			"Reset the gradient rectangle.",
			"Restore size",
			function(accepted)
				if accepted and root.Visible then
					write(nil, before)
				end

				return true
			end,
			"Pointer"
		)
	end)

	local function fromModifiers(ctrl: boolean, shift: boolean, alt: boolean): boolean
		local allowed = available()
		if dragging ~= Vector2.zero and (not ctrl or not allowed) then
			input:finish(not allowed)
			return false
		end

		local side = if dragging ~= Vector2.zero
			then dragging
			elseif allowed and ctrl and not shift and not alt then sideAt(
				input:position(ramp),
				Scale.logicalSize(ramp)
			)
			else Vector2.zero
		light(side)

		return side ~= Vector2.zero
	end

	local function hover(event: InputObject): boolean
		if
			not root.Visible
			or (event.UserInputType ~= Enum.UserInputType.MouseMovement and not Input.isButton(event, "Left"))
		then
			return false
		end

		return fromModifiers(Input.eventModifiers(event))
	end

	local function modifier(event: InputObject, down: boolean)
		if event.KeyCode == Enum.KeyCode.LeftControl or event.KeyCode == Enum.KeyCode.RightControl then
			if down then
				local _, shift, alt = Input.eventModifiers(event)
				fromModifiers(true, shift, alt)
			else
				fromModifiers(false, false, false)
			end
		end
	end

	scope:track(root.InputBegan:Connect(function(event)
		modifier(event, true)
	end))

	scope:track(root.InputEnded:Connect(function(event)
		modifier(event, false)
	end))

	scope:track(input.widget.WindowFocusReleased:Connect(function()
		light(Vector2.zero)
	end))

	scope:addCleanup(function()
		light(Vector2.zero)
	end)

	local function press(event: InputObject): boolean
		if not root.Visible or not input:inside(ramp) or input.active or input:isBlocked(event, ramp) then
			return false
		end

		if Input.isButton(event, "Middle") and not input:modified(event) then
			if input:claimPress(event) then
				input:blockPress(event)
				reset.open(input:position(overlay))
			end

			return true
		end

		if not Input.isButton(event, "Left") then
			return false
		end

		local gesture = input:snapshot(event, "drag", ramp)
		if not gesture.ctrl or gesture.alt or gesture.shift then
			return false
		end

		local side = sideAt(input:position(ramp), Scale.logicalSize(ramp))
		if side == Vector2.zero or not input:claimPress(event) then
			return side ~= Vector2.zero
		end

		input:blockPress(event)
		local width = math.max(1, Scale.logicalSize(root).X)
		local before = read()
		local baseline = Layout.rect(width, before)
		local start = input:position(root)
		input:begin(event, root, function(_, delta)
			draft = Layout.drag(baseline, width, side, delta)
			render(true)
		end, function(cancelled)
			draft, original, dragging = nil, nil, Vector2.zero
			light(Vector2.zero)
			local delta = input:position(root) - start
			if not cancelled and root.Visible and delta.Magnitude >= 4 then
				write(Layout.drag(baseline, width, side, delta), before)
			else
				render(true)
			end
		end, true, nil, nil, overlay)

		dragging, original = side, baseline
		light(side)
		showReadout(baseline, width)

		return true
	end

	return {
		press = press,
		hover = hover,
		modifier = modifier,

		cursorStatus = function()
			return if lease then lease.status() else "Idle"
		end,

		render = render,
		menu = reset,

		close = function()
			if dragging ~= Vector2.zero then
				input:finish(true)
			end

			light(Vector2.zero)
			reset.close()
			dialog.dismiss(ramp)
		end,
	}
end

return Resize
