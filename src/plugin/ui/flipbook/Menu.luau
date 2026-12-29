--!strict
-- The menu with the grid and the speed.
local Gui = require(script.Parent.Parent.Gui)
local Input = require(script.Parent.Parent.InputAdapter)
local Draft = require(script.Parent.Parent.TextDraft)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Menu = {}

-- Creates the menu and closes it.
function Menu.create(flip: Context.Context)
	local canvas = flip.canvas
	local scope = flip.scope
	local input = flip.input
	local ports = flip.ports
	local layout = flip.layout

	local menuTop, defaultWidth, menuHeight = 86, 159, 118
	flip.menuTop, flip.defaultWidth, flip.menuHeight = menuTop, defaultWidth, menuHeight
	flip.requestedWidth = defaultWidth

	local shield = Gui.frame(canvas, {
		Name = "FlipbookMenuShield",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Active = true,
		Visible = false,
		ZIndex = 59,
	})
	flip.shield = shield

	local menu = Gui.scroller(canvas, {
		Name = "PreviewFlipbookMenu",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, menuTop),
		Size = UDim2.fromOffset(defaultWidth, menuHeight),
		CanvasSize = UDim2.fromOffset(0, menuHeight),
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		BackgroundTransparency = 0,
		Active = true,
		Visible = false,
		ZIndex = 60,
	})
	flip.menu = menu

	Gui.corner(menu, 6)
	Gui.stroke(menu, Gui.tint("border", Gui.colors.border))
	input:addModal(shield, menu, scope)

	flip.owner = {
		closed = false,
		message = "",

		emit = function(self: any)
			ports.notice(self.message)
		end,
	}

	flip.revision, flip.epoch = 0, 0
	local fields: {
		{
			box: TextBox,
			draft: typeof(Draft.bind(nil :: any, nil :: any, nil :: any, nil :: any)),
			read: () -> number,
		}
	} =
		{}
	flip.fields = fields

	flip.pendingCustom = nil

	local function closeMenu(commit: boolean?): boolean
		if not menu.Visible then
			return false
		end

		for _, item in fields do
			if input.activeSurface == item.box then
				input:finish(not commit)
			end

			if commit and (item.draft.editing() or item.box:IsFocused()) then
				if not item.draft.commit() then
					return false
				end
			end

			item.draft.cancel()

			if item.box:IsFocused() then
				item.box:ReleaseFocus(false)
			end
		end

		menu.Visible, shield.Visible = false, false
		flip.epoch += 1
		return true
	end
	flip.closeMenu = closeMenu

	scope:track(input.widget.WindowFocusReleased:Connect(function()
		closeMenu()
	end))

	local function choose(value: Enum.ParticleFlipbookLayout): boolean
		return ports.apply({ layout = value })
	end
	flip.choose = choose

	local function resetSingle(): boolean
		return choose(Helpers.layouts.None)
	end
	flip.resetSingle = resetSingle

	scope:track(shield.InputBegan:Connect(function(event)
		if
			Input.isPress(event.UserInputType)
			and not input:inside(menu)
			and not input:pressConsumed(event)
		then
			input:blockPress(event)

			if Input.isButton(event, "Right") and input:inside(layout) then
				resetSingle()
			else
				closeMenu(true)
			end
		end
	end))

	scope:track(layout.InputBegan:Connect(function(event)
		if Input.isButton(event, "Right") and not input:isBlocked(event, layout) then
			input:blockPress(event)
			resetSingle()
		end
	end))
end

return Menu
