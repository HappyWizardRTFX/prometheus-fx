--!strict
local PanelScale = require(script.Parent.PanelScale)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Names = require(script.Parent.Parent.editor.ShortcutNames)
local Shape = require(script.Parent.Parent.editor.ShapeSelection)
local Tokens = require(script.Parent.DesignTokens)
local Tooltip = require(script.Parent.Tooltip)
local Placement = require(script.Parent.PopoverPlacement)

local Menu = {}
local keyShapeHints: { [string]: string } = {
	Auto = "Smooth — Curve bends smoothly through the point.",
	Linear = "Linear — Straight line between points.",
	Constant = "Step — Holds flat, then jumps at the next point.",
	Break = "Broken — Left and right sides can bend at different angles.",
	Weighted = "Tangents — Show handles so you can pull the curve angle and length.",
}

Menu.names = { "Auto", "Linear", "Constant", "Break", "Weighted" }

function Menu.new(root: Frame, scope: Scope.Scope, choose: (string) -> (), bindings: { [string]: string }?)
	local frame = Gui.scroller(root, {
		Name = "KeyModeMenu",
		Active = true,
		Visible = false,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Size = UDim2.fromOffset(196, 166),
		BackgroundTransparency = 0,
		CanvasSize = UDim2.fromOffset(0, 166),
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 60,
	})
	Gui.corner(frame, 6)
	Gui.stroke(frame, Gui.tint("border", Gui.colors.border))

	Gui.frame(frame, {
		Name = "ShapeDivider",
		Position = UDim2.fromOffset(9, 127),
		Size = UDim2.fromOffset(178, 1),
		BackgroundColor3 = Gui.tint("menuDivider", Tokens.colors.menuDivider),
		Interactable = false,
		ZIndex = 61,
	})

	local buttons: { TextButton } = {}
	local checks: { TextLabel } = {}
	local hints: { TextLabel } = {}
	local hovered: string? = nil
	local function paint(i: number, name: string)
		local selected = buttons[i]:GetAttribute("SelectedState")
		local ghost = name == "Weighted" and hovered == name and buttons[i].Active and selected == "None"
		checks[i].Text = if selected == "All" or ghost
			then "\u{2713}"
			elseif selected == "Mixed" then (if name == "Weighted" then "\u{2013}" else "-")
			else ""

		checks[i].TextColor3 = if ghost then Gui.colors.dim else Gui.colors.blue
	end

	local function hover(name: string?)
		hovered = name

		for i, row in Menu.names do
			paint(i, row)
		end
	end

	local opening = 0
	local heldConnection: RBXScriptConnection? = nil
	local openedAt = Vector2.zero

	local function close()
		frame.Visible = false
		hover(nil)

		if heldConnection then
			heldConnection:Disconnect()
			heldConnection = nil
		end
	end

	local function place()
		if PanelScale.logicalSize(root).X < 56 or PanelScale.logicalSize(root).Y < 32 then
			close()
			return
		end

		local rect = Placement.calculate(
			PanelScale.logicalSize(root),
			{ x = openedAt.X, y = openedAt.Y - 4, width = 0, height = 0 },
			Vector2.new(196, 166)
		)

		frame.Position, frame.Size =
			UDim2.fromOffset(rect.x, rect.y), UDim2.fromOffset(rect.width, rect.height)

		for i, button in buttons do
			button.Size = UDim2.new(1, -10, 0, 28)
			hints[i].Visible = rect.width >= 180
			checks[i].Position = UDim2.new(1, -21, 0, 4)
		end
	end

	local function apply(name: string)
		for i, n in Menu.names do
			if name == n and buttons[i].Active then
				close()
				choose(name)
				return
			end
		end
	end

	for i, name in Menu.names do
		local button = Gui.button(frame, "", {
			Name = name,
			Position = UDim2.fromOffset(5, if name == "Weighted" then 133 else 5 + (i - 1) * 30),
			Size = UDim2.fromOffset(186, 28),
			ZIndex = 61,
		})
		local icon = Icons.mount(button, name, Gui.colors.muted, 18)
		icon.Position = UDim2.fromOffset(15, 14)

		Gui.label(button, {
			Text = if name == "Weighted"
				then "Tangents"
				else if name == "Auto"
					then "Smooth"
					else if name == "Break"
						then "Broken"
						else if name == "Constant" then "Step" else name,
			Position = UDim2.fromOffset(31, 0),
			Size = UDim2.fromOffset(68, 28),
			TextSize = 11,
			ZIndex = 62,
		})

		local hint = Gui.label(button, {
			Text = "",
			Position = UDim2.fromOffset(98, 0),
			Size = UDim2.fromOffset(64, 28),
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Right,
			ZIndex = 62,
		})

		local check = Gui.label(button, {
			Text = "",
			Position = UDim2.fromOffset(165, 4),
			Size = UDim2.fromOffset(17, 20),
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 62,
		})

		table.insert(buttons, button)
		table.insert(checks, check)
		table.insert(hints, hint)
		Tooltip.attach(button, keyShapeHints[name] or name, scope)

		scope:track(button.MouseEnter:Connect(function()
			hover(name)
		end))

		scope:track(button.MouseLeave:Connect(function()
			if hovered == name then
				hover(nil)
			end
		end))

		scope:track(button.Activated:Connect(function()
			apply(name)
		end))
	end

	local function update(s: Session.Session?)
		local state = Shape.read(s)

		for i, name in Menu.names do
			local selected = Shape.selection(state, name)
			buttons[i].Active = Shape.enabled(state, name)
			buttons[i]:SetAttribute("SelectedState", selected)
			paint(i, name)
			hints[i].Text = Names.display(if bindings then bindings[name] or "" else "")
		end
	end

	local function open(position: Vector2, s: Session.Session?, event: InputObject?)
		close()
		update(s)
		openedAt = position
		frame.Visible = true
		place()
		opening = os.clock()

		if event then
			heldConnection = event:GetPropertyChangedSignal("UserInputState"):Connect(function()
				if event.UserInputState == Enum.UserInputState.Cancel then
					close()
				elseif event.UserInputState == Enum.UserInputState.End then
					if hovered then
						apply(hovered)
					elseif os.clock() - opening > 0.25 then
						close()
					end
				end
			end)
		end
	end

	scope:track(root.Destroying:Connect(close))
	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if frame.Visible then
			place()
		end
	end))

	scope:addCleanup(close)

	return {
		frame = frame,
		buttons = buttons,
		open = open,
		update = update,
		hover = hover,
		apply = apply,
		close = close,

		justOpened = function()
			return os.clock() - opening < 0.05
		end,
	}
end

return Menu
