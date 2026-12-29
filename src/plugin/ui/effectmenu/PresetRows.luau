--!strict
-- One row for every preset.
local PanelScale = require(script.Parent.Parent.PanelScale)
local GuiService = game:GetService("GuiService")
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Scope = require(script.Parent.Parent.Scope)
local Pointer = require(script.Parent.Parent.PointerGeometry)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local QuickCodec = require(script.Parent.Parent.Parent.editor.QuickFavoriteCodec)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local PresetRows = {}

-- Creates the picture, the name and the buttons of one row.
local function buildRow(menu: Context.Context, item: Context.Item): (Context.Row, Frame)
	local ownScope = Scope.new()
	local rowButton = Gui.button(menu.list, "", {
		Name = "Preset_" .. item.id,
		Size = UDim2.new(1, 0, 0, 24),
		BackgroundTransparency = 1,
		ZIndex = 76,
		AutoButtonColor = false,
		Selectable = true,
	})
	ownScope:own(rowButton)

	Registry.tag(rowButton, QuickCodec.effectId(item.id))
	Helpers.corner(rowButton, 4)
	local rowStroke = Gui.stroke(rowButton, Gui.tint("selStroke", Tokens.colors.selStroke, nil, true))
	rowStroke.Enabled = false

	local missing = Gui.frame(rowButton, {
		Name = "PresetPicture",
		Position = UDim2.fromOffset(6, 3),
		Size = UDim2.fromOffset(18, 18),
		BackgroundColor3 = Gui.tint("presetMissingPicture", Tokens.presets.missingPicture),
		ZIndex = 77,
		Active = false,
		Selectable = false,
	})
	Gui.corner(missing, 3)

	local picture = Instance.new("ImageLabel")
	picture.Name, picture.BackgroundTransparency, picture.ZIndex = "Texture", 1, 77
	picture.Position, picture.Size, picture.ScaleType =
		UDim2.fromOffset(1, 1), UDim2.fromOffset(16, 16), Enum.ScaleType.Fit
	picture.Active, picture.Selectable, picture.Visible, picture.Parent = false, false, false, missing

	local label = Gui.label(rowButton, {
		Name = "PresetTitle",
		Text = item.name,
		Position = UDim2.fromOffset(31, 0),
		Size = UDim2.new(1, -61, 1, 0),
		Font = Enum.Font.Gotham,
		TextSize = 11,
		RichText = false,
		ZIndex = 77,
	})

	local more = Gui.button(rowButton, "", {
		Name = "PresetMore",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		ZIndex = 78,
		Visible = false,
		AutoButtonColor = false,
	})

	local currentDot = Gui.frame(rowButton, {
		Name = "CurrentPreset",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -29, 0.5, 0),
		Size = UDim2.fromOffset(4, 4),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		BorderSizePixel = 0,
		Visible = false,
		ZIndex = 77,
		Active = false,
	})
	Gui.corner(currentDot, 2)

	Helpers.corner(more, 4)

	local moreVisual = Gui.frame(more, {
		Name = "ButtonVisual",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		BackgroundColor3 = Gui.tint("presetMorePressed", Tokens.presets.morePressed),
		ZIndex = 78,
	})
	Gui.corner(moreVisual, 4)

	Icons.mount(more, "More", Gui.colors.muted, 14)
	menu.hint(more, "Preset actions")

	local row: Context.Row = {
		id = item.id,
		item = item,
		scope = ownScope,
		button = rowButton,
		name = label,
		picture = picture,
		missing = missing,
		more = more,
		hover = false,
		stroke = rowStroke,
		dot = currentDot,
	}

	return row, moreVisual
end

