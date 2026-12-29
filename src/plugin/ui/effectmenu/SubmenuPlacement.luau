--!strict
-- Places the small menu next to its row.
local PanelScale = require(script.Parent.Parent.PanelScale)
local SingleActionMenu = require(script.Parent.Parent.SingleActionMenu)
local Gui = require(script.Parent.Parent.Gui)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Context = require(script.Parent.Context)

local SubmenuPlacement = {}

-- Creates placeSubmenu.
function SubmenuPlacement.create(menu: Context.Context)
	local host = menu.host
	local list = menu.list
	local submenu = menu.submenu
	local subButtons = menu.subButtons

	local function placeSubmenu()
		local row = menu.subId and menu.presetRows[menu.subId]
		if not row or not row.button.Visible or not menu.opened then
			submenu.Visible = false
			return
		end

		local size = PanelScale.logicalSize(host)
		local position = PanelScale.logicalPosition(row.button, host)
		local bottom = position.Y + PanelScale.logicalSize(row.button).Y
		if
			bottom <= PanelScale.logicalPosition(list, host).Y
			or position.Y
				>= PanelScale.logicalPosition(list, host).Y + PanelScale.logicalSize(list, host).Y
		then
			submenu.Visible = false
			menu.subId, menu.subWire = nil, nil
			return
		end

		local item = row.item
		local target = menu.model.ports.target()
		local canApply = target ~= nil and not item.readonly and not menu.busy and item.group == nil
		local apply = subButtons.Apply
		apply.Text = if target then "Apply to " .. target.Name else "Apply to open emitter"
		apply.Active, apply.TextColor3 = canApply, if canApply then Gui.colors.text else Gui.colors.dim
		menu.hint(
			apply,
			if canApply
				then "Apply this preset. Ctrl+Z to undo."
				elseif
					item.group
				then "Group presets create new effects; they cannot be applied to one emitter."
				else "Open an emitter in the editor first."
		)

		local count = if item.id == "classic" then 1 else 3
		menu.singleAction = count == 1
		menu.applyHover = menu.applyHover or apply:FindFirstChild("HoverStroke") :: UIStroke?
		if menu.applyHover then
			menu.applyHover.Parent = if menu.singleAction then nil else apply
		end

		apply.AutoButtonColor = not menu.singleAction
		apply.Position = if menu.singleAction then UDim2.fromOffset(0, 0) else UDim2.fromOffset(5, 5)
		apply.Size = if menu.singleAction then UDim2.fromScale(1, 1) else UDim2.new(1, -10, 0, 24)

		Gui.paint(
			menu.subStroke,
			"Color",
			if menu.singleAction
				then Gui.tint("border", Gui.colors.border)
				else Gui.tint("chipStroke", Tokens.colors.chipStroke)
		)

		Gui.paint(
			submenu,
			"BackgroundColor3",
			if menu.singleAction
				then Gui.tint("panel", Gui.colors.panel)
				else Gui.tint("presetSubMenu", Tokens.presets.subMenuBg)
		)

		local contentHeight = if menu.singleAction then SingleActionMenu.height else count * 24 + 10
		subButtons.Rename.Visible, subButtons.Delete.Visible = count == 3, count == 3
		subButtons.Rename.Active, subButtons.Delete.Active =
			not menu.busy and not item.readonly, not menu.busy and not item.readonly

		local width, height =
			math.max(1, math.min(190, size.X - 8)), math.max(1, math.min(contentHeight, size.Y - 8))

		local x = position.X + PanelScale.logicalSize(row.button).X + 4
		if x + width + 4 > size.X then
			x = position.X - width - 4
		end

		submenu.Position = UDim2.fromOffset(
			math.clamp(x, 4, math.max(4, size.X - width - 4)),
			math.clamp(position.Y, 4, math.max(4, size.Y - height - 4))
		)
		submenu.Size, submenu.CanvasSize = UDim2.fromOffset(width, height), UDim2.fromOffset(0, contentHeight)
		submenu.Visible = true
	end
	menu.placeSubmenu = placeSubmenu
end

return SubmenuPlacement
