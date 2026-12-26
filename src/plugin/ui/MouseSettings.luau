--!strict
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Gestures = require(script.Parent.Parent.editor.MouseGestures)
local Help = require(script.Parent.HelpContent)
local Gui = require(script.Parent.Gui)
local Cards = require(script.Parent.SettingsCards)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Recorder = require(script.Parent.MouseRecorder)
local Confirm = require(script.Parent.ConfirmDialog)
local ConflictView = require(script.Parent.BindingConflictView)
local T = require(script.Parent.DesignTokens).colors
local TextService = game:GetService("TextService")
local RowFlow = require(script.Parent.RowFlow)
local PanelScale = require(script.Parent.PanelScale)
local Mouse = {}
local builtinLabels: { [string]: string } = {
	selectKey = "Click or drag · key",
	selectBox = "Drag · empty graph",
	shapeDrag = "Drag · handle",
	zoom = "Wheel · graph",
	preset = "Click · preset",
	moveStop = "Drag · stop",
	shelfApply = "Click · gradient preset",
	shelfOrder = "Drag · gradient preset",
	savedColor = "Click or drag · saved color",
	chooseHue = "Click or drag · color picker",
	cancelPicker = "Right-click · outside the color picker",
	groupFields = "Right-click · group row",
	groupPick = "Click · group row",
	chance = "Drag · chance bar",
	zoomTexture = "Wheel · texture preview",
	galleryPick = "Click · gallery tile",
	regular = "Wheel · number",
	scrub = "Drag · number",
	selectDigits = "Double-click · number",
	openNew = "Click · New",
	radial = "Right-hold and drag · New",
	resizePopup = "Drag · popup edge",
	movePopup = "Drag · popup title",
	scale = "Ctrl + wheel · Settings",
	scaleReset = "Ctrl + right-click · Settings",
	resizeRail = "Ctrl + drag · left column edge",
	panelScale = "Ctrl + wheel · empty panel space",
	panelScaleReset = "Ctrl + middle-click · panel",
}

local where: { [string]: string } = {
	Key = "on a key",
	Handle = "on a handle",
	CurveLine = "on the curve line",
	EmptyGraph = "on empty graph space",
	Preset = "on a preset",
	EmptyPresetRow = "on empty preset space",
	Ramp = "on the gradient",
	Stop = "on a stop",
	Shelf = "on a gradient preset",
	SavedColors = "on a saved color",
	PaletteTrash = "on the palette trash",
	CategoryTab = "on a category tab",
	Picker = "in the color picker",
	OutsidePicker = "outside the color picker",
	Emit = "on Emit",
	Solo = "on Solo",
	GroupRow = "on a group row",
	ChanceBar = "on the chance bar",
	TexturePreview = "on the texture preview",
	IdField = "on the texture ID",
	GalleryTile = "on a gallery tile",
	RecentTile = "on a Recent texture",
	NumberField = "on a number",
	NumberCaption = "on a number caption",
	Settings = "in Settings",
	New = "on New",
	PopupEdge = "on a popup edge",
	PopupHeader = "on a popup title",
	RailEdge = "on the left column edge",
	Snap = "on Snap",
	Panel = "on empty panel space",
}
local heldWhere: { [string]: string } = {
	quickAdd = "on any button",
	moveItem = "drag up or down",
	selectNear = "on the Select button",
	selectAll = "on the Select button",
	axis = "hold while dragging a key",
	level = "hold while dragging a key",
	preserve = "hold while clicking a preset",
	copy = "hold while dragging a stop",
	small = "hold while scrolling a number",
	big = "hold while scrolling a number",
	multiKey = "hold while clicking keys",
	toggleKey = "hold while clicking a key",
	colorMulti = "hold while clicking stops",
	lastStop = "hold while double-clicking the gradient",
	rangeSide = "hold while scrolling a range",
	coarseDrag = "hold while dragging a number",
}
local function textWidth(text: string, size: number, font: Enum.Font): number
	return math.ceil(TextService:GetTextSize(text, size, font, Vector2.new(4096, 40)).X)
