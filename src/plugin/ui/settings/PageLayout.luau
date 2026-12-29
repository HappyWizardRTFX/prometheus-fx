--!strict
-- Places the tabs and every card of the open page.
local Cards = require(script.Parent.Parent.SettingsCards)
local Catalog = require(script.Parent.Parent.SettingsCatalog)
local ChoiceRowLayout = require(script.Parent.Parent.ChoiceRowLayout)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Layout = require(script.Parent.Parent.PanelLayout)
local NewEffects = require(script.Parent.Parent.Parent.editor.NewEffectDefaults)
local PanelScale = require(script.Parent.Parent.PanelScale)
local SettingsScaleControls = require(script.Parent.Parent.SettingsScaleControls)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Context = require(script.Parent.Context)

local PageLayout = {}

type Geometry = typeof(Layout.settings(0, 0, false))

local TAB_HEIGHT = 40
local TAB_ROW_HEIGHT = 43
local TAB_GAP = 3

local function placeTab(
	window: Context.Context,
	geometry: Geometry,
	button: TextButton,
	name: string,
	index: number
)
	-- Use the page's own row calculation. Native grid wrapping may briefly
	-- disagree with that calculation as the popup transform changes.
	button.Position = UDim2.fromOffset(
		(index % geometry.columns) * (geometry.tabWidth + TAB_GAP),
		math.floor(index / geometry.columns) * TAB_ROW_HEIGHT
	)
	button.Size = UDim2.fromOffset(geometry.tabWidth, TAB_HEIGHT)

	-- Only the icon stays when the name does not fit; the hint then shows the name.
	local label = button:FindFirstChild("Caption") :: TextLabel
	local width =
		window.TextService:GetTextSize(name, label.TextSize, label.Font, Vector2.new(4096, TAB_HEIGHT)).X

	label.Text, label.Visible = name, width <= geometry.tabWidth - 8
	button:SetAttribute("Hint", window.tabHints[name] or name)
	button:SetAttribute("PFXCompactHint", not label.Visible)

	local icon = button:FindFirstChild("TabIcon") :: Frame
	icon.Position = UDim2.new(0.5, 0, 0, if label.Visible then 13 else 20)
end

-- The first tab belongs to the open editor, so its icon changes with the editor.
local function showEditorIcon(window: Context.Context, button: TextButton, iconName: string?)
	if not iconName or window.editorIcon == iconName then
		return
	end

	local old = button:FindFirstChild("TabIcon")
	if old then
		old:Destroy()
	end

	local icon = Icons.mount(button, iconName, Gui.colors.muted, 16)
	icon.Name = "TabIcon"
	icon.Position = UDim2.new(0.5, 0, 0, 13)
	window.editorIcon = iconName
end

local function placeTabs(window: Context.Context, geometry: Geometry, descriptor: any)
	local hasEditor = descriptor.label ~= nil
	window.tabs.Size = UDim2.new(1, -16, 0, geometry.tabHeight)

	local editorButton = window.tabButtons.Editor
	editorButton.Visible = hasEditor
	editorButton.LayoutOrder = 0

	local caption = editorButton:FindFirstChild("Caption") :: TextLabel
	caption.Text = descriptor.label or ""

	showEditorIcon(window, editorButton, descriptor.icon)
	placeTab(window, geometry, editorButton, descriptor.label or "", 0)

	for index, name in { "Theme", "Panel", "Keys", "Mouse" } do
		local button = window.tabButtons[name]
		button.Visible = true
		button.LayoutOrder = index
		placeTab(window, geometry, button, name, index - (if hasEditor then 0 else 1))
	end
end

-- Two switches share the rules card. Returns the height of the card.
local function placeRules(window: Context.Context): number
	local ids = { "Crossing", "KeepRange" }

	for order, id in ids do
		local row = window.buttons[id]
		row.LayoutOrder = order
		row.Visible = true
		row.Size = UDim2.new(1, 0, 0, row.Size.Y.Offset)
	end

	local height = 0
	for _, id in ids do
		local gap = if height > 0 then window.ruleRows.Padding.Offset else 0
		height += window.toggles[id].layout() + gap
	end

	return height
end

