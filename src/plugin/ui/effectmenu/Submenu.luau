--!strict
-- The small menu of one preset: Apply, Rename and Delete.
local SingleActionMenu = require(script.Parent.Parent.SingleActionMenu)
local Gui = require(script.Parent.Parent.Gui)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Submenu = {}

-- Creates the menu.
function Submenu.create(menu: Context.Context)
	local scope = menu.scope

	local submenu = Gui.scroller(menu.overlay, {
		Name = "PresetActions",
		BackgroundTransparency = 0,
		BackgroundColor3 = Gui.tint("presetSubMenu", Tokens.presets.subMenuBg),
		ZIndex = 79,
		Visible = false,
		ClipsDescendants = true,
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.Y,
	})
	menu.submenu = submenu
	Gui.corner(submenu, 6)

	menu.subStroke = Gui.stroke(submenu, Gui.tint("chipStroke", Tokens.colors.chipStroke))
	menu.singleAction = false
	menu.applyHover = nil
	scope:addCleanup(function()
		if menu.applyHover and not menu.applyHover.Parent then
			menu.applyHover:Destroy()
		end
	end)

	local subButtons: { [string]: TextButton } = {}
	menu.subButtons = subButtons

	for i, action in { "Apply", "Rename", "Delete" } do
		local sub = Gui.button(submenu, action, {
			Name = action .. "Preset",
			Position = UDim2.fromOffset(5, 5 + (i - 1) * 24),
			Size = UDim2.new(1, -10, 0, 24),
			BackgroundTransparency = 1,
			TextSize = 11,
			TextXAlignment = Enum.TextXAlignment.Left,
			RichText = false,
			ZIndex = 80,
			AutoButtonColor = false,
		})
		Helpers.corner(sub, 4)

		if action == "Delete" then
			sub.TextColor3 = Tokens.presets.dangerText
		end

		subButtons[action] = sub
	end

	SingleActionMenu.bind(submenu, subButtons.Apply, scope, function()
		return menu.singleAction
	end)
end

return Submenu
