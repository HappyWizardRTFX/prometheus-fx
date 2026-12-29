--!strict
-- Opens, resizes and closes the menu.
local Gui = require(script.Parent.Parent.Gui)
local Input = require(script.Parent.Parent.InputAdapter)
local PanelScale = require(script.Parent.Parent.PanelScale)
local Numeric = require(script.Parent.Parent.NumericControl)
local Context = require(script.Parent.Context)

local Opening = {}

-- Creates the functions that open and resize the menu.
function Opening.create(flip: Context.Context)
	local canvas = flip.canvas
	local scope = flip.scope
	local input = flip.input
	local ports = flip.ports
	local menuTop = flip.menuTop
	local defaultWidth = flip.defaultWidth
	local menuHeight = flip.menuHeight
	local shield = flip.shield
	local menu = flip.menu
	local closeMenu = flip.closeMenu
	local multiply = flip.multiply
	local columnsBox = flip.columnsBox
	local rowsBox = flip.rowsBox
	local bothBox = flip.bothBox

	local function resize()
		local compact = ports.smallParent ~= nil and ports.smallParent:GetAttribute("PFXSmallLayout") == true
		local parent = if compact then ports.smallParent :: Frame else canvas
		if menu.Parent ~= parent then
			closeMenu()
			menu.Parent, shield.Parent = parent, parent
		end

		local viewport = PanelScale.logicalSize(parent)
		local top = if compact
			then math.clamp(
				PanelScale.logicalPosition(canvas, parent).Y + menuTop,
				6,
				math.max(6, viewport.Y - menuHeight - 6)
			)
			else menuTop
		menu.Position = UDim2.new(1, -6, 0, top)

		local width = math.max(1, math.min(flip.requestedWidth, viewport.X - 12))
		menu.Size = UDim2.fromOffset(width, math.max(0, math.min(menuHeight, viewport.Y - top - 6)))
		if viewport.X < 140 or menu.Size.Y.Offset < 28 then
			closeMenu()
			return
		end

		local rowWidth = width - 10
		local tileWidth = math.floor((width - 19) / 4)

		for index, tile in flip.tiles do
			tile.button.Position = UDim2.fromOffset(5 + (index - 1) * (tileWidth + 3), 20)
			tile.button.Size = UDim2.fromOffset(tileWidth, 36)
			tile.caption.Size = UDim2.fromOffset(tileWidth, 12)
			tile.icon.Position = UDim2.fromOffset(math.floor((tileWidth - 15) / 2), 5)
		end

		flip.custom.Size = UDim2.fromOffset(rowWidth, 24)
		local fieldWidth = if rowWidth >= 149 then 32 elseif rowWidth >= 124 then 28 else 26
		local rowsX = if width >= defaultWidth then 103 + width - defaultWidth else rowWidth - 2 - fieldWidth
		local multiplyWidth = if width >= defaultWidth then 14 else 12
		local multiplyX = rowsX - multiplyWidth
		local colsX = multiplyX - fieldWidth
		flip.customLabel.Size = UDim2.fromOffset(if width >= defaultWidth then 49 else colsX - 12, 24)

		columnsBox.Position, rowsBox.Position = UDim2.fromOffset(colsX, 2), UDim2.fromOffset(rowsX, 2)
		columnsBox.Size, rowsBox.Size = UDim2.fromOffset(fieldWidth, 20), UDim2.fromOffset(fieldWidth, 20)
		multiply.Position, multiply.Size = UDim2.fromOffset(multiplyX, 0), UDim2.fromOffset(multiplyWidth, 24)
		bothBox.Position, bothBox.Size = columnsBox.Position, UDim2.fromOffset(rowsX + fieldWidth - colsX, 20)
		flip.divider.Size = UDim2.fromOffset(width - 18, 1)
		flip.speedUnit.Size = UDim2.fromOffset(math.min(30, width - 112), 20)
	end
	flip.resize = resize

	local function showMenu(): boolean
		resize()

		if not flip.showing or menu.Size.X.Offset < 128 or menu.Size.Y.Offset < 28 then
			return false
		end

		if not menu.Visible then
			menu.CanvasPosition = Vector2.zero
			menu.Visible, shield.Visible = true, true
		end

		return true
	end

	local function toggleMenu(): boolean
		return closeMenu(true) or showMenu()
	end
	flip.toggleMenu = toggleMenu

	local function focusField(box: TextBox): boolean
		if not showMenu() then
			return false
		end

		if box == bothBox and not box.Visible then
			box.Text = if flip.state.FlipbookSizeX == flip.state.FlipbookSizeY
				then tostring(flip.state.FlipbookSizeX)
				else ""

			bothBox.Visible = true
			columnsBox.Visible, rowsBox.Visible, multiply.Visible = false, false, false
		end

		local ownEpoch = flip.epoch
		Numeric.selectAll(box, function()
			return menu.Visible and flip.epoch == ownEpoch
		end)

		return true
	end
	flip.focusField = focusField

	scope:track(multiply.Activated:Connect(function()
		focusField(bothBox)
	end))

	local grip = Gui.button(menu, "", {
		Name = "ResizeLayout",
		Size = UDim2.new(0, 4, 1, 0),
		BackgroundTransparency = 1,
		ZIndex = 63,
	})
	flip.grip = grip

	local cursor = if input.cursor then input.cursor.fork("rbxasset://SystemCursors/SizeEW") else nil
	if cursor then
		scope:track(grip.MouseEnter:Connect(cursor.start))
		scope:track(grip.MouseLeave:Connect(cursor.stop))

		scope:track(menu:GetPropertyChangedSignal("Visible"):Connect(function()
			if not menu.Visible then
				cursor.stop()
			end
		end))

		scope:addCleanup(cursor.stop)
	end

	local function setWidth(width: number): boolean
		flip.requestedWidth = math.max(defaultWidth, math.round(width))
		resize()
		return true
	end
	flip.setWidth = setWidth

	scope:track(grip.InputBegan:Connect(function(event)
		local maxWidth = math.floor(PanelScale.logicalSize(menu.Parent :: GuiObject).X - 12)
		if
			maxWidth <= defaultWidth
			or not Input.isButton(event, "Left")
			or input:isBlocked(event, menu)
			or not input:claimPress(event)
		then
			return
		end

		local previous, start = flip.requestedWidth, menu.Size.X.Offset
		input:begin(event, canvas, function(_, delta)
			setWidth(math.clamp(start - delta.X, defaultWidth, maxWidth))
		end, function(cancel)
			if cancel then
				setWidth(previous)
			elseif flip.requestedWidth ~= previous and ports.record then
				local chosen = flip.requestedWidth
				ports.record("Resize flipbook layout", function()
					return setWidth(previous)
				end, function()
					return setWidth(chosen)
				end)
			end
		end, true, nil, nil, canvas)
	end))
end

return Opening