-- The number field appears only for a custom accuracy. Returns the card's height.
local function placeAccuracy(window: Context.Context): number
	local mode = if window.accuracy then window.accuracy.mode() else "Custom"
	local hintHeight = Cards.fitText(window.fitHint, 14)
	local fieldY = window.fitHint.Position.Y.Offset + hintHeight + 6

	window.tolerance.Position = UDim2.fromOffset(10, fieldY)
	window.reset.Position = UDim2.new(1, -74, 0, fieldY)
	window.numericHelp.Position = UDim2.fromOffset(10, fieldY + 30)

	local height = fieldY + (if mode == "Custom" then 56 else 0)
	window.fit.Size = UDim2.new(1, -6, 0, height)

	return height
end

local function placeThemeMode(window: Context.Context): number
	local light = window.prefs.themeMode == "Light"
	local height = if light then 146 else 96

	window.modeCard.Size = UDim2.new(1, -6, 0, height)
	window.brightness.render(light)

	return height
end

local function placeNewEffects(window: Context.Context): number
	local options = NewEffects.options
	local width = math.max(0, PanelScale.logicalSize(window.newEffects).X)
	local columns = math.max(1, math.min(#options, math.floor(width / 64)))
	local slot = width / columns
	local rows = math.ceil(#options / columns)
	local height = 34 + rows * 64 + 22

	for index, option in options do
		local column, row = (index - 1) % columns, math.floor((index - 1) / columns)
		local button, label = window.textureButtons[option.texture], window.textureLabels[index]

		button.Visible, label.Visible = width >= 40, width >= 40
		button.Position = UDim2.fromOffset((column + 0.5) * slot, 34 + row * 64)
		label.Position = UDim2.fromOffset((column + 0.5) * slot, 78 + row * 64)
		label.Size = UDim2.fromOffset(math.max(0, slot - 4), 12)
	end

	window.newHelp.Position = UDim2.fromOffset(10, 34 + rows * 64)
	window.newEffects.Size = UDim2.new(1, -6, 0, height)

	return height
end

local function placeLeftColumn(window: Context.Context, card: Context.Card): number
	for index, slot in window.prefs.railOrder do
		local row = window.columnRows[slot]
		local shown = not table.find(window.prefs.railHidden, slot)
		local check = row:FindFirstChild("ColumnVisible") :: GuiObject

		row.Position = UDim2.fromOffset(8, 24 + (index - 1) * 28)
		window.columnLabels[slot].TextTransparency = if shown then 0 else 0.5
		check.Visible = shown
	end

	return card.height
end

local function placeGrowSpeed(window: Context.Context): number
	local title, help = window.growTitle, window.growHelp
	local titleHeight = Cards.fitText(title, 16)
	help.Position = UDim2.fromOffset(10, title.Position.Y.Offset + titleHeight + 2)

	return math.max(34, help.Position.Y.Offset + Cards.fitText(help, 12) + 6)
end

local function placeDiagnostics(window: Context.Context, card: Context.Card): number
	local details = window.details
	local width = math.max(1, PanelScale.logicalSize(details).X)
	local measured = window.TextService:GetTextSize(
		details.Text,
		details.TextSize,
		details.Font,
		Vector2.new(width, 100000)
	)

	local textHeight = math.max(12, math.ceil(measured.Y) + 2)
	details.Size = UDim2.new(1, -20, 0, textHeight)
	window.diagnostics.Size = UDim2.new(1, -6, 0, textHeight + 8)

	return math.max(card.height, textHeight + 8)
end

-- Cards that arrange their own contents and then tell how tall they are.
local PLACE_CARD: { [string]: (window: Context.Context, card: Context.Card) -> number } = {
	NewEffects = placeNewEffects,
	RailColumn = placeLeftColumn,
	GrowSpeed = placeGrowSpeed,
	BuildDiagnostics = placeDiagnostics,

	PanelSize = function(window)
		return window.panelSize.render()
	end,

	NewButton = function(window)
		return window.newButton.root.Size.Y.Offset
	end,

	GameCopy = function(window)
		local hint = window.copyHint
		return math.max(54, hint.Position.Y.Offset + Cards.fitText(hint, 30) + 6)
	end,

	GameScript = function(window)
		return window.runtimeCard.Size.Y.Offset
	end,
}

-- The Curves and Panel pages follow the order in SettingsCatalog. A card that the
-- catalog does not list is hidden on the Curves page and comes last on Panel.
local function inCatalogOrder(name: string, cards: { Context.Card }): { Context.Card }
	if name ~= "Editor" and name ~= "Panel" then
		return cards
	end

	local byId: { [string]: Context.Card } = {}
	for _, card in cards do
		byId[card.object.Name] = card
	end

	local ordered: { Context.Card } = {}
	local present: { [Instance]: boolean } = {}

	for _, id in ipairs(if name == "Panel" then Catalog.panel else Catalog.curve) do
		local card = byId[id]
		if card then
			table.insert(ordered, card)
			present[card.object] = true
		end
	end

	for _, card in cards do
		if name == "Panel" and not table.find(Catalog.panel, card.object.Name) then
			table.insert(ordered, card)
			present[card.object] = true
		end

		if not present[card.object] then
			card.object.Visible = false
		end
	end

	return ordered
end

local function isHidden(window: Context.Context, id: string, descriptor: any): boolean
	local prefs = window.prefs

	return (id == "PanelColor" and prefs.themeMode == "Studio")
		or (id == "LifeStripTexture" and not prefs.lifeStrip)
		or (id == "GrowSpeed" and prefs.edgeBehavior ~= "Grow")
		or (descriptor.fitAccuracy == false and (id == "CurveGame" or id == "FitAccuracy"))
end

-- A shortcut row grows with its long name, a conflict message and extra controls.
local function placeBindingRow(window: Context.Context, page: string, card: Context.Card, height: number)
	local row = card.object

	if page == "Keys" then
		local conflict = window.keyConflicts[row.Name:gsub("^KeyRow", "")]
		if conflict then
			conflict.layout()
		end
	end

	local headerHeight = (row:GetAttribute("PFXBindingHeaderHeight") :: number?) or 0
	local extraHeight = (row:GetAttribute("MouseExtraHeight") :: number?) or 0
	row.Size = UDim2.new(1, -6, 0, math.max(height, headerHeight) + extraHeight)
end

local function placeCard(
	window: Context.Context,
	page: string,
	card: Context.Card,
	measured: { [string]: number }
)
	local id = card.object.Name
	local place, toggle = PLACE_CARD[id], window.toggles[id]

	local height = if place
		then place(window, card)
		elseif toggle then toggle.layout()
		else measured[id] or card.height

	if page == "Mouse" or page == "Keys" then
		placeBindingRow(window, page, card, height)
	elseif page == "Editor" or page == "Panel" then
		local size = card.object.Size
		card.object.Size = UDim2.new(size.X.Scale, size.X.Offset, 0, height)
	end

	card.object.Visible = true
end

local function placePage(
	window: Context.Context,
	name: string,
	geometry: Geometry,
	descriptor: any,
	measured: { [string]: number }
)
	local page = window.pages[name]
	Gui.paint(page, "BackgroundColor3", Gui.tint("background", Gui.colors.background))
	page.BackgroundTransparency = if window.prefs.themeMode == "Light" then 0 else 1
	page.Position = UDim2.fromOffset(8, geometry.pageY)
	page.Size = UDim2.new(1, -16, 0, geometry.pageHeight)

	for order, card in inCatalogOrder(name, window.content[name]) do
		card.object.LayoutOrder = order

		if isHidden(window, card.object.Name, descriptor) then
			card.object.Visible = false
		else
			placeCard(window, name, card, measured)
		end
	end

	page.Visible = window.page == name and not window.searching()
end

local function renderTitle(window: Context.Context)
	local frame, footer, back = window.frame, window.footer, window.back

	back.Visible = window.page == "Diagnostics" and not window.searching()
	footer:SetAttribute("Selected", back.Visible)
	footer.BackgroundTransparency = if back.Visible then 0 else 1
	Gui.paint(footer, "BackgroundColor3", Gui.tint("selection", Tokens.colors.selFill))

	local label = if frame:GetAttribute("Module") == "Curves"
		then frame:GetAttribute("Property")
		else frame:GetAttribute("Module")

	window.windowTitle.Text = if window.page == "Diagnostics"
		then "Diagnostics"
		else "Settings - " .. tostring(label or "Curves")
end

local function layout(window: Context.Context)
	local descriptor = window.context()

	-- The first tab follows the open editor.
	if window.page == "Editor" or window.page == "Emitter" or window.page == "Texture" then
		window.page = descriptor.page
	end

	local rulesHeight = placeRules(window)
	local size = PanelScale.logicalSize(window.frame)
	local geometry = Layout.settings(size.X, size.Y, descriptor.label ~= nil)
	placeTabs(window, geometry, descriptor)

	local themeMode = window.prefs.themeMode
	local measured = {
		CurveRules = rulesHeight,
		AccentColor = window.accent.render(themeMode),
		FitAccuracy = placeAccuracy(window),
		PanelColor = window.tint.render(themeMode == "Light"),
		ThemeMode = placeThemeMode(window),
	}

	for name in window.content do
		placePage(window, name, geometry, descriptor, measured)
	end

	if window.searchView then
		window.searchView.place(geometry.pageY, geometry.pageHeight, themeMode == "Light")
	end

	renderTitle(window)
end

-- Applies numbers that are still being typed. False keeps the window as it is,
-- because one of them cannot be applied.
local function settle(window: Context.Context): boolean
	if not window.panelSize.settle() then
		return false
	end

	local draft, field = window.toleranceDraft, window.tolerance
	if draft and (field:IsFocused() or draft.retain()) then
		if not draft.commit() then
			return false
		end

		field:ReleaseFocus(false)
	end

	local growDraft, growValue = window.growDraft, window.growValue
	if growValue:IsFocused() or growDraft.editing() or growDraft.retain() then
		if not growDraft.commit() then
			return false
		end

		growValue:ReleaseFocus(false)
	end

	return true
end

function PageLayout.create(window: Context.Context)
	window.settle = function()
		return settle(window)
	end

	window.layout = function()
		layout(window)
	end
end

-- Arranges rows of choices and the scale controls.
function PageLayout.connect(window: Context.Context)
	local scope = window.scope
	local prefs = window.prefs
	local save = window.save
	local input = window.input
	local frame = window.frame
	local examples = window.examples
	local sizing = window.sizing
	local pages = window.pages
	local buttons = window.buttons
	local edgeHeight = window.edgeHeight
	local edge = window.edge
	local edgeChoices = window.edgeChoices
	local keyCard = window.keyCard
	local keyChoices = window.keyChoices
	local bottom = window.bottom
	local heights = window.heights
	local keyHint = window.keyHint

	for _, id in
		{
			"EdgeBehavior",
			"ShapeBar",
			"LifeStrip",
			"LifeStripTexture",
			"DragValues",
			"Bump",
			"ModeFeedback",
			"Crossing",
			"KeepRange",
			"RefitOnRelease",
			"SnapGlow",
			"NewKeyShape",
			"BottomNumbers",
		}
	do
		local row = buttons[id] or pages.Editor:FindFirstChild(id, true)
		if row and row:IsA("GuiObject") then
			examples.register(id, row, row:IsA("TextButton"))
		end
	end

	for _, id in { "TextureCopyLabel", "FlipbookSync" } do
		examples.register(id, buttons[id], true)
	end

	ChoiceRowLayout.attach(
		edge,
		{ edgeChoices.buttons.Grow, edgeChoices.buttons.Free, edgeChoices.buttons.Stop },
		22,
		edgeHeight
	)

	ChoiceRowLayout.attach(keyCard, keyChoices, 20, 56)
	ChoiceRowLayout.attach(
		bottom,
		{ heights.buttons["72"], heights.buttons["108"], heights.buttons["144"] },
		20,
		56
	)

	local scaleControls = SettingsScaleControls.new(
		frame,
		scope,
		input,
		prefs,
		frame,
		save,
		keyHint,
		function()
			sizing.reconcile()
			window.render()
		end,
		sizing.handles.Move
	)
	window.scaleControls = scaleControls
end

return PageLayout