end
function Mouse.new(
	page: ScrollingFrame,
	scope: Scope.Scope,
	prefs: any,
	add: (GuiObject, number) -> (),
	invoke: (string, any?) -> boolean,
	examples: any,
	hint: (GuiObject, string) -> (),
	redraw: () -> (),
	input: Input.Input?,
	diagnostics: TextButton
)
	local views: { [string]: any } = {}
	local requestReset: (TextButton?) -> boolean = function(_anchor: TextButton?)
		return false
	end
	local builtin: any = nil
	local builtinFlow: { { root: GuiObject, heading: boolean } } = {}
	local setBuiltinExpanded: (boolean) -> boolean = function()
		return false
	end
	local mounted = false
	local rowCount = 0
	local helpRows: { [string]: GuiObject } = {}
	local helpKeys: { [string]: string } = {}
	local function updateHelp(id: string)
		local spec = Gestures.byId[id]
		local key = Help.bindingKey("Mouse", id, prefs.mouse, prefs.shortcuts)
		if id == "openNew" or id == "radial" then
			key ..= ":" .. (prefs.newLeftMenu or "List") .. ":" .. (prefs.newRightMenu or "Ring")
		end
		if helpKeys[id] ~= key then
			local model = Help.card(
				"Mouse",
				id,
				prefs.mouse,
				prefs.shortcuts,
				{ left = prefs.newLeftMenu, right = prefs.newRightMenu }
			) or Help.fromText(spec.hint, spec.title)
			Help.apply(helpRows[id], model)
			helpKeys[id] = key
		end
	end
	local function numberRow(row: GuiObject, spec: Gestures.Spec): TextLabel
		rowCount += 1
		local number = Gui.label(row, {
			Name = "RowNumber",
			Text = tostring(rowCount),
			Position = UDim2.fromOffset(6, 0),
			Size = UDim2.new(0, 14, 1, 0),
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = Gui.colors.muted,
			ZIndex = 94,
		})
		helpRows[spec.id] = row
		updateHelp(spec.id)
		number.TextSize = 10
		hint(row, row:GetAttribute("Hint") :: string)
		scope:track(row.MouseEnter:Connect(function()
			Gui.paint(number, "TextColor3", Gui.colors.accent)
		end))
		scope:track(row.MouseLeave:Connect(function()
			Gui.paint(number, "TextColor3", Gui.colors.muted)
		end))
		return number
	end
	local recorder: Recorder.Controller? = nil
	local recordFrame: Frame? = nil
	local recordingRow: any = nil
	local beginRecording: (string) -> boolean = function()
		return false
	end
	local reset: TextButton? = nil
	local render = function() end
	local counter: TextLabel? = nil
	local resolve: (string, string) -> boolean
	local function clearWarnings()
		for _, v in views do
			if v.conflict then
				v.conflict.clear()
			end
			v.pending, v.pendingBefore, v.pendingOther, v.pendingOtherBefore = nil, nil, nil, nil
			v.root:SetAttribute("MouseExtraHeight", 0)
		end
	end
	local function layoutConflict(v: any)
		if v.conflict then
			v.conflict.layout(v.headerHeight or 40)
		end
	end
	local function presentConflict(id: string, message: string, conflict: Gestures.Conflict?)
		local v = views[id]
		if not v then
			return
		end
		if not v.conflict then
			v.conflict = ConflictView.new(v.root, scope, 40, function(mode)
				return resolve(id, mode)
			end)
			v.warning, v.swap, v.turnOff, v.cancel =
				v.conflict.warning, v.conflict.swap, v.conflict.turnOff, v.conflict.cancel
		end
		v.conflict.show(
			message,
			if conflict and not conflict.builtin then conflict.title else nil,
			if conflict and conflict.replacement then Gestures.label(conflict.replacement) else nil,
			conflict ~= nil and conflict.swappable,
			conflict ~= nil and conflict.canTurnOff
		)
	end
	local function choose(id: string, value: string): boolean
		if recorder then
			recorder.stop()
		end
		local proposed = table.clone(prefs.mouse)
		local ok, problem, conflict = Gestures.change(proposed, id, value)
		clearWarnings()
		if not ok then
			local v = views[id]
			if v then
				v.pending = value
				v.pendingBefore = Gestures.value(id, prefs.mouse)
				v.pendingOther = if conflict then conflict.id else nil
				v.pendingOtherBefore = if conflict and not conflict.builtin
					then Gestures.value(conflict.id, prefs.mouse)
					else nil
				presentConflict(id, problem or "Pick another gesture.", conflict)
			end
			redraw()
			return false
		end
		local saved = invoke("MouseGesture", { id = id, value = value })
		if not saved then
			presentConflict(id, "Gesture save is unconfirmed; try again.", nil)
		end
		render()
		redraw()
		return saved
	end
	resolve = function(id: string, mode: string): boolean
		if mode == "Cancel" then
			clearWarnings()
			redraw()
			return true
		end
		local v = views[id]
		if not v or not v.pending then
			return false
		end
		local value = v.pending
		if mode ~= "Swap" and mode ~= "TurnOff" then
			return false
		end
		local conflict = Gestures.conflict(prefs.mouse, id, value)
		if conflict and conflict.builtin then
			return false
		end
		if
			not conflict
			or conflict.id ~= v.pendingOther
			or Gestures.value(id, prefs.mouse) ~= v.pendingBefore
			or Gestures.value(conflict.id, prefs.mouse) ~= v.pendingOtherBefore
		then
			choose(id, value)
			return false
		end
		if
			not conflict
			or (mode == "Swap" and not conflict.swappable)
			or (mode == "TurnOff" and not conflict.canTurnOff)
		then
			return false
		end
		if
			not invoke(
				if mode == "Swap" then "MouseGestureSwap" else "MouseGestureTurnOff",
				{ id = id, value = value }
			)
		then
			choose(id, value)
			return false
		end
		clearWarnings()
		render()
		redraw()
		return true
	end
	local function pill(button: TextButton, id: string, value: string): number
		for _, o in button:GetChildren() do
			if o:IsA("GuiObject") then
				o:Destroy()
			end
		end
		button.Text = if value == "Off" then "Off" else ""
		if value == "Off" then
			return 60
		end
		local g = assert(Gestures.parse(value))
		local factoryMove = id == "moveItem" and value == Gestures.byId.moveItem.factory
		local x = 9
		local mods: { [string]: boolean } = { Ctrl = g.ctrl, Shift = g.shift, Alt = g.alt }
		for _, text in { "Ctrl", "Shift", "Alt" } do
			if not mods[text] then
				continue
			end
			local w = if factoryMove then 29 else textWidth(text, 10, Enum.Font.RobotoMono) + 10
			local chip = Gui.label(button, {
				Name = text,
				Text = text,
				TextSize = 10,
				Font = Enum.Font.RobotoMono,
				TextXAlignment = Enum.TextXAlignment.Center,
				BackgroundColor3 = Gui.tint("insetField", T.insetField),
				BackgroundTransparency = 0,
				Position = UDim2.fromOffset(x, 4.5),
				Size = UDim2.fromOffset(w, 17),
				ZIndex = 94,
			})
			Gui.corner(chip, 3)
			Gui.stroke(chip, Gui.tint("chipStroke", T.chipStroke))
			x += w + 5
			local plusWidth = textWidth("+", 11, Enum.Font.Gotham)
			Gui.label(button, {
				Name = "Plus",
				Text = "+",
				TextSize = 11,
				Position = UDim2.fromOffset(x, 0),
				Size = UDim2.fromOffset(plusWidth, 26),
				ZIndex = 94,
			})
			x += plusWidth + 5
		end
		local mouse = Icons.mount(button, "Mouse" .. g.button, Gui.colors.text, 16)
		mouse.Position = UDim2.fromOffset(x + 8, 13)
		x += 21
		local w = textWidth(g.action, 11, Enum.Font.Gotham)
		Gui.label(button, {
			Name = "Action",
			Text = g.action,
			TextSize = 11,
			Position = UDim2.fromOffset(x, 0),
			Size = UDim2.fromOffset(w, 26),
			ZIndex = 94,
		})
		-- Keep the approved drag control width with the verb at its measured width.
		return x + (if factoryMove then math.max(31, w + 8) else w + 9)
	end
	if input then
		recorder = Recorder.new(input, scope, function(id, value)
			choose(id, value)
		end, function()
			if recordFrame then
				recordFrame:Destroy()
				recordFrame = nil
			end
			if recordingRow then
				recordingRow.root:SetAttribute(
					"MouseExtraHeight",
					if recordingRow.warning and recordingRow.warning.Visible then 46 else 0
				)
				recordingRow = nil
			end
			redraw()
		end)
	end
	local function ensure()
		if mounted then
			return
		end
		mounted = true
		local intro = Gui.label(page, {
			Name = "MouseIntro",
			Text = "Click a gesture to record a new one. Pick a key for “hold” actions.",
			TextSize = 11,
			TextColor3 = Gui.colors.muted,
			TextWrapped = true,
			Size = UDim2.new(1, -6, 0, 32),
			ZIndex = 92,
		})
		add(intro, 32)
		counter = Gui.label(page, {
			Name = "ConflictCounter",
			Text = "0 conflicts",
			TextSize = 10,
			TextColor3 = Gui.colors.muted,
			TextXAlignment = Enum.TextXAlignment.Right,
			Size = UDim2.new(1, -6, 0, 16),
			ZIndex = 93,
		})
		local label = counter :: TextLabel
		local gutter = Instance.new("UIPadding")
		gutter.Parent = label
		local function alignCounter()
			local footerWidth = PanelScale.logicalSize(diagnostics, label).X
			local inkWidth = diagnostics.TextBounds.X / PanelScale.scaleOf(label)
			local footerRight = PanelScale.logicalPosition(diagnostics, label).X
				+ (footerWidth + inkWidth) / 2
			local inset = PanelScale.logicalSize(label).X - footerRight
			gutter.PaddingRight = UDim.new(0, math.max(0, math.round(inset)))
		end
		scope:track(label:GetPropertyChangedSignal("AbsoluteSize"):Connect(alignCounter))
		scope:track(diagnostics:GetPropertyChangedSignal("TextBounds"):Connect(alignCounter))
		scope:track(label:GetPropertyChangedSignal("AbsolutePosition"):Connect(alignCounter))
		scope:track(diagnostics:GetPropertyChangedSignal("AbsolutePosition"):Connect(alignCounter))
		scope:track(diagnostics:GetPropertyChangedSignal("AbsoluteSize"):Connect(alignCounter))
		alignCounter()
		add(counter :: TextLabel, 16)
		local function addRow(spec: Gestures.Spec)
			local row = Cards.new(page, "Gesture" .. spec.id, 40)
			local number = numberRow(row, spec)
			row.BackgroundTransparency = 1
			local fill = Gui.frame(row, {
				Name = "CardBackground",
				Size = UDim2.new(1, 0, 0, 40),
				BackgroundColor3 = Gui.tint("cardBg", T.cardBg),
				ZIndex = 92,
			})
			Gui.corner(fill, 6)
			add(row, 40)
			local title = Gui.label(row, {
				Name = "Action",
				Text = spec.title,
				Position = UDim2.fromOffset(30, 5),
				Size = UDim2.new(1, -220, 0, 16),
				TextSize = 12,
				ZIndex = 93,
			})
			local location = Gui.label(row, {
				Name = "Where",
				Text = heldWhere[spec.id] or where[spec.zoneId] or "on a number or caption",
				Position = UDim2.fromOffset(30, 21),
				Size = title.Size,
				TextSize = 10,
				TextColor3 = Gui.colors.dim,
				TextMinimum = 3,
				ZIndex = 93,
			})
			local stripe = Gui.frame(row, {
				Name = "Changed",
				Position = UDim2.fromOffset(0, 6),
				Size = UDim2.fromOffset(3, 28),
				BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
				Visible = false,
				ZIndex = 94,
			})
			local back = Gui.button(row, "", {
				Name = "ResetBinding",
				Size = UDim2.fromOffset(16, 26),
				BackgroundTransparency = 1,
				Visible = false,
				ZIndex = 94,
			})
			Icons.mount(back, "ResetBinding", Gui.colors.accent, 16)
			hint(back, "Back to " .. spec.factory)
			local control = Gui.frame(row, {
				Name = "Control",
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.new(1, -8, 0, 7),
				Size = UDim2.fromOffset(0, 26),
				BackgroundTransparency = 1,
				ZIndex = 93,
			})
			local v: any = {
				root = row,
				number = number,
				fill = fill,
				title = title,
				where = location,
				stripe = stripe,
				reset = back,
				control = control,
				buttons = {},
				strokes = {},
				value = "",
			}
			views[spec.id] = v
			if spec.kind == "gesture" and spec.allowOff then
				local off = Gui.button(row, "Off", {
					Name = "Off",
					Size = UDim2.fromOffset(38, 26),
					TextSize = 11,
					BackgroundColor3 = Gui.tint("segFill", T.segFill),
					ZIndex = 94,
				})
				v.off = off
				v.offStroke = Gui.stroke(off, Gui.tint("accent", Gui.colors.accent))
				scope:track(off.Activated:Connect(function()
					choose(spec.id, "Off")
				end))
			end
			if spec.kind == "modifier" then
				local options = Gestures.options(spec)
				local x = 0
				for _, value in options do
					local width = math.max(38, textWidth(value, 12, Enum.Font.Gotham) + 12)
					local b = Gui.button(control, value, {
						Name = value,
						TextSize = 11,
						Position = UDim2.fromOffset(x, 0),
						Size = UDim2.fromOffset(width, 26),
						BackgroundColor3 = Gui.tint("segFill", T.segFill),
						ZIndex = 94,
					})
					v.strokes[value] = Gui.stroke(b, Gui.tint("accent", Gui.colors.accent))
					v.buttons[value] = b
					scope:track(b.Activated:Connect(function()
						choose(spec.id, value)
					end))
					x += width + 2
				end
				control.Size = UDim2.fromOffset(x - 2, 26)
			else
				local button = Gui.button(control, "", {
					Name = "Gesture",
					Size = UDim2.fromScale(1, 1),
					BackgroundColor3 = Gui.tint("buttonFill", Gui.colors.button),
					ZIndex = 94,
				})
				Gui.corner(button, 6)
				Gui.stroke(button, Gui.tint("border", Gui.colors.border))
				v.gesture = button
				scope:track(button.Activated:Connect(function()
					beginRecording(spec.id)
				end))
			end
			local groupId = "Mouse." .. spec.id
			local opts: { Registry.Option } = {}
			for _, value in Gestures.options(spec) do
				if v.buttons[value] or (value == "Off" and v.off) then
					local option: Registry.Option = { value = value, title = value }
					table.insert(opts, option)
				end
			end
			local mapped = table.clone(v.buttons)
			if v.off then
				mapped.Off = v.off
			end
			if #opts > 0 then
				Registry.options(row, groupId, spec.title, "Mouse", mapped, opts, function(value)
					return choose(spec.id, value)
				end, function()
					return Gestures.value(spec.id, prefs.mouse)
				end)
			end
			if v.gesture then
				Registry.control(v.gesture, scope, groupId .. ".Record", spec.title, "Mouse", nil, function()
					return beginRecording(spec.id)
				end)
			end
			Registry.control(
				back,
				scope,
				groupId .. ".Reset",
				"Reset " .. spec.title,
				"Mouse",
				"ResetBinding",
				function()
					return choose(spec.id, spec.factory)
				end
			)
			examples.register("Mouse_" .. spec.id, row, false)
			scope:track(back.Activated:Connect(function()
				choose(spec.id, spec.factory)
			end))
		end
		addRow(Gestures.byId.resetValue)
		for groupIndex, group in Gestures.groups do
			local heading = Gui.label(page, {
				Name = "Group" .. group,
				Text = group,
				Font = Enum.Font.GothamBold,
				TextSize = 13,
				Size = UDim2.new(1, -6, 0, 25),
				ZIndex = 92,
			})
			local headingHeight = if groupIndex == 1 then 25 else 33
			heading.Size = UDim2.new(1, -6, 0, headingHeight)
			if groupIndex > 1 then
				local padding = Instance.new("UIPadding")
				padding.PaddingTop = UDim.new(0, 8)
				padding.Parent = heading
			end
			add(heading, headingHeight)
			for _, spec in Gestures.rows do
				if spec.id ~= "resetValue" and spec.group == group and spec.kind ~= "builtin" then
					addRow(spec)
				end
			end
		end
		local resetButton = Gui.button(
			page,
			"Reset all mouse settings",
			{ Name = "ResetMouse", Size = UDim2.new(1, -6, 0, 34), TextSize = 12, ZIndex = 92 }
		)
		reset = resetButton
		add(resetButton, 34)
		requestReset = function(anchor: TextButton?)
			if not input or not Gestures.changed(prefs.mouse) then
				return false
			end
			local target = anchor or resetButton
			return Confirm.get(input).show(
				target,
				"Reset mouse settings",
				"Restore all mouse settings to their factory values?",
				"Reset all",
				function(yes)
					if yes then
						clearWarnings()
						invoke("ResetMouse")
						render()
						redraw()
					end
					return true
				end,
				target
			)
		end
		Registry.control(
			resetButton,
			scope,
			"Mouse.ResetAll",
			resetButton.Text,
			"Mouse",
			"ResetBinding",
			function()
				return requestReset()
			end
		)
		scope:track(resetButton.Activated:Connect(function()
			requestReset()
		end))
		local builtinCount = 0
		for _, spec in Gestures.rows do
			if spec.kind == "builtin" then
				builtinCount += 1
			end
		end
		local section = Gui.frame(page, {
			Name = "BuiltinSection",
			Size = UDim2.new(1, -6, 0, 28),
			BackgroundTransparency = 1,
			ZIndex = 92,
		})
		add(section, 28)
		local toggle = Gui.button(
			section,
			"",
			{ Name = "BuiltinToggle", Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1, ZIndex = 93 }
		)
		Gui.corner(toggle, 6)
		Gui.stroke(toggle, Gui.tint("border", Gui.colors.border))
		local right = Icons.mount(toggle, "ChevronRight", Gui.colors.muted, 12)
		right.Position = UDim2.fromOffset(14, 14)
		local down = Icons.mount(toggle, "ChevronDown", Gui.colors.muted, 12)
		down.Position = right.Position
		down.Visible = false
		local caption = Gui.label(toggle, {
			Name = "Caption",
			Text = "Built in (can't be changed)",
			TextSize = 12,
			Position = UDim2.fromOffset(26, 0),
			Size = UDim2.new(1, -34, 1, 0),
			ZIndex = 94,
		})
		local list = Gui.frame(section, {
			Name = "BuiltinList",
			Position = UDim2.fromOffset(0, 36),
			Size = UDim2.fromScale(1, 0),
			BackgroundTransparency = 1,
			Visible = false,
			ZIndex = 92,
		})
		RowFlow.attach(list, 0)
		local y = 0
		local builtinRows: { [string]: Frame } = {}
		for _, group in Gestures.groups do
			local present = false
			for _, spec in Gestures.rows do
				if spec.group == group and spec.kind == "builtin" then
					present = true
					break
				end
			end
			if not present then
				continue
			end
			local heading = Gui.label(list, {
				Name = "Group" .. group,
				Text = group,
				Font = Enum.Font.GothamBold,
				TextSize = 11,
				TextColor3 = Gui.colors.dim,
				Position = UDim2.fromOffset(0, y),
				Size = UDim2.new(1, 0, 0, 20),
				ZIndex = 93,
			})
			table.insert(builtinFlow, { root = heading :: GuiObject, heading = true })
			y += 20
			for _, spec in Gestures.rows do
				if spec.group ~= group or spec.kind ~= "builtin" then
					continue
				end
				local row = Gui.frame(list, {
					Name = "Builtin" .. spec.id,
					Position = UDim2.fromOffset(0, y),
					Size = UDim2.new(1, 0, 0, 22),
					BackgroundTransparency = 1,
					ZIndex = 92,
				})
				builtinRows[spec.id] = row
				table.insert(builtinFlow, { root = row :: GuiObject, heading = false })
				numberRow(row, spec)
				Gui.label(row, {
					Name = "Action",
					Text = spec.title,
					TextSize = 11,
					TextColor3 = Gui.colors.muted,
					Position = UDim2.fromOffset(30, 0),
					Size = UDim2.new(0.5, -36, 1, 0),
					ZIndex = 93,
				})
				Gui.label(row, {
					Name = "Binding",
					Text = assert(builtinLabels[spec.id], "Missing built-in gesture description"),
					TextSize = 10.5,
					TextColor3 = Gui.colors.dim,
					TextXAlignment = Enum.TextXAlignment.Right,
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -42, 0, 0),
					Size = UDim2.new(0.5, -48, 1, 0),
					ZIndex = 93,
				})
				Gui.frame(row, {
					Name = "Divider",
					Position = UDim2.new(0, 0, 1, -1),
					Size = UDim2.new(1, 0, 0, 1),
					BackgroundColor3 = Gui.tint("divider", Gui.colors.border),
					ZIndex = 93,
				})
				examples.register("Mouse_" .. spec.id, row, false)
				local example = row:FindFirstChild("Example") :: GuiObject?
				if example then
					example.Position = UDim2.new(1, -8, 0.5, 0)
					example.Size = UDim2.fromOffset(28, 20)
				end
				y += 22
			end
		end
		list.Size = UDim2.new(1, 0, 0, y)
		builtin = {
			section = section,
			toggle = toggle,
			caption = caption,
			list = list,
			rows = builtinRows,
			expanded = false,
			count = builtinCount,
			height = y,
		}
		setBuiltinExpanded = function(value: boolean): boolean
			builtin.expanded = value
			list.Visible = value
			right.Visible = not value
			down.Visible = value
			section:SetAttribute("MouseExtraHeight", if value then builtin.height + 8 else 0)
			redraw()
			return true
		end
		Registry.control(toggle, scope, "Mouse.Builtins", caption.Text, "Mouse", nil, function()
			return setBuiltinExpanded(not builtin.expanded)
		end)
		scope:track(toggle.Activated:Connect(function()
			setBuiltinExpanded(not builtin.expanded)
		end))

		render()
	end
	render = function()
		if builtin then
			local y = 0
			for order, item in builtinFlow do
				local height = 20
				if not item.heading then
					local title = item.root:FindFirstChild("Action") :: TextLabel
					local binding = item.root:FindFirstChild("Binding") :: TextLabel
					height = math.max(
						22,
						Cards.fitText(title, nil, nil, true) + 4,
						Cards.fitText(binding, nil, nil, true) + 4
					)
				end
				item.root.LayoutOrder = order
				item.root.Size = UDim2.new(1, 0, 0, height)
				y += height
			end
			builtin.height = y
			builtin.list.Size = UDim2.new(1, 0, 0, y)
			builtin.section:SetAttribute("MouseExtraHeight", if builtin.expanded then y + 8 else 0)
		end
		for id in helpRows do
			updateHelp(id)
		end
		if counter then
			counter.Text = tostring(Gestures.conflictCount(prefs.mouse)) .. " conflicts"
		end
		for id, v in views do
			local spec = Gestures.byId[id]
			local value = Gestures.value(id, prefs.mouse)
			if v.gesture and v.value ~= value then
				v.control.Size = UDim2.fromOffset(pill(v.gesture, id, value), 26)
			end
			v.value = value
			for key, button in v.buttons do
				local selected = key == value
				Gui.paint(
					button,
					"BackgroundColor3",
					if selected then Gui.tint("selection", T.selFill) else Gui.tint("segFill", T.segFill)
				)
				v.strokes[key].Enabled = selected
			end
			local changed = value ~= spec.factory
			v.stripe.Visible, v.reset.Visible = changed, changed
			local width = v.control.Size.X.Offset
			local rowWidth = PanelScale.logicalSize(v.root).X
			local example = v.root:FindFirstChild("Example") :: GuiObject?
			local exampleWidth = if example then 28 else 0
			local offWidth = if v.off then 44 else 0
			local inline = math.max(1, rowWidth - 30 - 8 - width - exampleWidth - offWidth - 28)
			local titleInline = if id == "preserve" then inline + 6 else inline
			local factor = PanelScale.scaleOf(v.title)
			local twoLines = math.ceil(
				TextService:GetTextSize(
					"Ag\nAg",
					math.ceil(v.title.TextSize * factor),
					v.title.Font,
					Vector2.new(4096, 4096)
				).Y / factor
			) + 1
			local titleHeight = Cards.fitText(v.title, 16, titleInline)
			-- Move controls below the text when the location hint has no room
			-- alongside them. Measuring wide avoids guessing scaled line breaks.
			local hintWidth = TextService:GetTextSize(
				v.where.Text,
				math.ceil(v.where.TextSize * factor),
				v.where.Font,
				Vector2.new(4096, 4096)
			).X
			local stacked = titleHeight > twoLines or hintWidth > math.floor(inline * factor)
			local availableText = if stacked then math.max(1, rowWidth - 38 - exampleWidth - 22) else inline
			local availableTitle = if stacked then availableText else titleInline
			v.title.Size = UDim2.fromOffset(availableTitle, 16)
			titleHeight = math.min(twoLines, Cards.fitText(v.title, 16, availableTitle))
			v.title.Size = UDim2.fromOffset(availableTitle, titleHeight)
			v.title.TextTruncate = Enum.TextTruncate.AtEnd
			v.where.Size = UDim2.fromOffset(availableText, 14)
			local y = math.max(21, v.title.Position.Y.Offset + titleHeight + 3)
			v.where.Position = UDim2.fromOffset(30, y)
			local whereHeight = Cards.fitText(v.where, 14, availableText)
			local controlY = if stacked then y + whereHeight + 6 else 7
			v.control.Position = UDim2.new(1, -8, 0, controlY)
			if v.off then
				v.off.Position =
					UDim2.new(1, -8 - width - (if stacked then 0 else exampleWidth) - offWidth, 0, controlY)
				v.offStroke.Enabled = value == "Off"
			end
			if example then
				example.Position = UDim2.new(1, if stacked then -8 else -8 - width - 6, 0, 20)
			end
			v.reset.Position = UDim2.new(
				1,
				if stacked then -8 - exampleWidth - 22 else -8 - width - exampleWidth - offWidth - 22,
				0,
				7
			)
			v.headerHeight = math.max(40, y + whereHeight + 5, controlY + v.control.Size.Y.Offset + 7)
			v.fill.Size = UDim2.new(1, 0, 0, v.headerHeight)
			v.number.Size = UDim2.fromOffset(14, 40)
			v.root:SetAttribute("PFXBindingHeaderHeight", v.headerHeight)
			layoutConflict(v)
		end
		if reset then
			local changed = Gestures.changed(prefs.mouse)
			reset.Active = changed
			reset.BackgroundTransparency = if changed then 0 else 0.62
			reset.TextTransparency = if changed then 0 else 0.62
		end
	end
	beginRecording = function(id: string): boolean
		local active = recorder
		local spec, v = Gestures.byId[id], views[id]
		if not active or not spec or spec.kind ~= "gesture" or not v then
			return false
		end
		active.stop()
		clearWarnings()
		local area = Gui.frame(v.root, {
			Name = "RecordArea",
			Position = UDim2.fromOffset(0, (v.headerHeight or 40) + 6),
			Size = UDim2.new(1, 0, 0, 46),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			BackgroundTransparency = 0.92,
			Active = true,
			ZIndex = 93,
		})
		Gui.corner(area, 7)
		local stroke = Gui.stroke(area, Gui.tint("accent", Gui.colors.accent, nil, true))
		stroke.Thickness = 1.5
		local text = "Do the gesture here · Esc cancels"
		local width = textWidth(text, 11, Enum.Font.Gotham)
		local glyph = Icons.mount(area, "Mouse", Gui.colors.text, 16)
		glyph.Position = UDim2.new(0.5, -(width + 21) / 2 + 8, 0.5, 0)
		local label = Gui.label(area, {
			Name = "Instruction",
			Text = text,
			TextSize = 11,
			Position = UDim2.new(0.5, -(width + 21) / 2 + 21, 0, 0),
			Size = UDim2.fromOffset(width, 46),
			ZIndex = 94,
		})
		recordFrame, recordingRow = area, v
		active.start(id, v.root, area, label, spec.action)
		area.InputBegan:Connect(active.press)
		v.root:SetAttribute("MouseExtraHeight", 52)
		redraw()
		return true
	end
	return {
		ensure = ensure,
		builtins = function()
			return builtin
		end,
		setBuiltinExpanded = function(value: boolean)
			return setBuiltinExpanded(value)
		end,
		choose = choose,
		requestReset = function(anchor: TextButton?)
			ensure()
			return requestReset(anchor)
		end,
		swap = function(id: string)
			return resolve(id, "Swap")
		end,
		turnOtherOff = function(id: string)
			return resolve(id, "TurnOff")
		end,
		cancelConflict = function()
			clearWarnings()
			redraw()
		end,
		counter = function()
			return counter
		end,
		render = render,
		views = views,
		reset = function()
			return reset
		end,
		beginRecording = beginRecording,
		recording = function()
			return if recorder then recorder.current() else nil
		end,
		recordFrame = function()
			return recordFrame
		end,
		recordPress = function(event: InputObject)
			return recorder ~= nil and recorder.press(event)
		end,
		route = function(event: InputObject)
			return recorder ~= nil and recorder.route(event)
		end,
		key = function(name: string)
			return recorder ~= nil and recorder.key(name)
		end,
		close = function()
			if recorder then
				recorder.stop()
			end
			clearWarnings()
		end,
	}
end
return Mouse
