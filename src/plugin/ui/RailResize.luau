--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Tokens = require(script.Parent.ThemeTokens).actionNotice
local Icons = require(script.Parent.Icons)
local Input = require(script.Parent.InputAdapter)
local Scope = require(script.Parent.Scope)
local Bump = require(script.Parent.LimitFeedback)
local Layout = require(script.Parent.Parent.editor.RailLayout)
local Overflow = require(script.Parent.CurveOverflow)
local ColumnMenu = require(script.Parent.RailColumnMenu)
local Feedback = require(script.Parent.ButtonFeedback)

export type Column = ColumnMenu.Ports & {
	paths: TextButton,
	hide: (Layout.State, string) -> boolean,
	top: (() -> number)?,
	setTop: ((number) -> boolean)?,
	setSplit: (({ string }, { string }, { string }, number, number) -> boolean)?,
}

local Rail = {}
function Rail.new(
	rail: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	solo: TextButton,
	creation: any,
	hint: (GuiObject, string) -> (),
	get: () -> number,
	set: (number) -> (),
	save: () -> (),
	_bumpOn: () -> boolean,
	selection: any?,
	getOrder: (() -> { string })?,
	commitOrder: (({ string }, { string }, { string }?) -> boolean)?,
	column: Column?
)
	local edge = Gui.frame(rail, {
		Name = "ResizeEdge",
		Position = UDim2.new(1, -1, 0, 0),
		Size = UDim2.new(0, 2, 1, 0),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		Visible = false,
		Active = false,
		Interactable = false,
		InputSink = Enum.InputSink.None,
		ZIndex = 15,
	})

	local cursor = if input.cursor then input.cursor.fork("rbxasset://SystemCursors/SizeEW") else nil
	local bump = Bump.new(rail)
	local lastClick = -math.huge
	local clickAt = Vector2.zero
	local dragging = false
	local oldPixels = 0
	local renderedWidth = 0
	local renderedHeight = 0
	local buttons: { [string]: TextButton } = { Solo = solo, New = creation.button }

	if selection then
		buttons.Select = selection.button
	end

	if column then
		buttons.Paths = column.paths
	end

	for _, name in { "Curves", "Emitter", "Texture" } do
		local button = rail:FindFirstChild(name) :: TextButton
		buttons[name] = button
		button:SetAttribute("HintOnly", true)
	end

	for _, button in buttons do
		Feedback.attach(button).railHover()
	end

	local renderedOrder = ""
	local slots: { [number]: GuiObject } = {}
	local captions = false
	local hiddenPreview: string? = nil
	local panel = rail.Parent :: GuiObject
	local more, shield, menu, grid, flow =
		Overflow.controls(panel, rail, "MoreRail", "RailMoreShield", "RailMoreMenu")
	hint(more, "More — Show left-bar buttons that did not fit.")

	input:addModal(shield, menu)
	local cachedSoloPosition = solo.Position

	local function move(original: { string }, from: number, target: number, baseline: { string }?): boolean
		if not commitOrder or not original[from] or not original[target] or from == target then
			return false
		end

		local nextOrder = table.clone(original)
		table.remove(nextOrder, from)
		table.insert(nextOrder, target, original[from])

		return commitOrder(original, nextOrder, baseline)
	end

	local context = if column
		then ColumnMenu.new(panel, scope, input, column, function(state, from, target)
			return move(state.order, from, target, state.hidden)
		end)
		else nil

	local restoreMenu = if column
		then require(script.Parent.SingleActionMenu).new(
			panel,
			scope,
			input,
			"Restore default left column",
			103,
			column.restore
		)
		else nil

	local opened = false
	local tucked: { [string]: boolean } = {}
	local originalZ: { [GuiObject]: number } = {}
	local function popupLayer(button: TextButton, on: boolean)
		local function paint(node: Instance)
			if node:IsA("GuiObject") then
				if on and not originalZ[node] then
					originalZ[node] = node.ZIndex
					node.ZIndex += grid.ZIndex
				elseif not on and originalZ[node] then
					node.ZIndex = originalZ[node]
					originalZ[node] = nil
				end
			end
		end

		paint(button)

		for _, node in button:GetDescendants() do
			paint(node)
		end
	end

	local function layout()
		local m = Layout.measure(get())
		local height = PanelScale.logicalSize(rail).Y
		local width = PanelScale.logicalSize(panel).X
		local names: { string } = if getOrder then getOrder() else Layout.defaultOrder
		local hidden = if column then column.read().hidden else {}
		local topCount = if column and column.top then column.top() else Layout.defaultTop
		local key = table.concat(names, "/")
			.. ":"
			.. tostring(topCount)
			.. ":"
			.. table.concat(hidden, "/")
			.. ":"
			.. tostring(width)
			.. ":"
			.. tostring(opened)
			.. ":"
			.. tostring(hiddenPreview)
			.. ":"
			.. tostring(rail.Visible)

		if
			m.w == renderedWidth
			and height == renderedHeight
			and key == renderedOrder
			and (tucked.Solo or solo.Parent ~= rail or solo.Position == cachedSoloPosition)
		then
			return
		end

		local upper, lower = {}, {}
		local hiddenNames: { [string]: boolean } = {}

		for i, name in names do
			local hide = table.find(hidden, name) ~= nil or name == hiddenPreview
			hiddenNames[name] = hide

			if buttons[name] and not hide then
				table.insert(if i <= topCount then upper else lower, name)
			end
		end

		local function fit(labels: boolean): boolean
			local step = m.b + (if labels then 24 else 12)
			local extent = m.b + (if labels then 14 else 0)
			local top = if #upper > 0 then 8 + (#upper - 1) * step + extent else 0
			local bottom = if #lower > 0 then 7 + (#lower - 1) * step + extent else 0

			return top + bottom + (if top > 0 and bottom > 0 then 16 else 0) <= height
		end

		captions = m.labels and fit(true)
		local overflowed: { [string]: boolean } = {}
		local overflowCount = 0

		if not captions and not fit(false) and height > 0 then
			table.insert(lower, 1, "MoreRail")

			while not fit(false) do
				local bank, position = lower, nil

				for i = #lower, 2, -1 do
					if lower[i] ~= "New" then
						position = i
						break
					end
				end

				if not position and #upper > 1 then
					bank, position = upper, #upper
				end

				if not position then
					break
				end

				local name = assert(table.remove(bank, position))
				overflowed[name] = true
				overflowCount += 1
			end
		end

		local step = m.b + (if captions then 24 else 12)
		local positions: { [string]: UDim2? } = {}

		for index, name in upper do
			positions[name] = UDim2.fromOffset(m.x, 8 + (index - 1) * step)
		end

		for index, name in lower do
			positions[name] =
				UDim2.new(0, m.x, 1, -7 - (if captions then 14 else 0) - m.b - (#lower - index) * step)
		end

		renderedWidth, renderedHeight, renderedOrder = m.w, height, key
		rail.Size = UDim2.new(0, m.w, 1, 0)
		more.Visible = overflowCount > 0
		if more.Visible then
			more.Position, more.Size =
				assert(positions.MoreRail, "Overflow rail position is missing."), UDim2.fromOffset(m.b, m.b)

			local remaining = math.max(28, width - m.w - 8)
			local columns = math.max(1, math.min(overflowCount, math.floor((remaining - 5) / 31)))
			flow.FillDirectionMaxCells = columns
			menu.Size = UDim2.fromOffset(columns * 31 + 5, math.ceil(overflowCount / columns) * 31 + 3)

			local top = height * more.Position.Y.Scale + more.Position.Y.Offset
			menu.Position =
				UDim2.fromOffset(m.w + 2, math.clamp(top, 0, math.max(0, height - menu.Size.Y.Offset)))
		else
			opened = false
		end

		menu.Visible, shield.Visible = opened, opened
		table.clear(slots)

		for i, name in names do
			local button = buttons[name]
			if not button then
				continue
			end

			button:SetAttribute("PFXRailSlot", name)
			local isNew, isSolo = name == "New", name == "Solo"
			local module = table.find(Layout.primary, name) ~= nil
			local label = rail:FindFirstChild(name .. "Label") :: TextLabel?
			local overflow = overflowed[name] == true
			local inPopup = overflow and opened and (button.Parent == rail or button.Parent == grid)
			if inPopup then
				button.Parent, button.LayoutOrder, button.Visible = grid, i, true
				popupLayer(button, true)
			elseif button.Parent == grid then
				button.Parent = rail
				popupLayer(button, false)
			end

			local holder: GuiObject = if isNew then button.Parent :: GuiObject else button
			local top = positions[name]

			if holder.Parent == rail then
				holder.Visible = not hiddenNames[name] and not overflow

				if top then
					holder.Position = top + UDim2.fromOffset(0, holder.AnchorPoint.Y * m.b)
					holder.Size = UDim2.fromOffset(m.b, m.b)
					button.Size = holder.Size
					slots[i] = button

					if label then
						label.Position = UDim2.new(0, 2, top.Y.Scale, top.Y.Offset + m.b + 2)
					end
				end

				if isSolo then
					button.TextSize = math.max(12, math.round(13 * m.b / 28))
					cachedSoloPosition = solo.Position
				elseif oldPixels ~= m.pixels then
					if isNew then
						creation.railIcons(m.pixels)
					elseif module then
						local old = button:FindFirstChild(name .. "Icon")
						if old then
							old:Destroy()
						end

						Icons.mount(button, name, Gui.colors.muted, m.pixels)
					end
				end
			end

			if label then
				label.Visible = captions
					and positions[name] ~= nil
					and holder.Parent == rail
					and holder.Visible
				label.Size = UDim2.fromOffset(m.w - 4, 12)
			end

			local compactRail = not captions or inPopup
			button:SetAttribute("HintSuppressed", nil)
			button:SetAttribute("PFXCompactHint", compactRail)
			button:SetAttribute("PFXLongHintDelay", not compactRail)
		end

		tucked = overflowed
		oldPixels = m.pixels
	end

	local function closeMore()
		if restoreMenu then
			restoreMenu.close()
		end

		if context then
			context.close()
		end

		if opened then
			opened = false
			renderedOrder = ""
			layout()
		end
	end

	local function toggleMore(): boolean
		if not more.Visible or input:modalBlocked(more) then
			return false
		end

		opened = not opened
		layout()
		return true
	end

	scope:track(more.Activated:Connect(toggleMore))
	scope:track(shield.Activated:Connect(closeMore))
	scope:track(input.widget.WindowFocusReleased:Connect(closeMore))

	local function light(on: boolean)
		edge.Visible = on

		if cursor then
			if on then
				cursor.start()
			else
				cursor.stop()
			end
		end
	end

	local function hover(event: InputObject): boolean
		if
			event.UserInputType ~= Enum.UserInputType.MouseMovement
			and event.UserInputType ~= Enum.UserInputType.MouseButton1
		then
			return false
		end

		local p = input:position(rail)
		local ok, ctrl = pcall(function()
			return event:IsModifierKeyDown(Enum.ModifierKey.Ctrl)
		end)
		ctrl = ok and ctrl

		local window = rail.Parent :: GuiBase2d
		local enabled = rail.Visible
			and input.widget.Enabled
			and PanelScale.logicalSize(window).X >= 300
			and not input:modalBlocked(rail)

		local inside = enabled
			and ctrl
			and math.abs(p.X - get()) <= 4
			and p.Y >= 0
			and p.Y <= PanelScale.logicalSize(rail).Y

		if dragging and (not ctrl or not enabled) then
			input:finish(not enabled)
		end

		light(inside or dragging)
		return inside
	end

	local drop = Gui.frame(rail, {
		Name = "RailDropLine",
		Size = UDim2.new(1, -6, 0, 2),
		BackgroundColor3 = Gui.tint("selectedStroke", Gui.colors.accent),
		Visible = false,
		Active = false,
		Interactable = false,
		ZIndex = 16,
	})
	Gui.corner(drop, 1)

	local ghost = Gui.frame(panel, {
		Name = "RailHideGhost",
		Size = UDim2.fromOffset(40, 40),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Visible = false,
		Active = false,
		Interactable = false,
		InputSink = Enum.InputSink.None,
		ZIndex = 125,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
	})
	Gui.corner(ghost, 6)

	local ghostStroke = Gui.stroke(ghost, Tokens.hideStroke, 2)
	local badge = Gui.frame(ghost, {
		Position = UDim2.new(1, -11, 0, -7),
		Size = UDim2.fromOffset(22, 22),
		BackgroundColor3 = Tokens.hideStroke,
		Interactable = false,
		ZIndex = 126,
	})
	Gui.corner(badge, 11)

	Icons.mount(badge, "Close", Gui.colors.white, 16)

	local tip = Gui.label(ghost, {
		Text = "Release to hide · Esc cancels",
		Position = UDim2.fromOffset(-48, 44),
		Size = UDim2.fromOffset(150, 24),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		BackgroundTransparency = 0,
		ZIndex = 126,
		Interactable = false,
	})
	Gui.corner(tip, 6)

	local function inSlot(point: Vector2, button: GuiObject): boolean
		local position = PanelScale.logicalPosition(button, rail)
		local extent = PanelScale.logicalSize(button, rail)

		return point.X >= position.X
			and point.X <= position.X + extent.X
			and point.Y >= position.Y
			and point.Y <= position.Y + extent.Y + (if captions then 14 else 0)
	end

	local function empty(point: Vector2): boolean
		if
			not rail.Visible
			or point.X < 0
			or point.X > get() - 4
			or point.Y < 0
			or point.Y >= PanelScale.logicalSize(rail).Y
		then
			return false
		end

		if more.Visible and inSlot(point, more) then
			return false
		end

		for _, button in slots do
			if button.Visible and button:IsDescendantOf(rail) and inSlot(point, button) then
				return false
			end
		end

		return true
	end

	local function reorder(e: InputObject): boolean
		if
			not getOrder
			or not commitOrder
			or not rail.Visible
			or input:modalBlocked(rail)
			or not input.widget.Enabled
		then
			return false
		end

		for from, button in slots do
			if
				not button.Visible
				or not button:IsDescendantOf(rail)
				or not inSlot(input:position(rail), button)
				or not input:matches("moveItem", e, "drag", button)
			then
				continue
			end

			if not input:claimPress(e) then
				return false
			end

			input:blockPress(e)
			local original = table.clone(getOrder())
			local baseline = if column then column.read().hidden else {}
			local name, target = original[from], from
			local split: string? = nil
			local topCount = if column and column.top then column.top() else Layout.defaultTop
			local start = input:position(rail)
			local glyph: Frame? = nil
			local function update(point: Vector2)
				if not glyph then
					glyph = Icons.mount(
						ghost,
						if name == "Select" then "SelectEmitters" else name,
						Gui.colors.muted,
						24
					)
				end

				local hiding = column ~= nil and point.X >= get() + 16
				local preview = if hiding then name else nil
				if hiddenPreview ~= preview then
					hiddenPreview = preview
					layout()
				end

				local p = PanelScale.mapPoint(point, rail, panel)

				if hiding then
					local extent = PanelScale.logicalSize(panel)
					p = Vector2.new(
						math.clamp(p.X, 24, math.max(24, extent.X - 24)),
						math.clamp(p.Y, 24, math.max(24, extent.Y - 72))
					)
				end

				ghost.Position = UDim2.fromOffset(p.X, p.Y)
				ghost.BackgroundTransparency = if hiding then 0 else 1
				ghostStroke.Enabled, badge.Visible, tip.Visible, ghost.Visible = hiding, hiding, hiding, true

				if hiding then
					drop.Visible = false
					return
				end

				target, split = from, nil

				if point.X >= 0 and point.X <= get() then
					local nearest = math.huge

					for index, slot in slots do
						if not slot.Visible or not slot:IsDescendantOf(rail) then
							continue
						end

						local top = PanelScale.logicalPosition(slot, rail).Y
						local height = PanelScale.logicalSize(slot, rail).Y
						local distance = math.abs(point.Y - top - height / 2)

						-- Captions and the small gap belong to the slot; the open
						-- space between the two banks is not a drop destination.
						if point.Y >= top - 4 and point.Y <= top + height + 16 and distance < nearest then
							nearest, target = distance, index
						end
					end
				end

				if
					target == from
					and column
					and (column.setSplit or column.setTop)
					and point.X >= 0
					and point.X <= get()
				then
					-- P499: the open space between the banks moves an icon to the end of the
					-- upper bank (upper half) or the start of the lower bank (lower half).
					-- When one bank is empty, the entire open space moves into that empty bank.
					local upperBottom, lowerTop = 0, PanelScale.logicalSize(rail).Y

					for index, slot in slots do
						if not slot.Visible or not slot:IsDescendantOf(rail) then
							continue
						end

						local y = PanelScale.logicalPosition(slot, rail).Y

						if index <= topCount then
							upperBottom = math.max(
								upperBottom,
								y + PanelScale.logicalSize(slot, rail).Y + (if captions then 14 else 0)
							)
						else
							lowerTop = math.min(lowerTop, y)
						end
					end

					if point.Y > upperBottom and point.Y < lowerTop then
						local upperHalf = if topCount == 0
							then point.Y < lowerTop - 6
							elseif topCount >= #slots then not (point.Y > upperBottom + 6)
							else point.Y < (upperBottom + lowerTop) / 2
						local changes = if upperHalf then from > topCount else from <= topCount
						if changes then
							split = if upperHalf then "top" else "bottom"
							drop.Visible = true
							drop.Position = UDim2.fromOffset(
								3,
								if upperHalf then math.max(4, upperBottom + 2) else lowerTop - 4
							)

							return
						end
					end
				end

				drop.Visible = target ~= from
				local dest = slots[target]
				if not dest then
					return
				end

				drop.Position = UDim2.fromOffset(
					3,
					PanelScale.logicalPosition(dest, rail).Y
						+ (if target > from then PanelScale.logicalSize(dest, rail).Y else -2)
				)
			end

			input:begin(e, rail, update, function(cancelled)
				local final = input:position(rail)
				if not cancelled and (final - start).Magnitude >= 4 then
					update(final)
				end

				local hiding = hiddenPreview ~= nil
				hiddenPreview = nil
				drop.Visible, ghost.Visible = false, false

				if glyph then
					glyph:Destroy()
				end

				if hiding then
					layout()
				end

				if not cancelled then
					if hiding and column then
						column.hide({ order = original, hidden = baseline }, name)
					elseif split and column and (column.setSplit or column.setTop) then
						local nextTop =
							math.clamp(if split == "top" then topCount + 1 else topCount - 1, 0, #original)

						local index = if from <= topCount then topCount else topCount + 1

						if column.setSplit then
							local reordered = table.clone(original)

							if index ~= from then
								local moved = table.remove(reordered, from)
								if moved then
									table.insert(reordered, index, moved)
								end
							end

							column.setSplit(original, reordered, baseline, topCount, nextTop)
						elseif column.setTop then
							if index ~= from then
								move(original, from, index, baseline)
							end

							column.setTop(nextTop)
						end

						layout()
					elseif target ~= from then
						move(original, from, target, baseline)
					end
				end
			end, true, nil, nil, rail.Parent :: GuiBase2d)

			return true
		end

		return false
	end

	local function press(e: InputObject): boolean
		if restoreMenu and restoreMenu.shield.Visible then
			return restoreMenu.press(e)
		end

		if context and context.shield.Visible then
			return context.press(e)
		end

		if
			column
			and context
			and not input.active
			and (Input.isButton(e, "Right") or Input.isButton(e, "Middle"))
			and empty(input:position(rail))
			and not input:modified(e)
			and not input:modalBlocked(rail)
			and input:claimPress(e)
		then
			input:blockPress(e)

			if Input.isButton(e, "Right") then
				context.open(input:position(panel))
			elseif restoreMenu then
				restoreMenu.open(input:position(panel))
			end

			return true
		end

		if Input.isPress(e.UserInputType) and input.blockedButton ~= e.UserInputType and reorder(e) then
			return true
		end

		if not Input.isButton(e, "Left") then
			return false
		end

		if input.blockedButton == e.UserInputType then
			return false
		end

		if not hover(e) or not input:claimPress(e) then
			return false
		end

		input:blockPress(e)
		local p = input:position(rail)
		local now = os.clock()
		if now - lastClick <= 0.35 and (p - clickAt).Magnitude <= 5 then
			lastClick = -math.huge
			set(Layout.maximum)
			save()

			return true
		end

		lastClick, clickAt = now, p
		local startWidth = get()
		input:begin(e, rail, function(_, delta)
			lastClick = -math.huge
			local raw = startWidth + delta.X
			set(Layout.width(raw))
		end, function(cancel)
			dragging = false
			bump.release()
			light(false)

			if cancel then
				set(startWidth)
			elseif startWidth ~= get() then
				save()
			end
		end, true, nil, nil, rail.Parent :: GuiBase2d)

		dragging = true
		light(true)
		return true
	end

	scope:track(rail:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	scope:track(panel:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))

	scope:track(rail:GetPropertyChangedSignal("Visible"):Connect(function()
		if not rail.Visible then
			light(false)
		end
	end))

	scope:addCleanup(function()
		light(false)
		bump.stop()
	end)

	return {
		closeMore = closeMore,
		toggleMore = toggleMore,
		layout = layout,
		move = move,
		hover = hover,
		press = press,
		empty = empty,
		menu = context,
		restoreMenu = restoreMenu,
		bump = bump,
	}
end

return Rail
