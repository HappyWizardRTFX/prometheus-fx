--!strict
-- Shows the current list of presets.
local PanelScale = require(script.Parent.Parent.PanelScale)
local TextService = game:GetService("TextService")
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Layout = require(script.Parent.Parent.EffectPresetLayout)
local Names = require(script.Parent.Parent.Parent.editor.PresetNames)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Help = require(script.Parent.Parent.HelpContent)
local Context = require(script.Parent.Context)

local Refreshing = {}

-- What the hint of the New button said last. It is built again only when this changes.
type LastHelp = { preset: string?, kind: string?, left: string?, right: string?, mouse: any }

local phrases = {
	Full = "Part + Attachment + emitter",
	PartEmitter = "Part + emitter",
	AttachmentEmitter = "Attachment + emitter in the selected Part",
	Emitter = "emitter in the selected Part or Attachment",
}

-- The four buttons that choose what a preset creates.
local function showModes(menu: Context.Context)
	local getMode = menu.getMode

	for _, option in menu.options do
		local enabled, reason = menu.available(option.kind)
		local row = menu.rows[option.kind]
		row.Active = enabled and not menu.busy
		row:SetAttribute("Hint", if enabled then option.label else reason)
		Gui.paint(row, "BackgroundColor3", Gui.tint("canvas", Gui.colors.canvas))
		menu.modeDots[option.kind].Visible = getMode() == option.kind

		Icons.color(menu.rowIcons[option.kind], if enabled then Gui.colors.text else Gui.colors.dim)
		menu.glyphs[option.kind].Visible = getMode() == option.kind
	end
end

-- The hint of the New button names what the middle mouse button will create.
local function describeButton(menu: Context.Context, lastHelp: LastHelp)
	local input = menu.input
	local config = menu.config

	local view = menu.model.view
	local record = if view and view.current ~= "classic" then view.records[view.current] else nil
	local left, right = "List", "Ring"

	if config.newMenus then
		left, right = config.newMenus()
	end

	local presetName = if record then record.name else "Classic"
	local currentKind = menu.getMode()
	if
		lastHelp.preset ~= presetName
		or lastHelp.kind ~= currentKind
		or lastHelp.left ~= left
		or lastHelp.right ~= right
		or lastHelp.mouse ~= input.mouseSettings
	then
		lastHelp.preset, lastHelp.kind, lastHelp.left, lastHelp.right, lastHelp.mouse =
			presetName, currentKind, left, right, input.mouseSettings

		Help.apply(
			menu.button,
			assert(Help.working("New", {
				mouse = input.mouseSettings,
				preset = presetName,
				kind = currentKind,
				left = left,
				right = right,
			}))
		)
	end
end

-- Finds the presets that match the search.
local function collectPresets(menu: Context.Context)
	local model = menu.model

	menu.shown = {}
	local folded = if utf8.len(menu.query) then Names.key(menu.query) else ""
	local function append(item: Context.Item, comparisonKey: string?)
		if menu.query == "" or string.find(comparisonKey or Names.key(item.name), folded, 1, true) then
			table.insert(menu.shown, item)
		end
	end

	append({ id = "classic", name = "Classic", readonly = false }, "classic")

	if model.view then
		for _, item in model.view.list do
			append({
				id = item.id,
				name = item.name,
				wire = item.wire,
				readonly = item.readonly,
				problem = item.problem,
				group = if item.payload and item.payload.group then #item.payload.group.emitters else nil,
			}, item.key)
		end
	end
end

-- Shows one preset at its place in the list.
local function showRow(menu: Context.Context, item: Context.Item, index: number)
	local presetRows = menu.presetRows

	local row = presetRows[item.id]
	if not row then
		row = menu.makeRow(item)
		presetRows[item.id] = row
	end

	-- Group presets cannot be created as a bare emitter.
	local blocked = item.group ~= nil and menu.getMode() == "Emitter"

	if item.id == "classic" then
		local uri, tint = menu.model:picture(item.id)
		row.picture.Image, row.picture.ImageColor3, row.picture.Visible = uri, tint, uri ~= ""
	end

	row.item, row.button.Visible = item, true
	row.button.Active = not item.readonly and not menu.busy and not blocked
	row.button.Position = UDim2.fromOffset(0, (index - 1) * 24)
	row.name.Text = item.name
		.. (if item.readonly then " - newer version" else "")
		.. (if item.group then string.format(" · group · %d emitters", item.group) else "")

	menu.hint(
		row.button,
		if item.readonly
			then item.problem or "Update the plugin to use this preset."
			elseif blocked then "Group presets create a Part or an Attachment. Choose another type."
			else item.name .. " - Create effect"
	)

	menu.paintRow(row)
end

-- Hides the rows that do not match and forgets the deleted presets.
local function dropRows(menu: Context.Context, active: { [string]: boolean })
	local model = menu.model
	local presetRows = menu.presetRows
	local pictures = menu.pictures

	for id, row in presetRows do
		if not active[id] then
			-- Retain the same GUI owner for filtering and focus changes; images are released.
			row.button.Visible = false
			pictures:remove(row.picture)
		end

		if id ~= "classic" and (not model.view or not model.view.records[id]) then
			pictures:remove(row.picture)
			row.scope:destroy()
			presetRows[id] = nil
		end
	end
