--!strict
-- Draws the rows.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Amount = require(script.Parent.Parent.Parent.studio.GroupAmount)
local Tokens = require(script.Parent.Parent.DesignTokens).colors
local Light = require(script.Parent.Parent.ThemeTokens).light
local Help = require(script.Parent.Parent.HelpContent)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local RowPainting = {}

-- Creates the functions that draw rows.
function RowPainting.create(card: Context.Context)
	local ports = card.ports
	local list = card.list
	local more = card.more
	local opened = card.opened
	local rows = card.rows
	local picked = card.picked

	local function renderEditors(): number
		local height = 0

		for _, row in rows do
			local owner = opened[row.emitter]
			if owner then
				local h = owner.render()
				height += h + 6
				owner.height = h

				if not card.lastOpen then
					card.lastOpen = row.emitter
				end
			end
		end

		local active = opened[card.lastOpen]

		if card.listApi then
			card.listApi.editor = if active then active.frame else nil
			card.listApi.binding = if active then active.binding else nil
		end

		return height
	end
	card.renderEditors = renderEditors

	local function paintRow(view: Context.RowView, row: Context.RowData)
		local parentLabel = row.parentLabel
		view.name.RichText = parentLabel ~= nil

		local name = if parentLabel
			then Help.escape(row.name) .. ' <font color="#' .. Gui.colors.muted:ToHex() .. '">· ' .. Help.escape(
				parentLabel
			) .. "</font>"
			else row.name
		if view.name.Text ~= name then
			view.name.Text = name
		end

		local primary = ports.primary and ports.primary(row.emitter)
		local reserveStar = primary or (ports.primarySpacing and ports.primarySpacing())
		local inset = if reserveStar then 50 else 34
		local previous = view.name.Position.X.Offset
		if previous ~= inset then
			-- Keep the measured chips boundary without reading AbsoluteSize
			-- again for every row as the Selection card becomes visible.
			view.name.Size = UDim2.new(1, view.name.Size.X.Offset + previous - inset, 1, 0)
			view.name.Position = UDim2.fromOffset(inset, 0)
		end

		local mark = view.primaryMark
		if primary and not mark then
			local fresh = Icons.mount(view.frame, "PrimaryStar", Gui.colors.accent, 16)
			fresh.Position = UDim2.fromOffset(41, 17)
			view.primaryMark, mark = fresh, fresh
		end

		if mark then
			mark.Visible = primary == true
		end

		if primary and card.primaryChoice and card.choiceTarget == row.emitter then
			card.primaryChoice.Visible = false
		end

		local state = if ports.soloState then ports.soloState(row.emitter) else "normal"
		local soloed, hidden = state == "solo", state == "hidden"
		view.eye.Active = state ~= "outside" and state ~= "blocked"
		view.eye.BackgroundTransparency = if soloed then 0 else 1
		view.eyeStroke.Enabled = soloed
		view.eyeOn.Visible, view.eyeOff.Visible = not hidden, hidden
		Icons.color(
			view.eyeOn,
			if ports.light and ports.light()
				then (if soloed then Light.text else Light.secondary)
				else (if soloed
					then Gui.colors.accent
					else if view.eye.Active then Gui.colors.muted else Gui.colors.dim)
		)

		view.eye:SetAttribute("SoloState", state)
		view.eye:SetAttribute(
			"Hint",
			if state == "outside"
				then "Solo works only for emitters in Workspace."
				elseif state == "blocked" then "Solo belongs to another Studio user."
				else Helpers.eyeHint
		)

		view.name.TextTransparency = if hidden then 0.6 else 0
		local streamText, burstText, burstHint, streamHint = nil, nil, nil, nil

		if row.config then
			streamText, burstText, burstHint, streamHint = Amount.chips(row.config)
		end

		view.roblox.Visible = not row.controlled
		view.stream.frame.Visible = streamText ~= nil
		if streamText and view.stream.label.Text ~= streamText then
			view.stream.label.Text = streamText
		end

		view.stream.frame:SetAttribute("Hint", streamHint or "")
		view.burst.frame.Visible = burstText ~= nil
		if burstText and view.burst.label.Text ~= burstText then
			view.burst.label.Text = burstText
		end

		view.burst.frame:SetAttribute("Hint", burstHint or "")

		for _, label in { view.stream.label, view.burst.label } do
			label.TextTransparency = if hidden then 0.6 else 0
		end

		local selected = picked[row.emitter] == true
		view.selectionStroke.Enabled = selected
		view.frame:SetAttribute("PFXGroupSelected", selected)

		Gui.paint(
			view.frame,
			"BackgroundColor3",
			if selected then Gui.tint("selection", Tokens.selFill) else Helpers.rowHover
		)

		local isOpen = opened[row.emitter] ~= nil
		view.right.Visible, view.down.Visible = not isOpen, isOpen

		if isOpen or selected then
			view.frame.BackgroundTransparency = 0
		end
	end

	local function renderList(area: { x: number, y: number, w: number, h: number }?)
		list.Visible = area ~= nil and #rows > 0

		if not area or #rows == 0 then
			return
		end

		list.Position, list.Size = UDim2.fromOffset(area.x, area.y), UDim2.fromOffset(area.w, area.h)

		while #card.views < #rows do
			table.insert(card.views, card.makeRow(#card.views + 1, card.rowScope))
		end

		while #card.views > #rows do
			local view = table.remove(card.views) :: Context.RowView
			view.frame:Destroy()
		end

		local y = 0

		for i, row in rows do
			local view = card.views[i]
			view.frame.Position = UDim2.fromOffset(0, y)
			view.frame.Visible = true
			paintRow(view, row)
			y += Context.ROW_PITCH

			if opened[row.emitter] ~= nil then
				local owner = opened[row.emitter]
				owner.frame.Position, owner.frame.Size =
					UDim2.fromOffset(32, y), UDim2.new(1, -32, 0, owner.height)
				y += owner.height + 6
			elseif
				not picked[row.emitter]
				and view.frame.BackgroundTransparency == 0
				and not view.frame.GuiState.Name:find("Hover")
			then
				view.frame.BackgroundTransparency = 1
			end
		end

		more.Visible = card.overflow > 0

		if card.overflow > 0 then
			more.Text = "+" .. card.overflow .. " more in Explorer selection"
			more.Position, more.Size = UDim2.fromOffset(8, y), UDim2.new(1, -16, 0, 18)
		end
	end
	card.renderList = renderList
end

return RowPainting
