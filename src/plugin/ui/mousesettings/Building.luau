--!strict
-- Creates the page when it is first opened.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Gestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Gui = require(script.Parent.Parent.Gui)
local Cards = require(script.Parent.Parent.SettingsCards)
local Icons = require(script.Parent.Parent.Icons)
local Confirm = require(script.Parent.Parent.ConfirmDialog)
local T = require(script.Parent.Parent.DesignTokens).colors
local RowFlow = require(script.Parent.Parent.RowFlow)
local PanelScale = require(script.Parent.Parent.PanelScale)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Building = {}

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

-- The first lines of the page.
local function addIntro(mouse: Context.Context)
	local intro = Gui.label(mouse.page, {
		Name = "MouseIntro",
		Text = "Click a gesture to record a new one. Pick a key for “hold” actions.",
		TextSize = 11,
		TextColor3 = Gui.colors.muted,
		TextWrapped = true,
		Size = UDim2.new(1, -6, 0, 32),
		ZIndex = 92,
	})
	mouse.add(intro, 32)
end

-- The number of conflicts. It ends where the diagnostics below it end.
local function addCounter(mouse: Context.Context)
	local scope = mouse.scope
	local diagnostics = mouse.diagnostics

	mouse.counter = Gui.label(mouse.page, {
		Name = "ConflictCounter",
		Text = "0 conflicts",
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.new(1, -6, 0, 16),
		ZIndex = 93,
	})
	local label = mouse.counter :: TextLabel

	local gutter = Instance.new("UIPadding")
	gutter.Parent = label

	local function alignCounter()
		local footerWidth = PanelScale.logicalSize(diagnostics, label).X
		local inkWidth = diagnostics.TextBounds.X / PanelScale.scaleOf(label)
		local footerRight = PanelScale.logicalPosition(diagnostics, label).X + (footerWidth + inkWidth) / 2
		local inset = PanelScale.logicalSize(label).X - footerRight
		gutter.PaddingRight = UDim.new(0, math.max(0, math.round(inset)))
	end

	scope:track(label:GetPropertyChangedSignal("AbsoluteSize"):Connect(alignCounter))
	scope:track(diagnostics:GetPropertyChangedSignal("TextBounds"):Connect(alignCounter))
	scope:track(label:GetPropertyChangedSignal("AbsolutePosition"):Connect(alignCounter))
	scope:track(diagnostics:GetPropertyChangedSignal("AbsolutePosition"):Connect(alignCounter))
	scope:track(diagnostics:GetPropertyChangedSignal("AbsoluteSize"):Connect(alignCounter))
	alignCounter()

	mouse.add(mouse.counter :: TextLabel, 16)
end

-- Lets Quick Favorites run the choices of a row.
local function registerRow(
	mouse: Context.Context,
	spec: Gestures.Spec,
	row: Frame,
	back: TextButton,
	v: Context.RowView
)
	local scope = mouse.scope
	local choose = mouse.choose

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
			return Gestures.value(spec.id, mouse.prefs.mouse)
		end)
	end

	if v.gesture then
		Registry.control(v.gesture, scope, groupId .. ".Record", spec.title, "Mouse", nil, function()
			return mouse.beginRecording(spec.id)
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
end

-- The buttons of a “hold” action, or the button that records a gesture.
local function addChoices(mouse: Context.Context, spec: Gestures.Spec, control: Frame, v: Context.RowView)
	local scope = mouse.scope

	if spec.kind == "modifier" then
		local options = Gestures.options(spec)
		local x = 0

		for _, value in options do
			local width = math.max(38, Helpers.textWidth(value, 12, Enum.Font.Gotham) + 12)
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
				mouse.choose(spec.id, value)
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
			mouse.beginRecording(spec.id)
		end))
	end
end