end

-- The search, the plus button and the empty message. Returns the number of presets.
local function showHeader(menu: Context.Context): number
	local model = menu.model
	local search = menu.search
	local plus = menu.plus
	local empty = menu.empty

	empty.Visible, empty.Text = #menu.shown == 0, 'No presets match "' .. menu.query .. '".'
	menu.list.CanvasSize = UDim2.fromOffset(0, math.max(24, #menu.shown * 24))
	local total = 1 + (if model.view then model.view.count else 0)
	search.Visible, menu.title.Visible = total >= 9, total < 9
	search.PlaceholderText = "Search " .. total .. " presets"

	local saveEnabled, reason = model:canSave()
	plus.Active = saveEnabled and not menu.busy
	menu.hint(plus, reason)

	Icons.color(
		menu.plusIcon,
		if saveEnabled and not menu.busy then Tokens.presets.quietPlus else Tokens.presets.quietPlusDisabled
	)

	return total
end

-- The field for the name of a new or renamed preset. Tells whether it saves.
local function showEditor(menu: Context.Context): boolean
	local name = menu.name
	local save = menu.save
	local cancel = menu.cancel
	local saveVisual = menu.saveVisual

	local draft = menu.model.draft
	menu.editor.Visible = draft ~= nil

	if draft ~= menu.renderedDraft then
		menu.renderedDraft = draft

		if draft then
			menu.suppressText = true
			name.Text = draft.name
			menu.suppressText = false
		end
	end

	local isSave = draft ~= nil and draft.kind == "Save"
	save.Visible, cancel.Visible = isSave, isSave
	saveVisual.Visible, menu.cancelVisual.Visible = isSave, isSave
	save.Active, cancel.Active, name.TextEditable = not menu.busy, not menu.busy, not menu.busy

	local replace = draft ~= nil and draft.conflictId ~= nil
	save.Text = if replace then "Replace" else "Save"

	Gui.paint(
		saveVisual,
		"BackgroundColor3",
		if replace then Tokens.presets.replaceFill else Gui.tint("accent", Gui.colors.accent, nil, true)
	)

	save.TextColor3 = if replace then Gui.colors.white else Tokens.colors.primaryText
	menu.editHint.Text = if isSave
			and draft
			and draft.group
		then string.format("Group · %d emitters. Enter to save, Esc to cancel.", #draft.group.emitters)
		elseif isSave and draft and draft.target then "From "
			.. draft.target.Name
			.. ". Enter to save, Esc to cancel."
		else "Enter to rename, Esc to cancel."

	return isSave
end

-- Chooses the place and the size of the menu.
local function measure(menu: Context.Context, draft: any, total: number, text: string): (any, boolean)
	local host = menu.host
	local caption = menu.caption

	local width = math.max(1, math.min(230, PanelScale.logicalSize(host).X - 18))
	local textHeight = if text == ""
		then 0
		else math.min(
			96,
			TextService:GetTextSize(text, 10, Enum.Font.Gotham, Vector2.new(width, 1000)).Y + 6
		)

	caption.Text = (phrases :: any)[menu.getMode()]
	local captionStacked = width < 90
	local captionHeight = TextService:GetTextSize(
		caption.Text,
		10,
		Enum.Font.Gotham,
		Vector2.new(math.max(1, width - (if captionStacked then 0 else 42)), 1000)
	).Y + (if captionStacked then 14 else 0)

	local result = Layout.calculate(
		PanelScale.logicalSize(host),
		menu.openPoint or (PanelScale.logicalPosition(menu.button, host)),
		#menu.shown,
		if draft then draft.kind else nil,
		total == 1 and not draft,
		textHeight,
		captionHeight
	)
	menu.layout = result

	return result, captionStacked
end

-- Places the name field and its buttons.
local function placeEditor(menu: Context.Context, result: any, inner: number, isSave: boolean)
	local editor = menu.editor
	local editorMissing = menu.editorMissing
	local name = menu.name
	local editHint = menu.editHint
	local save = menu.save
	local cancel = menu.cancel
	local saveVisual = menu.saveVisual
	local cancelVisual = menu.cancelVisual

	editor.Position, editor.Size =
		UDim2.fromOffset(5, result.editorY), UDim2.fromOffset(inner, result.editorHeight)

	editorMissing.Visible = isSave and inner >= 86
	local inset = if editorMissing.Visible then 25 else 0
	name.Position, name.Size = UDim2.fromOffset(inset, 0), UDim2.fromOffset(math.max(1, inner - inset), 24)

	editHint.Position, editHint.Size = UDim2.fromOffset(0, 25), UDim2.fromOffset(inner, 14)
	local actionWidth = math.min(54, math.max(24, (inner - 4) / 2))
	save.Position, save.Size = UDim2.fromOffset(0, 40), UDim2.fromOffset(actionWidth, 24)

	cancel.Position, cancel.Size =
		UDim2.fromOffset(if inner >= 52 then actionWidth + 4 else 0, if inner >= 52 then 40 else 66),
		UDim2.fromOffset(actionWidth, 24)

	saveVisual.Position, saveVisual.Size = UDim2.fromOffset(0, 41), UDim2.fromOffset(actionWidth, 22)
	cancelVisual.Position, cancelVisual.Size =
		UDim2.fromOffset(if inner >= 52 then actionWidth + 4 else 0, if inner >= 52 then 41 else 67),
		UDim2.fromOffset(actionWidth, 22)
end

-- Places the buttons that choose what a preset creates.
local function placeModes(menu: Context.Context, result: any, inner: number)
	local rows = menu.rows

	local modeWidth = (inner - (result.modeColumns - 1) * 3) / result.modeColumns

	for index, option in menu.options do
		local col, line = (index - 1) % result.modeColumns, math.floor((index - 1) / result.modeColumns)
		rows[option.kind].Position = UDim2.fromOffset(5 + col * (modeWidth + 3), result.modesY + line * 29)

		rows[option.kind].Size = UDim2.fromOffset(math.max(1, modeWidth), 26)
		local dotInset = math.clamp(modeWidth - 23, 0, 4)
		menu.modeDots[option.kind].Position = UDim2.new(1, -dotInset, 0, 4)

		menu.rowIcons[option.kind].Position =
			UDim2.fromOffset(math.min(modeWidth / 2, modeWidth - dotInset - 15), 13)
	end
end

-- Moves every part to its place.
local function placeParts(menu: Context.Context, result: any, isSave: boolean, captionStacked: boolean)
	local frame = menu.frame
	local body = menu.body
	local header = menu.header
	local list = menu.list
	local firstHint = menu.firstHint
	local notice = menu.notice
	local divider = menu.divider
	local caption = menu.caption
	local captionPrefix = menu.captionPrefix

	menu.suspendBlur = result.suspended
	frame.Visible = not result.suspended
	frame.Position, frame.Size =
		UDim2.fromOffset(result.position.X, result.position.Y), UDim2.fromOffset(result.size.X, result.size.Y)

	body.CanvasSize, body.Visible = UDim2.fromOffset(0, result.contentHeight), not result.suspended
	local inner = result.innerWidth
	header.Position, header.Size = UDim2.fromOffset(5, result.headerY), UDim2.fromOffset(inner, 24)
	menu.search.Size = UDim2.fromOffset(math.max(1, inner - 28), 24)

	placeEditor(menu, result, inner, isSave)

	list.Position, list.Size = UDim2.fromOffset(5, result.listY), UDim2.fromOffset(inner, result.listHeight)

	firstHint.Visible = result.hintHeight > 0
	firstHint.Position, firstHint.Size =
		UDim2.fromOffset(5, result.hintY), UDim2.fromOffset(inner, result.hintHeight)

	notice.Position, notice.Size =
		UDim2.fromOffset(5, result.messageY), UDim2.fromOffset(inner, result.messageHeight)

	divider.Position, divider.Size = UDim2.fromOffset(5, result.dividerY), UDim2.fromOffset(inner, 1)
	placeModes(menu, result, inner)

	captionPrefix.Position, captionPrefix.Size =
		UDim2.fromOffset(5, result.captionY), UDim2.fromOffset(math.min(42, inner), 14)

	caption.Position, caption.Size =
		UDim2.fromOffset(
			5 + (if captionStacked then 0 else 42),
			result.captionY + (if captionStacked then 14 else 0)
		),
		UDim2.fromOffset(
			math.max(1, inner - (if captionStacked then 0 else 42)),
			result.captionHeight - (if captionStacked then 14 else 0)
		)
end

-- Creates refresh.
function Refreshing.create(menu: Context.Context)
	local model = menu.model
	local notice = menu.notice

	local lastHelp: LastHelp = {}
	menu.refresh = function()
		if not menu.destroyed then
			menu.primeClassic()
		end

		if menu.destroyed then
			return
		end

		showModes(menu)

		describeButton(menu, lastHelp)

		if not menu.opened then
			return
		end

		if menu.freeze then
			menu.refreshPending = true
			return
		end

		collectPresets(menu)

		if menu.presentation == "Ring" then
			menu.renderRing()
			return
		end

		local active: { [string]: boolean } = {}

		for index, item in menu.shown do
			active[item.id] = true
			showRow(menu, item, index)
		end

		dropRows(menu, active)

		local total = showHeader(menu)

		local draft = model.draft
		local isSave = showEditor(menu)

		local text = if menu.busy
			then (if model.message ~= "" then model.message else "Saving")
			else if model.message ~= "" then model.message else menu.message
		notice.Text, notice.Visible = text, text ~= ""

		local result, captionStacked = measure(menu, draft, total, text)

		placeParts(menu, result, isSave, captionStacked)

		menu.placeSubmenu()

		if result.suspended then
			menu.pictures:clear()
		else
			menu.requestPictures()
		end
	end
end

return Refreshing
