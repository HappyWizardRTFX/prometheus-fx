--!strict
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local T = require(script.Parent.DesignTokens)
local Input = require(script.Parent.InputAdapter)
local Scale = require(script.Parent.PanelScale)
local Tooltip = require(script.Parent.Tooltip)
local Placement = require(script.Parent.PopoverPlacement)

local Menu = {}
Menu.height = 28

function Menu.width(action: TextButton): number
	local text = game:GetService("TextService")
		:GetTextSize(action.Text, action.TextSize, action.Font, Vector2.new(1000, Menu.height))

	return math.ceil(text.X) + 24
end

function Menu.bind(frame: GuiObject, action: TextButton, scope: Scope.Scope, single: () -> boolean)
	action.AutoButtonColor = false

	local function hover(on: boolean)
		if single() then
			Gui.paint(
				frame,
				"BackgroundColor3",
				if on
					then Gui.tint("buttonHover", T.presets.rowHover)
					else Gui.tint("panel", Gui.colors.panel)
			)
		end
	end

	scope:track(action.MouseEnter:Connect(function()
		hover(true)
	end))

	scope:track(action.MouseLeave:Connect(function()
		hover(false)
	end))
end

function Menu.new(
	host: GuiObject,
	scope: Scope.Scope,
	input: Input.Input,
	label: string,
	layer: number,
	activate: () -> boolean
)
	local shield = Gui.frame(host, {
		Name = "RestoreMenuShield",
		Size = UDim2.fromScale(1, 1),
		Active = true,
		InputSink = Enum.InputSink.All,
		Visible = false,
		BackgroundTransparency = 1,
		ZIndex = layer,
	})
	scope:own(shield)

	local root = Gui.frame(shield, {
		Name = "RestoreMenu",
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = layer + 1,
	})
	Gui.corner(root, 6)
	Gui.stroke(root, Gui.tint("border", Gui.colors.border))

	local action = Gui.button(root, label, {
		Name = "Action",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ZIndex = layer + 2,
	})

	Menu.bind(root, action, scope, function()
		return true
	end)

	Tooltip.attach(action, label .. " — Click to apply.", scope)
	input:addModal(shield, root, scope)

	local function close()
		shield.Visible = false
	end

	local function press(event: InputObject): boolean
		if not shield.Visible or not Input.isPress(event.UserInputType) then
			return false
		end

		if input:pressConsumed(event) then
			return true
		end

		local inside = input:inside(action)
		if inside and not Input.isButton(event, "Left") then
			return true
		end

		if input:claimPress(event) then
			input:blockPress(event)
			close()

			if inside then
				activate()
			end
		end

		return true
	end

	scope:track(shield.InputBegan:Connect(press))
	scope:track(action.InputBegan:Connect(press))
	scope:track(input.widget.WindowFocusReleased:Connect(close))

	return {
		open = function(point: Vector2)
			local rect = Placement.calculate(
				Scale.logicalSize(host),
				{ x = point.X, y = point.Y, width = 0, height = 0 },
				Vector2.new(Menu.width(action), Menu.height)
			)

			root.Position, root.Size =
				UDim2.fromOffset(rect.x, rect.y), UDim2.fromOffset(rect.width, rect.height)

			shield.Visible = true
		end,

		close = close,
		press = press,
		action = action,
		shield = shield,
	}
end

return Menu