-- Creates the rows.
function PresetRows.create(menu: Context.Context)
	local getMode = menu.getMode
	local model = menu.model
	local presetRows = menu.presetRows
	local bindAction = menu.bindAction

	local function paintRow(row: Context.Row)
		local focused = GuiService.SelectedObject
		local inRow = focused ~= nil and (focused == row.button or focused:IsDescendantOf(row.button))
		local selected = model.view and model.view.current == row.id
		local keyboardSelected = menu.selectedId == row.id
		Gui.paint(
			row.button,
			"BackgroundColor3",
			if row.id == "classic" and selected
				then Gui.tint("accent", Gui.colors.accent, nil, true)
				else if selected or keyboardSelected
					then Gui.tint("selection", Tokens.colors.selFill, nil, true)
					else Gui.tint("presetRowHover", Tokens.presets.rowHover)
		)

		row.button.BackgroundTransparency = if selected or keyboardSelected or row.hover then 0 else 1
		row.stroke.Enabled = selected == true
		row.dot.Visible = selected == true
		row.more.Visible = row.hover or inRow or menu.subId == row.id
		row.more.Active = not menu.busy and not row.item.readonly
		row.name.TextColor3 = if row.id == "classic" and selected
			then Tokens.colors.primaryText
			else if row.item.readonly or (row.item.group ~= nil and getMode() == "Emitter")
				then Gui.colors.dim
				else Gui.colors.text
	end
	menu.paintRow = paintRow

	local function pointPreset(id: string): boolean
		if menu.presentation == "Ring" then
			if not menu.opened or menu.destroyed or menu.busy or model.draft then
				return false
			end

			local item = menu.itemFor(id)
			local visible = false

			for _, shownItem in menu.ringItems do
				if shownItem.id == id and item and shownItem.wire == item.wire then
					visible = true
					break
				end
			end

			if not visible or not item or not menu.canCreate(item, getMode()) then
				return false
			end

			if not model:pointCurrent(id, item.wire) then
				return false
			end

			menu.selectedId = id
			return true
		end

		local row = presetRows[id]
		if
			not menu.opened
			or menu.destroyed
			or menu.busy
			or model.draft
			or not row
			or row.scope.destroyed
			or not row.button.Visible
		then
			return false
		end

		if not model:pointCurrent(id, row.item.wire) then
			return false
		end

		menu.selectedId = id

		for _, other in presetRows do
			paintRow(other)
		end

		return true
	end
	menu.pointPreset = pointPreset

	local function canCreateAt(row: Context.Row, point: Vector2): boolean
		if
			menu.dialog.owns(menu.frame) or not Pointer.contains(point, PanelScale.logicalSize(row.button))
		then
			return false
		end

		return not row.more.Visible
			or not Pointer.contains(
				point - (PanelScale.logicalPosition(row.more, row.button)),
				PanelScale.logicalSize(row.more)
			)
	end
	menu.canCreateAt = canCreateAt

	local function removeRows()
		for id, row in presetRows do
			menu.pictures:remove(row.picture)
			row.scope:destroy()
			presetRows[id] = nil
		end
	end
	menu.removeRows = removeRows

	local function makeRow(item: Context.Item): Context.Row
		local row, moreVisual = buildRow(menu, item)
		local ownScope, rowButton, more = row.scope, row.button, row.more

		local function identity(): (string?, string?)
			return row.id, row.item.wire
		end

		bindAction(rowButton, ownScope, "Create", identity, function()
			return canCreateAt(row, menu.input:position(rowButton))
		end)

		bindAction(more, ownScope, "More", identity)
		ownScope:track(rowButton.MouseEnter:Connect(function()
			row.hover = true
			pointPreset(row.id)
			paintRow(row)
		end))

		ownScope:track(rowButton.MouseLeave:Connect(function()
			row.hover = false
			paintRow(row)
		end))

		ownScope:track(more.MouseEnter:Connect(function()
			moreVisual.BackgroundTransparency = 0
		end))

		ownScope:track(more.MouseLeave:Connect(function()
			moreVisual.BackgroundTransparency = 1
		end))

		return row
	end
	menu.makeRow = makeRow
end

return PresetRows