-- One action that the user can change.
local function addRow(mouse: Context.Context, spec: Gestures.Spec)
	local scope = mouse.scope
	local choose = mouse.choose

	local row = Cards.new(mouse.page, "Gesture" .. spec.id, 40)
	local number = mouse.numberRow(row, spec)
	row.BackgroundTransparency = 1
	local fill = Gui.frame(row, {
		Name = "CardBackground",
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundColor3 = Gui.tint("cardBg", T.cardBg),
		ZIndex = 92,
	})
	Gui.corner(fill, 6)

	mouse.add(row, 40)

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

	mouse.hint(back, "Back to " .. spec.factory)

	local control = Gui.frame(row, {
		Name = "Control",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -8, 0, 7),
		Size = UDim2.fromOffset(0, 26),
		BackgroundTransparency = 1,
		ZIndex = 93,
	})

	local v: Context.RowView = {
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

	mouse.views[spec.id] = v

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

	addChoices(mouse, spec, control, v)

	registerRow(mouse, spec, row, back, v)

	mouse.examples.register("Mouse_" .. spec.id, row, false)
	scope:track(back.Activated:Connect(function()
		choose(spec.id, spec.factory)
	end))
end

-- The button that restores the factory gestures.
local function addReset(mouse: Context.Context)
	local scope = mouse.scope
	local input = mouse.input

	local resetButton = Gui.button(
		mouse.page,
		"Reset all mouse settings",
		{ Name = "ResetMouse", Size = UDim2.new(1, -6, 0, 34), TextSize = 12, ZIndex = 92 }
	)
	mouse.reset = resetButton

	mouse.add(resetButton, 34)

	mouse.requestReset = function(anchor: TextButton?)
		if not input or not Gestures.changed(mouse.prefs.mouse) then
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
					mouse.clearWarnings()
					mouse.invoke("ResetMouse")
					mouse.render()
					mouse.redraw()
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
			return mouse.requestReset()
		end
	)

	scope:track(resetButton.Activated:Connect(function()
		mouse.requestReset()
	end))
end

-- One action that cannot be changed.
local function addBuiltinRow(mouse: Context.Context, spec: Gestures.Spec, list: Frame, y: number): Frame
	local row = Gui.frame(list, {
		Name = "Builtin" .. spec.id,
		Position = UDim2.fromOffset(0, y),
		Size = UDim2.new(1, 0, 0, 22),
		BackgroundTransparency = 1,
		ZIndex = 92,
	})
	table.insert(mouse.builtinFlow, { root = row :: GuiObject, heading = false })
	mouse.numberRow(row, spec)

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

	mouse.examples.register("Mouse_" .. spec.id, row, false)
	local example = row:FindFirstChild("Example") :: GuiObject?
	if example then
		example.Position = UDim2.new(1, -8, 0.5, 0)
		example.Size = UDim2.fromOffset(28, 20)
	end

	return row
end

-- The folded list of actions that cannot be changed.
local function addBuiltins(mouse: Context.Context)
	local scope = mouse.scope

	local builtinCount = 0

	for _, spec in Gestures.rows do
		if spec.kind == "builtin" then
			builtinCount += 1
		end
	end

	local section = Gui.frame(mouse.page, {
		Name = "BuiltinSection",
		Size = UDim2.new(1, -6, 0, 28),
		BackgroundTransparency = 1,
		ZIndex = 92,
	})
	mouse.add(section, 28)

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
		table.insert(mouse.builtinFlow, { root = heading :: GuiObject, heading = true })

		y += 20

		for _, spec in Gestures.rows do
			if spec.group ~= group or spec.kind ~= "builtin" then
				continue
			end

			builtinRows[spec.id] = addBuiltinRow(mouse, spec, list, y)

			y += 22
		end
	end

	list.Size = UDim2.new(1, 0, 0, y)
	mouse.builtin = {
		section = section,
		toggle = toggle,
		caption = caption,
		list = list,
		rows = builtinRows,
		expanded = false,
		count = builtinCount,
		height = y,
	}

	mouse.setBuiltinExpanded = function(value: boolean): boolean
		mouse.builtin.expanded = value
		list.Visible = value
		right.Visible = not value
		down.Visible = value
		section:SetAttribute("MouseExtraHeight", if value then mouse.builtin.height + 8 else 0)
		mouse.redraw()

		return true
	end

	Registry.control(toggle, scope, "Mouse.Builtins", caption.Text, "Mouse", nil, function()
		return mouse.setBuiltinExpanded(not mouse.builtin.expanded)
	end)

	scope:track(toggle.Activated:Connect(function()
		mouse.setBuiltinExpanded(not mouse.builtin.expanded)
	end))
end

-- Creates ensure.
function Building.create(mouse: Context.Context)
	local function ensure()
		if mouse.mounted then
			return
		end

		mouse.mounted = true

		addIntro(mouse)

		addCounter(mouse)

		addRow(mouse, Gestures.byId.resetValue)

		for groupIndex, group in Gestures.groups do
			local heading = Gui.label(mouse.page, {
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

			mouse.add(heading, headingHeight)

			for _, spec in Gestures.rows do
				if spec.id ~= "resetValue" and spec.group == group and spec.kind ~= "builtin" then
					addRow(mouse, spec)
				end
			end
		end

		addReset(mouse)

		addBuiltins(mouse)

		mouse.render()
	end
	mouse.ensure = ensure
end

return Building
