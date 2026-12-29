--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Input = require(script.Parent.InputAdapter)
local Scope = require(script.Parent.Scope)
local Cursor = require(script.Parent.CursorLease)
local Run = game:GetService("RunService")

local Resize = {}

type Box = { x: number, y: number, w: number, h: number }

function Resize.new(
	root: Frame,
	frame: Frame,
	scope: Scope.Scope,
	input: Input.Input?,
	requested: () -> Vector2,
	saved: (Vector2, Vector2) -> (),
	position: (() -> Vector2)?,
	beforeGesture: (() -> boolean)?,
	minimumSize: Vector2?
)
	local rectangle: Box? = nil
	local gesture: Box? = nil
	local gestureName: string? = nil
	local handles: { [string]: TextButton } = {}
	local lastSize = Vector2.zero
	local heartbeat: RBXScriptConnection? = nil
	local hovered: string? = nil
	local cursorSource: Cursor.Lease? = nil
	local leases: { [string]: Cursor.Lease } = {}

	local icons = {
		Left = "SizeEW",
		Right = "SizeEW",
		Top = "SizeNS",
		Bottom = "SizeNS",
		TopLeft = "SizeNWSE",
		BottomRight = "SizeNWSE",
		TopRight = "SizeNESW",
		BottomLeft = "SizeNESW",
		Move = "SizeAll",
	}

	local function stopCursors()
		for _, lease in leases do
			lease.stop()
		end
	end

	local function cursor(name: string): Cursor.Lease?
		local source = if input then input.cursor else nil
		if source ~= cursorSource then
			stopCursors()
			table.clear(leases)
			cursorSource = source
		end

		if not source then
			return nil
		end

		if not leases[name] then
			leases[name] = source.fork("rbxasset://SystemCursors/" .. (icons :: { [string]: string })[name])
		end

		return leases[name]
	end

	local function hover(name: string, entering: boolean)
		if entering then
			hovered = name

			if not frame.Visible or gesture or (input and input.active) then
				return
			end

			stopCursors()
			local lease = cursor(name)
			if lease then
				lease.start()
			end
		elseif hovered == name then
			hovered = nil

			if not gesture then
				local lease = cursor(name)
				if lease then
					lease.stop()
				end
			end
		end
	end

	local function factor(): number
		local transform = frame:FindFirstChildOfClass("UIScale")
		return if transform then transform.Scale else 1
	end

	local function bounds(): (Vector2, Vector2)
		local maximum = Vector2.new(
			math.max(1, PanelScale.logicalSize(root).X - 16),
			math.max(1, PanelScale.logicalSize(root).Y - 16)
		)

		local minimum = if minimumSize then minimumSize * factor() else Vector2.new(280, 260)
		return Vector2.new(math.min(minimum.X, maximum.X), math.min(minimum.Y, maximum.Y)), maximum
	end

	local function apply(rect: Box)
		local minimum, maximum = bounds()
		local scale = factor()
		-- UDim offsets truncate fractions. Quantize in the popup's own units first.
		local function dimension(value: number, low: number, high: number): number
			local upper = math.max(1, math.floor(high / scale + 1e-5))
			local lower = math.min(upper, math.max(1, math.ceil(low / scale - 1e-5)))
			return math.clamp(math.round(value / scale), lower, upper)
		end

		local ownWidth, ownHeight =
			dimension(rect.w, minimum.X, maximum.X), dimension(rect.h, minimum.Y, maximum.Y)
		local w, h = ownWidth * scale, ownHeight * scale
		local hostSize = PanelScale.logicalSize(root)
		local x = math.clamp(math.round(rect.x), 8, math.max(8, math.floor(hostSize.X - w - 8 + 1e-5)))
		local y = math.clamp(math.round(rect.y), 8, math.max(8, math.floor(hostSize.Y - h - 8 + 1e-5)))
		rectangle = { x = x, y = y, w = w, h = h }

		frame.AnchorPoint = Vector2.zero
		frame.Position, frame.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(ownWidth, ownHeight)
	end

	local function reconcile()
		if PanelScale.logicalSize(root).X <= 0 or PanelScale.logicalSize(root).Y <= 0 then
			return
		end

		if gesture and input then
			input:finish(true)
		end

		lastSize = PanelScale.logicalSize(root)
		local size = requested()
		local place = if position then position() else Vector2.new(-1, -1)
		local w = if size.X > 0 then size.X else (PanelScale.logicalSize(root).X - 24) * 0.84
		local h = if size.Y > 0 then size.Y else math.min(640, PanelScale.logicalSize(root).Y - 24) * 0.84
		apply({
			x = if place.X >= 0 and place.Y >= 0
				then place.X
				else if rectangle then rectangle.x else (PanelScale.logicalSize(root).X - w) / 2,
			y = if place.X >= 0 and place.Y >= 0
				then place.Y
				else if rectangle then rectangle.y else (PanelScale.logicalSize(root).Y - h) / 2,
			w = w,
			h = h,
		})
	end

	local function check()
		if scope.destroyed or not frame.Visible then
			return
		end

		if PanelScale.logicalSize(root) ~= lastSize then
			reconcile()
		end

		if hovered and input and not gesture and not input:inside(handles[hovered]) then
			hovered = nil
			stopCursors()
		end
	end

	local function watch(active: boolean)
		active = active and not scope.destroyed and frame.Parent ~= nil
		if not active then
			hovered = nil
			stopCursors()

			if heartbeat then
				heartbeat:Disconnect()
				heartbeat = nil
			end
		elseif not heartbeat then
			heartbeat = Run.Heartbeat:Connect(check)
		end
	end

	local function press(name: string, event: InputObject)
		local button = handles[name]
		if
			not input
			or not frame.Visible
			or not button
			or event.UserInputType ~= Enum.UserInputType.MouseButton1
			or input:isBlocked(event, frame)
		then
			return
		end

		if beforeGesture and not beforeGesture() then
			return
		end

		if not input:claimPress(event) then
			return
		end

		local xDirection, yDirection =
			button:GetAttribute("XDirection") :: number, button:GetAttribute("YDirection") :: number

		if not rectangle then
			reconcile()
		end

		local before = table.clone(rectangle :: Box)
		local hostSize = PanelScale.logicalSize(root)
		input:begin(event, root, function(_, delta)
			if gesture ~= before then
				return
			end

			if PanelScale.logicalSize(root) ~= hostSize then
				input:finish(true)
				reconcile()
				return
			end

			if name == "Move" then
				apply({ x = before.x + delta.X, y = before.y + delta.Y, w = before.w, h = before.h })
				return
			end

			local minimum, _maximum = bounds()
			local left, right, top, bottom = before.x, before.x + before.w, before.y, before.y + before.h

			if xDirection < 0 then
				left = math.clamp(before.x + delta.X, 8, right - minimum.X)
			elseif xDirection > 0 then
				right = math.clamp(right + delta.X, left + minimum.X, PanelScale.logicalSize(root).X - 8)
			end

			if yDirection < 0 then
				top = math.clamp(before.y + delta.Y, 8, bottom - minimum.Y)
			elseif yDirection > 0 then
				bottom = math.clamp(bottom + delta.Y, top + minimum.Y, PanelScale.logicalSize(root).Y - 8)
			end

			apply({ x = left, y = top, w = right - left, h = bottom - top })
		end, function(cancel)
			gesture, gestureName = nil, nil
			local lease = cursor(name)
			if lease then
				lease.stop()
			end

			local current = rectangle :: Box

			if cancel then
				apply(before)
			elseif
				current.x ~= before.x
				or current.y ~= before.y
				or current.w ~= before.w
				or current.h ~= before.h
			then
				saved(Vector2.new(current.w, current.h), Vector2.new(current.x, current.y))
			end

			if hovered and frame.Visible and not cancel and input:inside(handles[hovered]) then
				hover(hovered, true)
			else
				hovered = nil
			end
		end, true)

		gesture, gestureName = before, name
		local lease = cursor(name)
		if lease then
			lease.start()
		end
	end

	local specs: { { any } } = {
		{ "Left", -1, 0 },
		{ "Right", 1, 0 },
		{ "Top", 0, -1 },
		{ "Bottom", 0, 1 },
		{ "TopLeft", -1, -1 },
		{ "TopRight", 1, -1 },
		{ "BottomLeft", -1, 1 },
		{ "BottomRight", 1, 1 },
		{ "Move", 0, 0 },
	}

	for _, spec in specs do
		local name, x, y = spec[1] :: string, spec[2] :: number, spec[3] :: number
		local corner = x ~= 0 and y ~= 0
		local button = Gui.button(frame, "", {
			Name = if name == "Move" then "MoveSettings" else "Resize" .. name,
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			ZIndex = frame.ZIndex + (if name == "Move" then 4 else 5),
			Position = if name == "Move"
				then UDim2.fromOffset(12, 7)
				else UDim2.new(
					if x > 0 then 1 else 0,
					if x == 0 then 10 elseif x < 0 then 0 elseif corner then -10 else -6,
					if y > 0 then 1 else 0,
					if y == 0 then 10 elseif y < 0 then 0 elseif corner then -10 else -6
				),
			Size = if name == "Move"
				then UDim2.new(1, -64, 0, 30)
				else if corner
					then UDim2.fromOffset(10, 10)
					else if x == 0 then UDim2.new(1, -20, 0, 6) else UDim2.new(0, 6, 1, -20),
		})

		local registry = require(script.Parent.Parent.editor.CommandRegistry).of(button)

		if registry then
			registry:exclude(button, button.Name, "Drag")
		end

		button:SetAttribute("PFXResizeTarget", name ~= "Move")
		button:SetAttribute("XDirection", x)
		button:SetAttribute("HintOnly", true)
		button:SetAttribute("YDirection", y)
		handles[name] = button

		scope:track(button.InputBegan:Connect(function(event)
			press(name, event)
		end))

		scope:track(button.MouseEnter:Connect(function()
			hover(name, true)
		end))

		scope:track(button.MouseLeave:Connect(function()
			hover(name, false)
		end))
	end

	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(check))
	scope:track(frame:GetPropertyChangedSignal("Visible"):Connect(function()
		watch(frame.Visible)
	end))

	if input then
		scope:track(input.widget.WindowFocusReleased:Connect(function()
			hovered = nil
			stopCursors()
		end))
	end

	scope:addCleanup(function()
		watch(false)

		if gesture and input then
			input:finish(true)
		end
	end)

	return {
		reconcile = reconcile,

		place = function(locate: (Vector2) -> Vector2)
			reconcile()
			local box = rectangle
			if box then
				local p = locate(Vector2.new(box.w, box.h))
				apply({ x = p.X, y = p.Y, w = box.w, h = box.h })
			end
		end,

		press = press,
		hover = hover,
		handles = handles,
		check = check,
		watch = watch,

		connected = function()
			return heartbeat ~= nil and heartbeat.Connected
		end,

		active = function()
			return gesture ~= nil
		end,

		contains = function()
			if not input then
				return false
			end

			if gestureName then
				return true
			end

			local p = input:position(frame)
			local size = PanelScale.logicalSize(frame)
			return p.X >= -6 and p.Y >= -6 and p.X <= size.X + 6 and p.Y <= size.Y + 6
		end,
	}
end

return Resize
