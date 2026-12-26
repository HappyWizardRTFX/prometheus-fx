--!strict
local PanelScale = require(script.Parent.PanelScale)
local DesignColors = require(script.Parent.DesignTokens).colors
local Confirm = require(script.Parent.ConfirmDialog)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Swatch = require(script.Parent.GradientSwatch)
local Builtins = require(script.Parent.Parent.editor.ColorPresets)
local Library = require(script.Parent.Parent.studio.ColorPresetStore)
local Store = require(script.Parent.Parent.studio.DocumentStore)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Types = require(script.Parent.Parent.Shared.Types)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Read = require(script.Parent.Parent.studio.SettingsRead)
local Draft = require(script.Parent.TextDraft)
local Action = require(script.Parent.ActionLease)
local Identity = require(script.Parent.Parent.editor.GradientIdentity)
local GradientHistory = require(script.Parent.Parent.studio.GradientHistory)
local PresetLayout = require(script.Parent.Parent.editor.PresetLayout)
local Tokens = require(script.Parent.DesignTokens)
local Pulse = require(script.Parent.CurvePulse)
local Hatch = require(script.Parent.HiddenGradientHatch)
local Shelf = {}
Shelf.expandedKey = "PFX_ColorShelfExpanded_v1"
function Shelf.new(
	parent: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	pluginInstance: Plugin,
	getSession: () -> Session.Session?,
	apply: ({ Types.ColorPoint }) -> boolean,
	settle: () -> boolean,
	message: TextLabel,
	hint: ((TextButton, string, Scope.Scope?) -> ())?,
	layoutPort: PresetLayout.Port?
)
	local root = Gui.frame(parent, {
		Name = "ColorPresets",
		Position = UDim2.fromOffset(0, 240),
		Size = UDim2.new(1, 0, 1, -240),
		BackgroundTransparency = 1,
	})
	root:SetAttribute("PFXWheelOwner", "ColorPalette")
	local _, savedExpanded = Read.get(pluginInstance, Shelf.expandedKey)
	local expanded = savedExpanded ~= false
	local toggleButton = Instance.new("TextButton")
	toggleButton.Name, toggleButton.Text = "PresetsToggle", "Presets"
	toggleButton.Position, toggleButton.Size = UDim2.fromOffset(12, 0), UDim2.fromOffset(60, 20)
	toggleButton.Font, toggleButton.TextSize = Enum.Font.Gotham, 12
	toggleButton.TextColor3, toggleButton.TextXAlignment = Gui.colors.muted, Enum.TextXAlignment.Left
	toggleButton.BackgroundTransparency, toggleButton.BorderSizePixel = 1, 0
	toggleButton.AutoButtonColor, toggleButton.Selectable = false, false
	toggleButton.Parent = root
	local toggleCaption = Gui.label(toggleButton, {
		Name = "Caption",
		Text = toggleButton.Text,
		TextSize = 12,
		Font = toggleButton.Font,
		TextColor3 = toggleButton.TextColor3,
		TextXAlignment = toggleButton.TextXAlignment,
		Size = UDim2.fromOffset(60, 16),
	})
	toggleButton.Text = ""
	require(script.Parent.ButtonFeedback).captionHover(toggleButton, toggleCaption, scope)
	local tabs = Gui.frame(root, {
		Name = "Categories",
		Position = UDim2.fromOffset(8, 20),
		Size = UDim2.new(1, -16, 0, 26),
		BackgroundTransparency = 1,
	})
	local list = Gui.scroller(root, {
		Name = "Variants",
		Position = UDim2.fromOffset(12, 50),
		Size = UDim2.new(1, -24, 1, -88),
		CanvasSize = UDim2.new(),
	})
	local footer = Gui.frame(root, {
		Name = "ShelfFooter",
		BackgroundTransparency = 1,
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -4),
		Size = UDim2.new(1, -24, 0, 28),
	})
	local trashButton = Gui.button(footer, "", {
		Name = "TrashGradient",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -32, 0, 0),
		Size = UDim2.fromOffset(28, 28),
	})
	local restoreButton = Gui.button(footer, "", {
		Name = "RestoreGradients",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(28, 28),
	})
	Icons.mount(trashButton, "TrashSoft", Gui.colors.text, 16)
	restoreButton:SetAttribute("PFXCenterHint", true)
	local restoreIcon = Icons.mount(restoreButton, "ShelfReset", Gui.colors.muted, 16)
	local dialog = Confirm.get(input)
	local resetState: any = nil
	local function closeReset()
		resetState = nil
		dialog.dismiss(root)
	end
	scope:addCleanup(closeReset)
	local trashStroke = Gui.stroke(trashButton, Tokens.presets.dangerText)
	trashStroke.Name, trashStroke.Enabled = "DropTarget", false
	if hint then
		hint(trashButton, "Drag a gradient here to delete it", scope)
		hint(restoreButton, "Reset Shelf", scope)
	end
	local records, libraryError, storedCount = Library.read(pluginInstance)
	local totalCount = storedCount or #records
	if libraryError then
		message.Text = libraryError
	end
	local category = "fire"
	local function categoryIndex(key: string): number?
		local index = table.find(PresetLayout.tabs, key)
		return if index == 6 then 0 else index
	end
	local function categoryKey(value: number | string): string?
		if type(value) == "string" then
			return if table.find(PresetLayout.tabs, value) then value else nil
		end
		return if value == 0
			then "mine"
			else if Builtins.builtins[value] then PresetLayout.tabs[value] else nil
	end
	local busy = false
	local generation = 0
	local selectedId: string? = nil
	local rows: { [string]: TextButton } = {}
	local variants: { TextButton } = {}
	local categories: { [string]: TextButton } = {}
	local rowScope = Scope.new()
	local rowActions: { TextButton } = {}
	local actions: { [TextButton]: any } = {}
	local layoutPrefs: PresetLayout.Layout = if layoutPort
		then layoutPort.read()
		else { order = {}, hidden = {} }
	local tileIds: { [TextButton]: string } = {}
	local cancelDrag: () -> () = function() end
	local revealing = false
	local header = Gui.frame(root, {
		Name = "MineHeader",
		BackgroundTransparency = 1,
		-- P499: start right of the "Presets" title so a narrow 200% shelf never overlaps it.
		Position = UDim2.fromOffset(76, -2),
		Size = UDim2.new(1, -88, 0, 20),
	})
	local mineCountProps = {
		Name = "MineCount",
		Text = "Mine 0",
		TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.fromScale(1, 1),
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
	}
	local mineCount = Gui.label(header, mineCountProps)
	local showHidden = Gui.button(header, "", {
		Name = "HiddenChip",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(0, 18),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		TextSize = 10,
	})
	Gui.corner(showHidden, 9)
	Gui.stroke(showHidden, Gui.tint("chipStroke", Tokens.colors.chipStroke))
	local chipPadding = Instance.new("UIPadding")
	chipPadding.PaddingLeft, chipPadding.PaddingRight = UDim.new(0, 6), UDim.new(0, 8)
	chipPadding.Parent = showHidden
	local hiddenIcon = Icons.mount(showHidden, "EyeOff", Tokens.colors.chipText, 12)
	hiddenIcon.Position = UDim2.new(0, 5.5, 0.5, 0)
	local hiddenCountText = Gui.label(showHidden, {
		Name = "HiddenCount",
		Text = "0 hidden",
		Position = UDim2.fromOffset(16, 0),
		Size = UDim2.fromOffset(0, 18),
		AutomaticSize = Enum.AutomaticSize.X,
		TextSize = 10,
		TextColor3 = Tokens.colors.chipText,
	})
	if hint then
		hint(showHidden, "Hidden gradients — Show or hide built-in gradients you hid earlier.", scope)
	end
	local saveButton = Gui.button(header, "", {
		Name = "SaveCurrent",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = Gui.tint("canvas", Gui.colors.canvas),
		BackgroundTransparency = 1,
		Visible = false,
	})
	local saveCorner = saveButton:FindFirstChildOfClass("UICorner") :: UICorner
	saveCorner.CornerRadius = UDim.new(0, 4)
	local saveIcon = Icons.mount(saveButton, "Plus", Gui.colors.dim, 12)
	saveButton:SetAttribute("PFXCompactHint", true)
	if hint then
		hint(saveButton, "Save gradient — Add the current color gradient to Mine.", scope)
	end
	local function layoutHeader()
		local reserved = (if saveButton.Visible then 26 else 0)
			+ (if showHidden.Visible then PanelScale.logicalSize(showHidden).X + 8 else 0)
		mineCount.Size = UDim2.new(1, -reserved, 1, 0)
		showHidden.Position = UDim2.new(1, if saveButton.Visible then -26 else -4, 0.5, 0)
	end
	scope:track(showHidden:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutHeader))
	scope:track(showHidden:GetPropertyChangedSignal("Visible"):Connect(layoutHeader))
	scope:track(saveButton:GetPropertyChangedSignal("Visible"):Connect(layoutHeader))
	local mineEmpty = Gui.label(root, {
		Name = "MineEmpty",
		Position = UDim2.fromOffset(15, 50),
		Size = UDim2.new(1, -30, 0, 26),
		TextSize = 10,
		TextColor3 = Gui.colors.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Interactable = false,
		Visible = false,
	})
	local undoButton = Gui.button(message, "Undo", {
		Name = "UndoHiddenGradient",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 40, 0, 0),
		Size = UDim2.fromOffset(36, 18),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextColor3 = Gui.colors.white,
		TextSize = 10,
		Visible = false,
		ZIndex = 12,
	})
	if hint then
		hint(undoButton, "Undo — Bring back the gradient you just hid.", scope)
	end
	local toastPadding = Instance.new("UIPadding")
	toastPadding.Parent = message
	local toastId: string? = nil
	local toastText: string? = nil
	local undoOffer: any = nil
	local toastGeneration = 0
	local toastDelay: thread? = nil
	local pulse = Pulse.new(root)
	local rename: any = nil
	local consumedKeys = setmetatable({} :: { [InputObject]: boolean }, { __mode = "k" })
	local settleName: () -> boolean = function()
		return true
	end
	local cancelName: () -> () = function() end
	local cancelRenameTask: () -> () = function() end
	local cancelTabs: () -> () = function() end
	local function clearToast()
		toastText = nil
		toastId = nil
		undoOffer = nil
		undoButton.Visible = false
		toastPadding.PaddingRight = UDim.new()
		if toastDelay then
			pcall(task.cancel, toastDelay)
			toastDelay = nil
		end
	end
	local function dismissToast()
		local ownsText = message.Text == toastText
		clearToast()
		if ownsText then
			message.Text = ""
		end
	end
	local function showToast(id: string, text: string?, offer: any?)
		clearToast()
		toastId = id
		undoOffer = offer
		toastGeneration = generation
		undoButton.Visible = true
		toastPadding.PaddingRight = UDim.new(0, 40)
		local finalText = text or "Gradient hidden"
		toastText = finalText
		message.Text = finalText
		message.TextColor3 = Gui.colors.muted
		Gui.textMinimum(message, 3)
		toastDelay = task.delay(Tokens.timing.toast, function()
			if scope.destroyed then
				return
			end
			toastDelay = nil
			if message.Text == toastText then
				dismissToast()
			elseif toastGeneration == generation then
				clearToast()
			end
		end)
	end
	scope:addCleanup(function()
		clearToast()
		pulse.stop()
	end)
	local ghost = Gui.frame(parent, {
		Name = "PresetDrag",
		Size = UDim2.fromOffset(80, 26),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		BackgroundTransparency = 0.3,
		Visible = false,
		Interactable = false,
		ZIndex = 38,
	})
	scope:own(ghost)
	local function bindButton(
		button: TextButton,
		run: () -> boolean?,
		right: (() -> boolean?)?,
		owner: Scope.Scope?,
		documentAction: boolean?,
		keyboardOnly: boolean?
	)
		local owned = owner or scope
		actions[button] = Action.bind(
			button,
			owned,
			input,
			function()
				local s = getSession()
				return {
					owner = if s then Draft.owner(s) else nil,
					epoch = if s then s.epoch else 0,
					revision = if s then s.revision else 0,
					keyId = if s then s.document.id else "GradientLibrary",
				}
			end,
			function()
				return generation
			end,
			function(isRight)
				if not settleName() then
					return false
				end
				if input.active and input.state ~= "Wheel" then
					return false
				end
				if input.state == "Wheel" then
					input:finish(false)
				end
				return isRight or documentAction == false or settle()
			end,
			run,
			right,
			function(event)
				return not consumedKeys[event]
					and (button:GetAttribute("TabKey") == nil or (not input:matches(
						"renameCategory",
						event,
						nil,
						button
					) and not input:matches("moveCategory", event, "drag", button)))
					and (not keyboardOnly or event.UserInputType == Enum.UserInputType.Keyboard)
			end
		)
		if owner == rowScope then
			table.insert(rowActions, button)
		end
	end
	local rebuild: (boolean?) -> ()
	local selectCategory: (number | string) -> boolean
	local lastSource: Types.ValueSource? = nil
	local lastEditable: boolean? = nil
	local function alive(): boolean
		return not scope.destroyed and root.Parent ~= nil
	end
	local function shown(): boolean
		if not expanded or not alive() or not input.widget.Enabled then
			return false
		end
		local ancestor: Instance? = root
		while ancestor do
			if ancestor:IsA("GuiObject") and not ancestor.Visible then
				return false
			end
			ancestor = ancestor.Parent
		end
		return true
	end
	local function find(id: string): Library.Preset?
		for _, record in records do
			if record.id == id then
				return record
			end
		end
		return nil
	end
	local function refresh(): boolean
		local fresh, problem, total = Library.read(pluginInstance)
		lastSource, lastEditable = nil, nil
		if problem then
			libraryError = problem
			message.Text = problem
			return false
		end
		if libraryError then
			message.Text = ""
		end
		libraryError = nil
		totalCount = total or #fresh
		table.clear(records)
		for _, record in fresh do
			table.insert(records, record)
		end
		return true
	end
	local savedMessage = "Gradient library saved"
	local statusTimer: thread? = nil
	local function clearSavedStatus()
		if statusTimer then
			task.cancel(statusTimer)
			statusTimer = nil
		end
		if message.Text == savedMessage then
			message.Text = ""
		end
	end
	scope:addCleanup(clearSavedStatus)
	local function status(ok: boolean, problem: string?)
		if alive() then
			clearSavedStatus()
			message.TextColor3 = Tokens.colors.statusText
			message.Text = if ok then savedMessage else problem or "Could not save gradients"
			if ok then
				statusTimer = task.delay(1.6, function()
					statusTimer = nil
					clearSavedStatus()
				end)
			end
		end
	end
	local function applyBuiltin(index: number, variant: number?): boolean
		local preset = Builtins.builtins[index]
		local points = if preset then preset.variants[variant or 1] else nil
		return points ~= nil and apply(points)
	end
	local function close()
		clearSavedStatus()
		closeReset()
		cancelRenameTask()
		cancelName()
		cancelTabs()
		dismissToast()
		pulse.stop()
		cancelDrag()
		generation += 1
	end
	local key: (string) -> boolean
	local nameKey: (InputObject) -> boolean
	local journal = GradientHistory.new(pluginInstance, function(ok, problem)
		status(ok, problem)
		if alive() and ok then
			local beforeLayout, beforeRecords = Read.copy(layoutPrefs), Read.copy(records)
			if layoutPort then
				layoutPrefs = layoutPort.read()
			end
			if
				refresh()
				and (not Read.equal(beforeLayout, layoutPrefs) or not Read.equal(beforeRecords, records))
			then
				rebuild()
			end
		end
	end, layoutPort)
	scope:addCleanup(journal.close)
	local function styleTabs()
		for _, button in categories do
			local tabKey = button:GetAttribute("TabKey") :: string
			local selected = tabKey == category
			local customName = if layoutPrefs.categoryNames then layoutPrefs.categoryNames[tabKey] else nil
			button.Text = if customName and customName ~= "" then customName else button.Name
			Gui.paint(
				button,
				"BackgroundColor3",
				if selected
					then Gui.tint("selection", DesignColors.selFill)
					else Gui.tint("panel", Gui.colors.panel)
			)
		end
	end
	local function layoutTabs()
		local position = 0
		for _, tabKey in layoutPrefs.categoryOrder or PresetLayout.tabs do
			for _, button in categories do
				if button:GetAttribute("TabKey") == tabKey then
					button.Position = UDim2.fromScale(position / 6, 0)
					position += 1
				end
			end
		end
	end
	local function layout()
		local columns = 3
		local pitch = 30
		local i = 0
		for _, object in list:GetChildren() do
			if not object:IsA("GuiObject") then
				continue
			end
			object.Position = UDim2.new(i % columns / columns, 3, 0, math.floor(i / columns) * pitch)
			object.Size = UDim2.new(1 / columns, -6, 0, pitch - 4)
			i += 1
		end
		list.CanvasSize = UDim2.fromOffset(0, math.ceil(i / columns) * pitch)
	end
	local function allItems(): { any }
		local items: { any } = {}
		for index, preset in Builtins.builtins do
			for variant, points in preset.variants do
				table.insert(items, {
					id = "builtin:" .. index .. ":" .. variant,
					home = PresetLayout.tabs[index],
					category = index,
					variant = variant,
					points = points,
				})
			end
		end
		for _, record in records do
			table.insert(
				items,
				{ id = "mine:" .. record.id, home = "mine", record = record, points = record.points }
			)
		end
		return items
	end
	local function itemTab(item: any, prefs: PresetLayout.Layout): string
		local placed = if prefs.placement then prefs.placement[item.id] else nil
		return if placed and table.find(PresetLayout.tabs, placed) then placed else item.home
	end
	local function catalogFor(tabKey: string, prefs: PresetLayout.Layout): { any }
		local items: { any } = {}
		local ranks = {}
		for i, id in prefs.order do
			ranks[id] = i
		end
		for i, item in allItems() do
			if
				itemTab(item, prefs) == tabKey
				and not (item.category and table.find(prefs.removed or {}, item.id))
			then
				item.rank = ranks[item.id] or (257 + i)
				table.insert(items, item)
			end
		end
		table.sort(items, function(a, b)
			return a.rank < b.rank
		end)
		return items
	end
	local function catalog(): { any }
		return catalogFor(category, layoutPrefs)
	end
	local function saveLayout(
		after: PresetLayout.Layout,
		before: PresetLayout.Layout?,
		tabsOnly: boolean?,
		nativeLabel: string?,
		ranks: { [string]: boolean }?
	): (boolean, any?, string?)
		local ok, problem = true, nil
		local entry: any = nil
		local epoch = generation
		busy = true
		if nativeLabel then
			ok, problem, entry = journal.changeLayout(before or layoutPrefs, after, nativeLabel, ranks)
		elseif layoutPort then
			ok, problem = layoutPort.write(before or layoutPrefs, after)
		end
		busy = false
		layoutPrefs = if layoutPort then layoutPort.read() else after
		if nativeLabel and not entry then
			clearToast()
			status(false, problem)
			return false, nil, problem
		end
		if alive() and epoch == generation then
			message.Text = if ok then "Preset layout saved" else problem or "Could not save preset layout"
			if tabsOnly then
				clearToast()
				styleTabs()
				layoutTabs()
			else
				rebuild()
			end
		end
		return ok, entry, problem
	end
	local function moveToTab(id: string, target: string, baseline: PresetLayout.Layout?): boolean
		if busy or not alive() or not categoryKey(target) or target == category then
			return false
		end
		local before = baseline or layoutPrefs
		local item
		for _, candidate in catalogFor(category, before) do
			if candidate.id == id then
				item = candidate
				break
			end
		end
		if not item then
			return false
		end
		local after = Read.copy(before)
		after.placement = after.placement or {}
		after.placement[id] = if target == item.home then nil else target
		local index = table.find(after.order, id)
		if index then
			table.remove(after.order, index)
		end
		for _, other in catalogFor(target, before) do
			if other.id ~= id and not table.find(after.order, other.id) then
				table.insert(after.order, other.id)
			end
		end
		table.insert(after.order, id)
		local epoch = generation
		local ok, entry, problem = saveLayout(after, before, false, "PFX: Move gradient", { [id] = true })
		if entry and shown() and generation == epoch + 1 then
			showToast(
				id,
				if ok then "Gradient moved" else problem or "Could not move gradient",
				{ entry = entry }
			)
		end
		return ok
	end
	local function visibility(id: string, hidden: boolean): boolean
		if busy or not alive() then
			return false
		end
		local ok, problem
		if layoutPort and layoutPort.setHidden then
			-- Show the result at once; the stored write follows and only a
			-- failure rolls the shelf back.
			local optimistic = Read.copy(layoutPrefs)
			local index = table.find(optimistic.hidden, id)
			if hidden and not index then
				table.insert(optimistic.hidden, id)
			elseif not hidden and index then
				table.remove(optimistic.hidden, index)
			end
			layoutPrefs = optimistic
			rebuild()
			busy = true
			ok, problem = journal.setHidden(id, hidden)
			busy = false
			local stored = layoutPort.read()
			local same = #stored.hidden == #optimistic.hidden
			if same then
				for i, value in stored.hidden do
					if optimistic.hidden[i] ~= value then
						same = false
						break
					end
				end
			end
			layoutPrefs = stored
			status(ok, problem)
			if alive() and (not ok or not same) then
				rebuild()
			end
		else
			local after = Read.copy(layoutPrefs)
			local index = table.find(after.hidden, id)
			if hidden and not index then
				table.insert(after.hidden, id)
			elseif not hidden and index then
				table.remove(after.hidden, index)
			end
			ok = saveLayout(after)
		end
		if ok and hidden and alive() then
			showToast(id)
		end
		return ok
	end
	local function hide(id: string): boolean
		local after = Read.copy(layoutPrefs)
		if table.find(after.hidden, id) then
			return false
		end
		return visibility(id, true)
	end
	local function undoHidden(): boolean
		local id = toastId
		if not id or toastGeneration ~= generation then
			return false
		end
		return visibility(id, false)
	end
	local function currentLayout(): PresetLayout.Layout?
		if layoutPort and layoutPort.refresh then
			local value, problem = layoutPort.refresh()
			if not value then
				status(false, problem)
				return nil
			end
			layoutPrefs = value
		end
		return Read.copy(layoutPrefs)
	end
	local function restorable(prefs: PresetLayout.Layout): { [string]: boolean }
		local affected = {}
		for _, item in allItems() do
			if
				(prefs.placement and prefs.placement[item.id] ~= nil)
				or table.find(prefs.order, item.id)
				or table.find(prefs.hidden, item.id)
				or (item.category and table.find(prefs.removed or {}, item.id))
			then
				affected[item.id] = true
			end
		end
		return affected
	end
	local function footerState()
		local enabled = next(restorable(layoutPrefs)) ~= nil and not busy
		restoreButton.Active, restoreButton.Interactable = enabled, enabled
		restoreButton.BackgroundTransparency = if enabled then trashButton.BackgroundTransparency else 0.6
		local hover = restoreButton:FindFirstChild("HoverStroke")
		if hover and hover:IsA("UIStroke") and not enabled then
			hover.Enabled = false
		end
		Icons.color(restoreIcon, if enabled then Gui.colors.text else Gui.colors.muted)
	end
	local function undoShelf(): boolean
		local offer = undoOffer
		if not offer then
			return undoHidden()
		end
		if busy or not shown() or toastGeneration ~= generation then
			return false
		end
		if offer.entry then
			local epoch = generation
			busy = true
			local ok, problem = journal.undoLayout(offer.entry)
			busy = false
			status(ok, problem)
			if ok and shown() and generation == epoch then
				layoutPrefs = if layoutPort then layoutPort.read() else layoutPrefs
				rebuild()
			end
			return ok
		end
		if offer.snapshot then
			local epoch = generation
			busy = true
			local ok, problem = journal.undoDelete(offer.snapshot)
			busy = false
			status(ok, problem)
			if ok and shown() and generation == epoch and refresh() then
				rebuild()
			end
			return ok
		end
		local current = currentLayout()
		if not current then
			return false
		end
		local desired, problem = PresetLayout.delta(current, offer.after, offer.before)
		if not desired then
			status(false, problem)
			return false
		end
		local ok = saveLayout(desired, current)
		if not ok and shown() then
			showToast("layout", "Could not undo shelf change", offer)
		end
		return ok
	end
	local function removeGradient(id: string, baseline: PresetLayout.Layout?, expected: any?): boolean
		if busy or not shown() then
			return false
		end
		local epoch = generation
		if string.sub(id, 1, 5) == "mine:" then
			local record = expected or find(string.sub(id, 6))
			if not record then
				return false
			end
			busy = true
			local ok, failure, snapshot = journal.remove(record.id, record)
			if not snapshot then
				busy = false
				status(false, failure)
				return false
			end
			busy = false
			status(ok, failure)
			if shown() and generation == epoch then
				refresh()
				rebuild()
				-- An unconfirmed write may already have removed the record. Keep
				-- its verified snapshot available instead of losing recovery.
				showToast(id, if ok then "Gradient deleted" else failure, { snapshot = snapshot })
			end
			return ok
		end
		local exists = false
		for _, item in allItems() do
			exists = exists or (item.category ~= nil and item.id == id)
		end
		if not exists then
			return false
		end
		local before = Read.copy(baseline or layoutPrefs)
		local after = Read.copy(before)
		after.removed = after.removed or {}
		if table.find(after.removed, id) then
			return false
		end
		table.insert(after.removed, id)
		local ok, entry, problem = saveLayout(after, before, false, "PFX: Remove built-in gradient")
		if entry and shown() and generation == epoch + 1 then
			showToast(
				id,
				if ok then "Built-in gradient removed" else problem or "Could not remove gradient",
				if entry then { entry = entry } else nil
			)
		end
		return ok
	end
	local function confirmReset(yes: boolean): boolean
		local state = resetState
		closeReset()
		if not state then
			return false
		end
		if not yes then
			return true
		end
		if
			busy
			or not alive()
			or not input.widget.Enabled
			or state.generation ~= generation
			or (not state.fromQuick and (not shown() or state.session ~= getSession()))
		then
			return false
		end
		local before = state.layout
		local affected = restorable(before)
		local after = Read.copy(before)
		for _, slot in { "removed", "hidden", "order" } do
			for i = #after[slot], 1, -1 do
				local id = after[slot][i]
				if affected[id] and (slot ~= "removed" or string.sub(id, 1, 8) == "builtin:") then
					table.remove(after[slot], i)
				end
			end
		end
		for id in affected do
			after.placement[id] = nil
		end
		local epoch = generation
		local ok, entry, problem = saveLayout(after, before, false, "PFX: Reset gradient shelf")
		if entry and shown() and generation == epoch + 1 then
			showToast(
				"reset",
				if ok then "Gradient shelf reset" else problem or "Could not reset gradient shelf",
				{ entry = entry }
			)
		end
		return ok
	end
	local function restoreBuiltins(fromQuick: boolean?): boolean
		if busy or not alive() or not input.widget.Enabled or (not fromQuick and not shown()) then
			return false
		end
		if input.active or not settleName() or not refresh() then
			return false
		end
		local epoch = generation
		local before = currentLayout()
		if not before or epoch ~= generation or (not fromQuick and not shown()) then
			return false
		end
		local affected = restorable(before)
		if next(affected) == nil then
			footerState()
			return false
		end
		resetState =
			{ layout = before, generation = generation, session = getSession(), fromQuick = fromQuick }
		return dialog.show(
			root,
			"Reset the gradient shelf?",
			"Restore the original positions and visibility. Your saved gradients and tab names stay in the shelf.",
			"Reset shelf",
			confirmReset,
			"Pointer"
		)
	end
	bindButton(undoButton, undoShelf, nil, nil, false)
	bindButton(trashButton, function()
		message.Text = "Drag a gradient here to delete it"
		return true
	end, nil, nil, false)
	bindButton(restoreButton, restoreBuiltins, nil, nil, false)
	local registry = require(script.Parent.Parent.editor.CommandRegistry)
	registry.control(undoButton, scope, "Color.Shelf.Undo", "Undo", "Color", nil, actions[undoButton].invoke)
	registry.control(
		trashButton,
		scope,
		"Color.Shelf.Trash",
		"Drag a gradient here to delete it",
		"Color",
		"TrashSoft",
		actions[trashButton].invoke
	)
	registry.tag(restoreButton, "Color.Shelf.Restore")
	local function toggleHidden(): boolean
		if busy then
			return false
		end
		revealing = not revealing
		rebuild()
		return true
	end
	local function restoreHidden(): boolean
		local after = Read.copy(layoutPrefs)
		for _, item in catalog() do
			local i = table.find(after.hidden, item.id)
			if i then
				table.remove(after.hidden, i)
			end
		end
		return saveLayout(after)
	end
	local function reorder(from: string, onto: string): boolean
		if from == onto then
			return false
		end
		local ids = {}
		for _, item in catalog() do
			table.insert(ids, item.id)
		end
		local a, b = table.find(ids, from), table.find(ids, onto)
		if not a or not b then
			return false
		end
		table.remove(ids, a)
		table.insert(ids, b, from)
		local after = Read.copy(layoutPrefs)
		for i = #after.order, 1, -1 do
			if table.find(ids, after.order[i]) then
				table.remove(after.order, i)
			end
		end
		for _, id in ids do
			table.insert(after.order, id)
		end
		return saveLayout(after)
	end
	local drag: any = nil
	local updateSelection: () -> ()
	local ghostPreview: GuiObject? = nil
	local dropTab: TextButton? = nil
	local dropCue = false
	local function tabAtPointer(): TextButton?
		for _, button in categories do
			if input:inside(button) then
				return button
			end
		end
		return nil
	end
	local function markDrop(button: TextButton?)
		if dropTab == button then
			return
		end
		if dropTab then
			local stroke = dropTab:FindFirstChild("DropTarget") :: UIStroke?
			if stroke then
				stroke.Enabled = false
			end
		end
		dropTab = button
		if button then
			local stroke = button:FindFirstChild("DropTarget") :: UIStroke?
			if stroke then
				stroke.Enabled = true
			end
			message.Text = if button == trashButton
				then "Drop to delete gradient"
				else "Drop to move to " .. button.Text
			dropCue = true
		elseif dropCue then
			message.Text = ""
			dropCue = false
		end
	end
	local function clearGhost()
		markDrop(nil)
		ghost.Visible = false
		if ghostPreview then
			ghostPreview:Destroy()
			ghostPreview = nil
		end
	end
	local function dragFinish(cancel: boolean)
		local current = drag
		drag = nil
		clearGhost()
		if not current or cancel or current.generation ~= generation or not alive() then
			return
		end
		local s = getSession()
		if
			not s
			or Draft.owner(s) ~= current.owner
			or s.epoch ~= current.epoch
			or s.revision ~= current.revision
		then
			return
		end
		local point = input:position(parent)
		local moved = current.moved or (point - current.start).Magnitude > 4
		if current.sortOnly and not moved then
			return
		end
		if current.middle then
			if not moved and current.button.Parent and input:inside(current.button) then
				local hidden = table.find(layoutPrefs.hidden, current.id) ~= nil
				visibility(current.id, not hidden)
			end
			return
		end
		if moved and not current.reorder then
			return
		end
		if not moved then
			if current.button.Parent and input:inside(current.button) then
				for _, item in catalog() do
					if item.id == current.id then
						local applied =
							apply(if current.right then Builtins.reversed(item.points) else item.points)
						if applied then
							selectedId = if item.record then item.record.id else nil
							lastSource = nil
							updateSelection()
						end
						return
					end
				end
			end
			return
		end
		if input:inside(trashButton) then
			removeGradient(current.id, current.layout, current.record)
			return
		end
		local tab = tabAtPointer()
		if tab then
			moveToTab(current.id, tab:GetAttribute("TabKey") :: string, current.layout)
			return
		end
		if not input:inside(list) then
			return
		end
		for button, id in tileIds do
			local p = PanelScale.logicalPosition(button, parent)
			if
				point.X >= p.X
				and point.Y >= p.Y
				and point.X <= p.X + PanelScale.logicalSize(button).X
				and point.Y <= p.Y + PanelScale.logicalSize(button).Y
			then
				reorder(current.id, id)
				return
			end
		end
	end
	cancelDrag = function()
		if drag then
			input:finish(true)
		end
		drag = nil
		clearGhost()
	end
	local function dragPress(button: TextButton, event: InputObject)
		local middle = input:matches("shelfMiddle", event, nil, button)
		local right = input:matches("shelfOptions", event, nil, button)
		local sort = input:matches("sortPresets", event, "drag", button)
		local plainLeft = not middle
			and not right
			and Input.isButton(event, "Left")
			and not input:modified(event)
		if
			(not sort and not middle and not right and not Input.isButton(event, "Left"))
			or busy
			or input:isBlocked(event, button)
			or (input.active and input.state ~= "Wheel")
		then
			return
		end
		if input.state == "Wheel" then
			input:finish(false)
		end
		if not settleName() or not settle() or not input:claimPress(event) then
			return
		end
		local s = getSession()
		if not s or not button.Parent or not tileIds[button] then
			return
		end
		if middle and not sort then
			-- Middle click hides or shows on press, without waiting for release.
			local id = tileIds[button]
			visibility(id, table.find(layoutPrefs.hidden, id) == nil)
			return
		end
		local start = input:position(parent)
		input:begin(event, parent, function(point, delta)
			local current = drag
			if
				not current
				or current.generation ~= generation
				or s ~= getSession()
				or s.epoch ~= current.epoch
				or s.revision ~= current.revision
			then
				input:finish(true)
				return
			end
			current.moved = current.moved or delta.Magnitude > 4
			local tab = if current.moved and current.reorder then tabAtPointer() else nil
			markDrop(
				if current.moved
						and current.reorder
						and input:inside(trashButton)
					then trashButton
					else if tab and tab:GetAttribute("TabKey") ~= category then tab else nil
			)
			if current.moved and current.reorder and not ghostPreview then
				local feedback = require(script.Parent.ButtonFeedback).get(button)
				if feedback then
					feedback.state(false, false)
				end
				local preview = button:FindFirstChild("Preview")
				if preview and preview:IsA("GuiObject") then
					local copy = preview:Clone()
					ghostPreview = copy
					ghost.Size =
						UDim2.fromOffset(PanelScale.logicalSize(preview).X, PanelScale.logicalSize(preview).Y)
					ghost.BackgroundTransparency = 1
					copy.Position, copy.Size, copy.ZIndex = UDim2.new(), UDim2.fromScale(1, 1), 39
					for _, child in copy:GetDescendants() do
						if child:IsA("GuiObject") then
							child.ZIndex = 39
						end
					end
					copy.Parent = ghost
				end
			end
			ghost.Visible = current.moved and current.reorder and ghostPreview ~= nil
			ghost.Position = UDim2.fromOffset(point.X + 8, point.Y + 8)
		end, dragFinish, true)
		drag = {
			id = tileIds[button],
			start = start,
			owner = Draft.owner(s),
			epoch = s.epoch,
			revision = s.revision,
			generation = generation,
			layout = Read.copy(layoutPrefs),
			record = Read.copy(find(string.sub(tileIds[button], 6))),
			button = button,
			middle = middle,
			right = right,
			reorder = sort or plainLeft,
			sortOnly = sort and not plainLeft,
			moved = false,
		}
	end
	scope:addCleanup(cancelDrag)
	registry.control(showHidden, scope, "Color.Shelf.Hidden", "Show hidden", "Color", nil, toggleHidden)
	scope:track(showHidden.Activated:Connect(toggleHidden))
	local saveHovered = false
	local function saveState()
		local s = getSession()
		local source = if s then s:view().source else nil
		local points = if source and source.channels.r then Gradient.points(source) else nil
		local record = if selectedId then find(selectedId) else nil
		local state, text, color = "ready", "Save current gradient to Mine", Gui.colors.dim
		if not s or not s:isEditable() or libraryError ~= nil or busy then
			state, color = "off", Gui.colors.grid
		elseif points and record and Identity.same(record.points, points) then
			state, text, color = "saved", "Already in Mine. Click to show it.", Gui.colors.grid
		elseif totalCount >= 48 then
			state, text, color = "full", "At most 48 custom gradients.", Gui.colors.grid
		end
		local enabled = state == "ready" or state == "saved"
		saveHovered = saveHovered and enabled and saveButton.Visible
		saveButton.Active, saveButton.Interactable = enabled, enabled
		saveButton.BackgroundTransparency = if saveHovered then 0 else 1
		Icons.color(saveIcon, if saveHovered then Gui.colors.text else color)
		saveButton:SetAttribute("Hint", text)
		saveButton:SetAttribute("SaveState", state)
	end
	scope:track(saveButton.MouseEnter:Connect(function()
		saveHovered = true
		saveState()
	end))
	scope:track(saveButton.MouseLeave:Connect(function()
		saveHovered = false
		saveState()
	end))
	updateSelection = function()
		local s = getSession()
		local source = if s then s:view().source else nil
		local editable = s ~= nil and s:isEditable()
		if source == lastSource and editable == lastEditable then
			return
		end
		lastSource, lastEditable = source, editable
		local points = if source and source.channels.r then Gradient.points(source) else nil
		local selected = if selectedId then find(selectedId) else nil
		if not selected or not points or not Identity.same(selected.points, points) then
			selectedId = nil
			for _, record in records do
				if points and Identity.same(record.points, points) then
					selectedId = record.id
					break
				end
			end
		end
		for id, button in rows do
			button.Active, button.Interactable = true, true
			local stroke = button:FindFirstChild("SelectedStroke", true) :: UIStroke
			stroke.Enabled = selectedId == id
		end
		saveState()
		for _, button in variants do
			local preset = Builtins.builtins[button:GetAttribute("Category") :: number]
			local i = button:GetAttribute("Variant") :: number
			button.Active, button.Interactable = editable, editable
			local stroke = button:FindFirstChild("SelectedStroke", true) :: UIStroke
			stroke.Enabled = preset ~= nil and points ~= nil and Identity.same(preset.variants[i], points)
		end
	end
	local function tile(name: string, points: { Types.ColorPoint }): TextButton
		local button = Gui.button(list, "", {
			Name = name,
			ClipsDescendants = true,
			BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		})
		local preview = Gui.frame(button, {
			Name = "Preview",
			ClipsDescendants = true,
			Position = UDim2.fromOffset(3, 3),
			Size = UDim2.new(1, -6, 1, -6),
			BackgroundTransparency = 1,
			Interactable = false,
		})
		Swatch.draw(preview, points)
		local edge = Gui.frame(preview, {
			Name = "RoundedEdge",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			Interactable = false,
			ZIndex = preview.ZIndex + 2,
		})
		Gui.corner(edge, 4)
		local outer = Gui.stroke(edge, button.BackgroundColor3, 4)
		outer.BorderStrokePosition = Enum.BorderStrokePosition.Outer
		local selection = Gui.stroke(edge, Gui.tint("selectedStroke", Gui.colors.accent), 1)
		selection.BorderStrokePosition = Enum.BorderStrokePosition.Inner
		selection.Name, selection.Enabled = "SelectedStroke", false
		require(script.Parent.ButtonFeedback).attach(button, rowScope).presetHover(preview)
		rowScope:track(button:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
			outer.Color = button.BackgroundColor3
		end))
		return button
	end
	local function flashRow(id: string)
		local token = generation
		task.defer(function()
			local button = rows[id]
			if not alive() or generation ~= token or not button then
				return
			end
			local y = button.Position.Y.Offset
			PanelScale.setCanvasPosition(
				list,
				Vector2.new(
					0,
					math.clamp(
						y - (PanelScale.logicalSize(list).Y - PanelScale.logicalSize(button).Y) / 2,
						0,
						math.max(0, list.CanvasSize.Y.Offset - PanelScale.logicalSize(list).Y)
					)
				)
			)
			pulse.rebind({
				{
					id = id,
					position = PanelScale.logicalPosition(button, root) + PanelScale.logicalSize(button) / 2,
					diameter = math.max(
						1,
						math.min(PanelScale.logicalSize(button).X, PanelScale.logicalSize(button).Y) / 3.5
					),
				},
			}, Tokens.colors.okText)
			pulse.start({ [id] = true }, Tokens.colors.okText)
		end)
	end
	local function saveCurrent(): (boolean, string?)
		if busy or not alive() or not settle() then
			return false, nil
		end
		local s = getSession()
		if not s or not s:isEditable() or s.document.source.kind ~= "ColorGradient" or not refresh() then
			return false, nil
		end
		local epoch = generation
		local points = Gradient.points(s:view().source)
		for _, record in records do
			if Identity.same(record.points, points) then
				category, selectedId =
					itemTab({ id = "mine:" .. record.id, home = "mine" }, layoutPrefs), record.id
				local hidden = table.find(layoutPrefs.hidden, "mine:" .. record.id) ~= nil
				if hidden and not visibility("mine:" .. record.id, false) then
					return false, record.id
				end
				rebuild()
				styleTabs()
				message.Text = "Gradient already saved" .. (if hidden then " - shown it again." else ".")
				message.TextColor3 = Tokens.colors.okText
				flashRow(record.id)
				return false, record.id
			end
		end
		if totalCount >= 48 then
			status(false, "At most 48 custom gradients can be saved")
			return false, nil
		end
		local used: { [string]: boolean } = {}
		for _, record in records do
			used[record.name] = true
		end
		local n = 1
		while used["Gradient " .. n] do
			n += 1
		end
		local id = Store.id()
		local record = { id = id, name = "Gradient " .. n, points = points }
		busy = true
		saveState()
		local ok, problem = Library.add(pluginInstance, record)
		busy = false
		status(ok, problem)
		if ok and alive() and epoch == generation and refresh() then
			category = "mine"
			selectedId = id
			rebuild()
			styleTabs()
			flashRow(id)
		end
		saveState()
		return ok, if ok then id else nil
	end
	bindButton(saveButton, function()
		return (saveCurrent())
	end, nil, scope, true)
	rebuild = function(preserveUndo: boolean?)
		if not alive() then
			return
		end
		generation += 1
		if preserveUndo and undoOffer then
			toastGeneration = generation
		else
			dismissToast()
		end
		pulse.stop()
		cancelDrag()
		for _, button in rowActions do
			actions[button] = nil
		end
		table.clear(rowActions)
		rowScope:destroy()
		rowScope = Scope.new()
		for _, child in list:GetChildren() do
			child:Destroy()
		end
		table.clear(rows)
		table.clear(variants)
		table.clear(tileIds)
		lastSource, lastEditable = nil, nil
		local items = catalog()
		local hiddenCount = 0
		local visibleCount = 0
		for _, item in items do
			local itemHidden = table.find(layoutPrefs.hidden, item.id) ~= nil
			if itemHidden then
				hiddenCount += 1
				if not revealing then
					continue
				end
			else
				visibleCount += 1
			end
			local itemId = item.id
			local button
			if not item.record then
				local index, points = item.variant, item.points
				button = tile("Variant" .. item.category .. "_" .. index, points)
				button:SetAttribute("Variant", index)
				button:SetAttribute("Category", item.category)
				table.insert(variants, button)
				bindButton(button, function()
					local ok = applyBuiltin(item.category, index)
					updateSelection()
					return ok
				end, nil, rowScope, true, true)
			else
				local record = item.record
				button = tile("Saved" .. record.id, record.points)
				rows[record.id] = button
				bindButton(button, function()
					local ok = apply(record.points)
					if ok then
						selectedId = record.id
						lastSource = nil
					end
					updateSelection()
					return ok
				end, nil, rowScope, true, true)
			end
			local title = if item.record
				then item.record.name
				else Builtins.builtins[item.category].name .. " " .. tostring(item.variant)
			registry.tag(button, "Color.Gradient:" .. itemId)
			if itemHidden then
				button.BackgroundTransparency = math.min(1, button.BackgroundTransparency + 0.45)
				for _, object in button:GetDescendants() do
					if object:IsA("ImageLabel") then
						object.ImageTransparency = math.min(1, object.ImageTransparency + 0.45)
					elseif object:IsA("GuiObject") then
						object.BackgroundTransparency = math.min(1, object.BackgroundTransparency + 0.45)
					end
				end
				Hatch.mount(button:FindFirstChild("Preview") :: Frame, rowScope)
			end
			require(script.Parent.Tooltip).gestures(button, "Shelf", title, rowScope)
			tileIds[button] = itemId
			button:SetAttribute("PresetId", itemId)
			local ownedButton = button
			rowScope:track(button.InputBegan:Connect(function(event)
				dragPress(ownedButton, event)
			end))
		end
		tabs.Visible, list.Visible, footer.Visible = expanded, expanded, expanded
		showHidden.Visible = expanded and hiddenCount > 0
		header.Visible = expanded and (category == "mine" or hiddenCount > 0)
		saveButton.Visible = expanded and category == "mine"
		mineEmpty.Visible = saveButton.Visible and visibleCount == 0
		mineEmpty.Text = if hiddenCount > 0
			then "All gradients here are hidden. Press + to save the current one."
			else "No saved gradients yet. Press + to save the current one."
		mineCount.Text = if category == "mine" then "Mine " .. visibleCount else ""
		hiddenCountText.Text = hiddenCount .. " hidden"
		layout()
		footerState()
		updateSelection()
	end
	selectCategory = function(value: number | string): boolean
		local selectedKey = categoryKey(value)
		if not selectedKey or busy or not settleName() then
			return false
		end
		generation += 1
		revealing = false
		category = selectedKey
		if selectedKey == "mine" then
			refresh()
		end
		rebuild(true)
		styleTabs()
		return true
	end
	local tabMarker = Gui.frame(tabs, {
		Name = "TabInsertion",
		Size = UDim2.new(0, 3, 1, 0),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		Visible = false,
		Interactable = false,
		ZIndex = 20,
	})
	local tabDrag: any = nil
	local function sameContext(state: any): boolean
		local s = getSession()
		return shown()
			and s ~= nil
			and Draft.owner(s) == state.owner
			and s.epoch == state.epoch
			and (state.library or s.revision == state.revision)
			and generation == state.generation
	end
	cancelName = function()
		local state = rename
		rename = nil
		if state then
			state.scope:destroy()
		end
	end
	settleName = function(): boolean
		local state = rename
		if not state then
			return true
		end
		if state.saving then
			return false
		end
		if not sameContext(state) then
			cancelName()
			return false
		end
		local text = state.field.Text
		if not utf8.len(text) then
			message.Text = "Enter a valid tab name"
			return false
		end
		if #text > 24 then
			local length = 24
			while length > 0 and not utf8.len(string.sub(text, 1, length)) do
				length -= 1
			end
			text = string.sub(text, 1, length)
		end
		local after = Read.copy(state.layout)
		after.categoryNames = after.categoryNames or {}
		after.categoryNames[state.key] = if text == "" then nil else text
		state.saving = true
		local ok = saveLayout(after, state.layout, true)
		state.saving = false
		if rename == state and ok then
			cancelName()
		end
		local port = layoutPort
		local renamedTab: string = state.key
		local beforeName = (state.layout.categoryNames or {})[renamedTab]
		local afterName = after.categoryNames[renamedTab]
		if ok and port and port.record and beforeName ~= afterName then
			local function replay(expected: string?, restored: string?): boolean
				local fresh = if port.refresh then port.refresh() else port.read()
				if not fresh or (fresh.categoryNames or {})[renamedTab] ~= expected then
					return false
				end
				local nextLayout = Read.copy(fresh)
				nextLayout.categoryNames = nextLayout.categoryNames or {}
				nextLayout.categoryNames[renamedTab] = restored
				local changed = saveLayout(nextLayout, fresh, true)
				return changed
			end
			port.record("Rename gradient category", function()
				return replay(afterName, beforeName)
			end, function()
				return replay(beforeName, afterName)
			end)
		end
		return ok
	end
	local function beginTabRename(tabKey: string): boolean
		if busy or not shown() or not categoryKey(tabKey) or input.active or not settleName() then
			return false
		end
		local s = getSession()
		if not s then
			return false
		end
		local epoch = generation
		local prefs = currentLayout()
		if not prefs or not shown() or epoch ~= generation or s ~= getSession() then
			return false
		end
		local button: TextButton? = nil
		for _, candidate in categories do
			if candidate:GetAttribute("TabKey") == tabKey then
				button = candidate
			end
		end
		if not button then
			return false
		end
		local owned = Scope.new()
		local field = Gui.textbox(button, {
			Name = "RenameCategory",
			Size = UDim2.fromScale(1, 1),
			TextSize = 10,
			Text = button.Text,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = button.ZIndex + 4,
		})
		owned:own(field)
		rename = {
			library = true,
			key = tabKey,
			field = field,
			scope = owned,
			owner = Draft.owner(s),
			epoch = s.epoch,
			revision = s.revision,
			generation = generation,
			layout = prefs,
			saving = false,
		}
		owned:track(field.InputBegan:Connect(function(event)
			nameKey(event)
		end))
		owned:track(field.FocusLost:Connect(function(_, cause)
			if cause and cause.UserInputType == Enum.UserInputType.Keyboard and nameKey(cause) then
				return
			end
			settleName()
		end))
		field:CaptureFocus()
		return true
	end
	cancelTabs = function()
		if tabDrag then
			input:finish(true)
		end
		tabDrag = nil
		tabMarker.Visible = false
	end
	key = function(name: string): boolean
		if dialog.owns(root) then
			return dialog.key(name)
		end
		if name == "Escape" and tabDrag then
			cancelTabs()
			return true
		end
		if not rename then
			return false
		end
		if name == "Escape" then
			cancelName()
			return true
		end
		if name == "Return" or name == "KeypadEnter" then
			settleName()
			return true
		end
		return false
	end
	nameKey = function(event: InputObject): boolean
		if consumedKeys[event] then
			return true
		end
		if event.UserInputType ~= Enum.UserInputType.Keyboard then
			return false
		end
		if key(event.KeyCode.Name) then
			consumedKeys[event] = true
			return true
		end
		return false
	end
	local function outside(event: InputObject): boolean
		if dialog.owns(root) then
			return dialog.route(event)
		end
		if
			rename
			and Input.isPress(event.UserInputType)
			and not input:inside(rename.field)
			and not settleName()
		then
			input:blockPress(event)
			return true
		end
		return false
	end
	local renameTask: thread? = nil
	local queuedTab: TextButton? = nil
	cancelRenameTask = function()
		if renameTask then
			pcall(task.cancel, renameTask)
			renameTask = nil
		end
		queuedTab = nil
	end
	local function tabRight(button: TextButton): boolean
		if
			busy
			or not shown()
			or input.active
			or input:modalBlocked(button)
			or input.blockedButton ~= nil
			or (rename and input:inside(rename.field))
			or not settleName()
		then
			return false
		end
		if queuedTab == button and renameTask then
			return true
		end
		cancelRenameTask()
		local epoch, session = generation, getSession()
		local sessionEpoch = if session then session.epoch else 0
		queuedTab = button
		renameTask = task.defer(function()
			game:GetService("RunService").Heartbeat:Wait()
			renameTask, queuedTab = nil, nil
			if
				not shown()
				or generation ~= epoch
				or session ~= getSession()
				or not button.Parent
				or (session and session.epoch ~= sessionEpoch)
			then
				return
			end
			beginTabRename(button:GetAttribute("TabKey") :: string)
		end)
		return true
	end
	scope:addCleanup(cancelRenameTask)
	scope:track(input.widget.WindowFocusReleased:Connect(cancelRenameTask))
	local function tabPress(button: TextButton, event: InputObject)
		local renameGesture = input:matches("renameCategory", event, nil, button)
		local moveGesture = input:matches("moveCategory", event, "drag", button)
		if renameGesture then
			tabRight(button)
			return
		end
		if
			not moveGesture
			or busy
			or not shown()
			or input.active
			or input:isBlocked(event, button)
			or not settleName()
		then
			return
		end
		local tabKey = button:GetAttribute("TabKey") :: string
		if not settle() or not input:claimPress(event) then
			return
		end
		local s = getSession()
		if not s then
			return
		end
		local start = input:position(tabs)
		input:begin(event, tabs, function(_, delta)
			local state = tabDrag
			if not state or not sameContext(state) then
				input:finish(true)
				return
			end
			state.moved = state.moved or delta.Magnitude > 4
			local point = input:position(tabs)
			state.slot = math.clamp(
				math.floor(point.X / math.max(1, PanelScale.logicalSize(tabs).X / 6) + 0.5) + 1,
				1,
				7
			)
			tabMarker.Position = UDim2.new((state.slot - 1) / 6, -1, 0, 0)
			tabMarker.Visible = state.moved and input:inside(tabs)
		end, function(cancel)
			local state = tabDrag
			tabDrag = nil
			tabMarker.Visible = false
			if cancel or not state or not state.moved or not input:inside(tabs) or not sameContext(state) then
				return
			end
			local visible = {}
			for _, id in state.layout.categoryOrder or PresetLayout.tabs do
				if categoryKey(id) then
					table.insert(visible, id)
				end
			end
			local from = table.find(visible, state.key)
			if not from then
				return
			end
			local destination = state.slot
			if destination > from then
				destination -= 1
			end
			table.remove(visible, from)
			local onto = visible[destination]
			local after = Read.copy(state.layout)
			local index = table.find(after.categoryOrder, state.key)
			if index then
				table.remove(after.categoryOrder, index)
			end
			local targetIndex = if onto
				then table.find(after.categoryOrder, onto)
				else #after.categoryOrder + 1
			table.insert(after.categoryOrder, targetIndex or #after.categoryOrder + 1, state.key)
			saveLayout(after, state.layout, true)
		end, true)
		tabDrag = {
			key = tabKey,
			layout = Read.copy(layoutPrefs),
			owner = Draft.owner(s),
			epoch = s.epoch,
			revision = s.revision,
			generation = generation,
			start = start,
			moved = false,
			slot = 1,
		}
	end
	scope:addCleanup(cancelName)
	scope:addCleanup(cancelTabs)
	local categoryHints: { [string]: string } = {
		Fire = "Fire — Warm fire, spark and explosion gradients.",
		Water = "Water — Cool water, ice and splash gradients.",
		Smoke = "Smoke — Soft smoke, dust and cloud gradients.",
		Magic = "Magic — Bright glowing spell and energy gradients.",
		Gray = "Gray — Neutral black-to-white gradients for tinting.",
		Mine = "Mine — Gradients you saved yourself.",
	}
	for i, name in { "Fire", "Water", "Smoke", "Magic", "Gray", "Mine" } do
		local index = if i == 6 then 0 else i
		local button = Gui.button(tabs, name, {
			Name = name,
			Position = UDim2.fromScale((i - 1) / 6, 0),
			Size = UDim2.new(1 / 6, -3, 1, 0),
			TextSize = 10,
			TextTruncate = Enum.TextTruncate.AtEnd,
		})
		button:SetAttribute("Category", index)
		button:SetAttribute("PFXLongHintDelay", true)
		require(script.Parent.ButtonFeedback).attach(button, scope).presetHover()
		button:SetAttribute("TabKey", PresetLayout.tabs[i])
		local stroke = Gui.stroke(button, Gui.tint("accent", Gui.colors.accent, nil, true))
		stroke.Name, stroke.Enabled = "DropTarget", false
		categories[name] = button
		if hint then
			hint(button, categoryHints[name] or name, scope)
		end
		bindButton(button, function()
			return selectCategory(PresetLayout.tabs[i])
		end, nil, nil, false)
		registry.control(
			button,
			scope,
			"Color.Category." .. PresetLayout.tabs[i],
			button.Text,
			"Color",
			nil,
			actions[button].invoke
		)
		scope:track(button.InputBegan:Connect(function(event)
			tabPress(button, event)
		end))
	end
	scope:track(list:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	scope:track(root.Destroying:Connect(function()
		generation += 1
		rowScope:destroy()
	end))
	local function toggleExpanded(): boolean
		if not alive() or not input.widget.Enabled then
			return false
		end
		local available, current = Read.get(pluginInstance, Shelf.expandedKey)
		local desired = not expanded
		local persisted = false
		if available and (current == nil or type(current) == "boolean") then
			local wrote = pcall(pluginInstance.SetSetting, pluginInstance, Shelf.expandedKey, desired)
			if wrote then
				local confirmed, value = Read.get(pluginInstance, Shelf.expandedKey)
				persisted = confirmed and value == desired
			end
		end
		close()
		expanded, revealing = desired, false
		rebuild()
		if not persisted then
			status(false, "Shelf view changed for this session; settings could not be saved.")
		end
		return true
	end
	bindButton(toggleButton, toggleExpanded, nil, nil, false)
	registry.control(
		toggleButton,
		scope,
		"Color.Shelf.Expand",
		"Presets",
		"Color",
		nil,
		actions[toggleButton].invoke
	)
	rebuild()
	styleTabs()
	layoutTabs()
	return {
		root = root,
		toggleButton = toggleButton,
		toggleExpanded = toggleExpanded,
		isExpanded = function()
			return expanded
		end,
		footer = footer,
		trashButton = trashButton,
		restoreButton = restoreButton,
		removeGradient = removeGradient,
		restoreBuiltins = restoreBuiltins,
		canRestore = function(): boolean
			return not busy
				and alive()
				and input.widget.Enabled
				and next(restorable(if layoutPort then layoutPort.read() else layoutPrefs)) ~= nil
		end,
		resetPrompt = dialog.shield,
		resetYes = dialog.accept,
		resetNo = dialog.cancel,
		confirmReset = confirmReset,
		undoShelf = undoShelf,
		categories = categories,
		variants = variants,
		rows = rows,
		list = list,
		actions = actions,
		selectCategory = selectCategory,
		applyBuiltin = applyBuiltin,
		saveCurrent = saveCurrent,
		hide = hide,
		restoreHidden = restoreHidden,
		reorder = reorder,
		moveToTab = moveToTab,
		dragPress = dragPress,
		showHidden = showHidden,
		header = header,
		hiddenChip = showHidden,
		undoButton = undoButton,
		undoHidden = undoHidden,
		toggleHidden = toggleHidden,
		pulse = pulse,
		history = journal,
		key = key,
		nameKey = nameKey,
		outside = outside,
		tabPress = tabPress,
		tabRight = tabRight,
		tabMarker = tabMarker,
		beginTabRename = beginTabRename,
		commitTabRename = settleName,
		getTabRenameField = function()
			return if rename then rename.field else nil
		end,
		close = close,
		render = updateSelection,
		getRecords = function()
			return records
		end,
		getCategory = function()
			return categoryIndex(category)
		end,
		getCategoryKey = function()
			return category
		end,
		getGeneration = function()
			return generation
		end,
		getSaveButton = function()
			return saveButton
		end,
		refresh = function()
			if refresh() then
				rebuild()
			end
		end,
		typing = function()
			return rename ~= nil
		end,
	}
end
return Shelf
