--!strict
local RunService = game:GetService("RunService")
local Gui = require(script.Parent.Gui)
local FieldOutline = require(script.Parent.FieldOutline)
local Icons = require(script.Parent.Icons)
local Input = require(script.Parent.InputAdapter)
local Scope = require(script.Parent.Scope)
local PanelScale = require(script.Parent.PanelScale)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Draft = require(script.Parent.TextDraft)
local Numeric = require(script.Parent.NumericControl)
local Geometry = require(script.Parent.TextureGeometry)
local Grid = require(script.Parent.TextureGrid)
local Tokens = require(script.Parent.DesignTokens)
local Theme = require(script.Parent.ThemeRegistry)
local Tooltip = require(script.Parent.Tooltip)
local Properties = require(script.Parent.Parent.studio.FlipbookProperties)

export type Record = (string, () -> boolean, () -> boolean, ((boolean) -> boolean)?) -> () -> boolean
type Ports = {
	ghost: (string, string, Vector2) -> TextButton,
	hint: ((TextButton, string) -> ())?,
	apply: (Properties.Patch) -> boolean,
	notice: (string) -> (),
	place: () -> (),
	source: () -> (Content?, boolean),
	record: Record?,
	smallParent: Frame?,
	quick: {
		poll: (string) -> (boolean, string?),
		open: () -> boolean,
		apply: (Properties.Patch) -> boolean,
		current: () -> string?,
		capture: () -> (Properties.State?, ((Properties.Patch) -> (boolean, string?))?),
	}?,
}

local View = {}
local layouts, modes = Enum.ParticleFlipbookLayout, Enum.ParticleFlipbookMode
local options = {
	{ layout = layouts.None, caption = "1×1", icon = "Grid1x1" },
	{ layout = layouts.Grid2x2, caption = "2×2", icon = "Grid2x2" },
	{ layout = layouts.Grid4x4, caption = "4×4", icon = "Grid4x4" },
	{ layout = layouts.Grid8x8, caption = "8×8", icon = "Grid8x8" },
}
local ladderSteps = { 1, 2, 5, 10 }
local wheelSteps = { base = 1, shift = 10, ctrl = 1 }
local function axisValue(value: number): number
	return math.clamp(math.round(value), 1, Properties.maximumAxis)
end

function View.new(canvas: Frame, scope: Scope.Scope, input: Input.Input, ports: Ports)
	local state = Properties.read(nil)
	local mode = modes.Loop
	local columns, rows, speed = 1, 1, Properties.speed(state.FlipbookFramerate)
	local showing, frame, phase = false, 0, 0
	local heartbeat: RBXScriptConnection? = nil
	local random = Random.new(324)
	local grid = Grid.new(canvas, scope)
	local window = Gui.frame(canvas, {
		Name = "FlipbookWindow",
		AnchorPoint = Vector2.new(0.5, 0.5),
		ClipsDescendants = true,
		BackgroundTransparency = 1,
		Interactable = false,
		Visible = false,
		ZIndex = 2,
	})
	local sheet = Instance.new("ImageLabel")
	sheet.Name, sheet.ZIndex, sheet.ScaleType = "Sheet", 2, Enum.ScaleType.Stretch
	sheet.BackgroundTransparency, sheet.Interactable, sheet.Parent = 1, false, window
	local function corner(name: string, x: number): TextButton
		local button = ports.ghost(name, "", Vector2.new(26, 26))
		button.AnchorPoint, button.Position = Vector2.new(1, 0), UDim2.new(1, x, 0, 36)
		button.Visible = false
		return button
	end
	local layout = corner("PreviewFlipbook", -6)
	local layoutIcon = Icons.mount(layout, "LayoutCards", Gui.colors.muted, 16)
	local play = corner("PreviewFlipbookPlay", -36)
	local playIcon = Icons.mount(play, "Play", Gui.colors.muted, 16)
	local stopIcon = Icons.mount(play, "Stop", Gui.colors.accent, 16)
	stopIcon.Visible = false
	local caption = Gui.label(canvas, {
		Name = "PreviewFlipbookCaption",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, 66),
		Size = UDim2.fromOffset(56, 16),
		BackgroundColor3 = Gui.tint("textureWell", Gui.colors.textureWell),
		BackgroundTransparency = 0.25,
		Font = Enum.Font.GothamMedium,
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
		ZIndex = 4,
	})
	Gui.corner(caption, 4)
	local function paint()
		local enabled, playing = state.FlipbookLayout ~= layouts.None, heartbeat ~= nil
		layout.Visible, play.Visible, caption.Visible =
			showing, showing and enabled and columns * rows > 1, showing and enabled
		Icons.color(layoutIcon, if enabled then Gui.colors.accent else Gui.colors.muted)
		Icons.color(playIcon, Gui.colors.muted)
		Icons.color(stopIcon, Gui.colors.accent)
		playIcon.Visible, stopIcon.Visible = not playing, playing
		caption.TextColor3 = Gui.colors.muted
		caption.Text = if playing
			then string.format("%d / %d", frame + 1, columns * rows)
			else string.format("%d×%d", columns, rows)
		play:SetAttribute("Hint", if playing then "Stop: show the whole sheet" else "Play flipbook")
	end
	local function positionFrame()
		sheet.Size = UDim2.fromScale(columns, rows)
		sheet.Position = UDim2.fromScale(-(frame % columns), -math.floor(frame / columns))
		caption.Text = string.format("%d / %d", frame + 1, columns * rows)
	end
	local function advance(dt: number)
		if speed <= 0 or speed ~= speed or speed >= math.huge then
			return
		end
		local total, nextFrame = columns * rows, frame
		if total <= 1 then
			return
		end
		if mode == modes.OneShot then
			phase = (phase + dt) % ((total - 1) / speed + 0.5)
			nextFrame = math.min(total - 1, math.floor(phase * speed))
		elseif mode == modes.Random then
			local elapsed = phase + dt * speed
			phase = elapsed % 1
			if elapsed >= 1 then
				nextFrame = random:NextInteger(0, total - 1)
			end
		else
			local pingPong = mode == modes.PingPong
			local period = if pingPong then 2 * (total - 1) else total
			phase = (phase + dt * speed) % period
			local index = math.floor(phase)
			nextFrame = if pingPong then total - 1 - math.abs(total - 1 - index) else index
		end
		if nextFrame ~= frame then
			frame = nextFrame
			positionFrame()
		end
	end
	local function stop(): boolean
		if not heartbeat then
			return false
		end
		heartbeat:Disconnect()
		heartbeat = nil
		frame, phase = 0, 0
		sheet.Image = ""
		window.Visible = false
		paint()
		return true
	end

	local menuTop, defaultWidth, menuHeight = 86, 159, 118
	local requestedWidth = defaultWidth
	local shield = Gui.frame(canvas, {
		Name = "FlipbookMenuShield",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Active = true,
		Visible = false,
		ZIndex = 59,
	})
	local menu = Gui.scroller(canvas, {
		Name = "PreviewFlipbookMenu",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -6, 0, menuTop),
		Size = UDim2.fromOffset(defaultWidth, menuHeight),
		CanvasSize = UDim2.fromOffset(0, menuHeight),
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		BackgroundTransparency = 0,
		Active = true,
		Visible = false,
		ZIndex = 60,
	})
	Gui.corner(menu, 6)
	Gui.stroke(menu, Gui.tint("border", Gui.colors.border))
	input:addModal(shield, menu, scope)
	local owner = {
		closed = false,
		message = "",
		emit = function(self: any)
			ports.notice(self.message)
		end,
	}
	local revision, epoch = 0, 0
	local fields: {
		{
			box: TextBox,
			draft: typeof(Draft.bind(nil :: any, nil :: any, nil :: any, nil :: any)),
			read: () -> number,
		}
	} =
		{}
	local pendingCustom: TextBox? = nil
	local function closeMenu(commit: boolean?): boolean
		if not menu.Visible then
			return false
		end
		for _, item in fields do
			if input.activeSurface == item.box then
				input:finish(not commit)
			end
			if commit and (item.draft.editing() or item.box:IsFocused()) then
				if not item.draft.commit() then
					return false
				end
			end
			item.draft.cancel()
			if item.box:IsFocused() then
				item.box:ReleaseFocus(false)
			end
		end
		menu.Visible, shield.Visible = false, false
		epoch += 1
		return true
	end
	scope:track(input.widget.WindowFocusReleased:Connect(function()
		closeMenu()
	end))
	local function choose(value: Enum.ParticleFlipbookLayout): boolean
		return ports.apply({ layout = value })
	end
	local function resetSingle(): boolean
		return choose(layouts.None)
	end
	scope:track(shield.InputBegan:Connect(function(event)
		if
			Input.isPress(event.UserInputType)
			and not input:inside(menu)
			and not input:pressConsumed(event)
		then
			input:blockPress(event)
			if Input.isButton(event, "Right") and input:inside(layout) then
				resetSingle()
			else
				closeMenu(true)
			end
		end
	end))
	scope:track(layout.InputBegan:Connect(function(event)
		if Input.isButton(event, "Right") and not input:isBlocked(event, layout) then
			input:blockPress(event)
			resetSingle()
		end
	end))
	local function label(
		parent: GuiObject,
		name: string,
		value: string,
		x: number,
		y: number,
		width: number,
		height: number,
		textSize: number?
	)
		return Gui.label(parent, {
			Name = name,
			Text = value,
			Position = UDim2.fromOffset(x, y),
			Size = UDim2.fromOffset(width, height),
			TextSize = textSize or 10,
			TextColor3 = Gui.colors.muted,
			TextTruncate = Enum.TextTruncate.None,
			Interactable = false,
			ZIndex = 62,
		})
	end
	local normalFill = Gui.tint("buttonFill", Gui.colors.button)
	local fieldOutline = Gui.tint("border", Gui.colors.border)
	local tiles: { { button: TextButton, stroke: UIStroke, caption: TextLabel, icon: Frame } } = {}
	local optionButtons: { [string]: TextButton } = {}
	local layoutsByName: { [string]: Enum.ParticleFlipbookLayout } = { Custom = layouts.Custom }
	local gridChoices: { Registry.Option } = {}
	label(menu, "LayoutLabel", "Layout", 9, 5, 0, 12).AutomaticSize = Enum.AutomaticSize.X
	for index, option in options do
		local tile = Gui.button(menu, "", {
			Name = option.layout.Name,
			Position = UDim2.fromOffset(5 + (index - 1) * 38, 20),
			Size = UDim2.fromOffset(35, 36),
			ZIndex = 61,
		})
		local tileCorner = tile:FindFirstChildOfClass("UICorner") :: UICorner
		tileCorner.CornerRadius = UDim.new(0, 4)
		local glyph = Icons.mount(tile, option.icon, Gui.colors.muted, 15, 1)
		glyph.Name, glyph.AnchorPoint, glyph.Position = "GridGlyph", Vector2.zero, UDim2.fromOffset(10, 5)
		local tileLabel = label(tile, "Caption", option.caption, 0, 22, 35, 12)
		tileLabel.TextXAlignment = Enum.TextXAlignment.Center
		table.insert(
			tiles,
			{ button = tile, stroke = Gui.stroke(tile, Gui.colors.accent), caption = tileLabel, icon = glyph }
		)
		optionButtons[option.layout.Name], layoutsByName[option.layout.Name] = tile, option.layout
		Tooltip.attach(
			tile,
			option.caption .. " grid — Split the texture into a " .. option.caption .. " flipbook sheet.",
			scope
		)
		table.insert(
			gridChoices,
			{ value = option.layout.Name, title = option.caption, icon = "LayoutCards" }
		)
		scope:track(tile.Activated:Connect(function()
			choose(option.layout)
		end))
	end
	local custom = Gui.button(menu, "", {
		Name = "Custom",
		Position = UDim2.fromOffset(5, 60),
		Size = UDim2.fromOffset(149, 24),
		ZIndex = 61,
	})
	local customCorner = custom:FindFirstChildOfClass("UICorner") :: UICorner
	customCorner.CornerRadius = UDim.new(0, 4)
	local customLabel = label(custom, "Caption", "Custom", 8, 0, 49, 24, 11)
	local multiply = Gui.button(custom, "×", {
		Name = "Multiply",
		Position = UDim2.fromOffset(89, 0),
		Size = UDim2.fromOffset(14, 24),
		BackgroundTransparency = 1,
		TextColor3 = Gui.colors.muted,
		TextSize = 11,
		ZIndex = 64,
	})
	multiply:SetAttribute("PFXCompactHint", true)
	Tooltip.attach(multiply, "Square grid — Set columns and rows to the same number.", scope)
	Tooltip.attach(custom, "Custom grid — Type your own columns and rows for this flipbook.", scope)
	optionButtons.Custom = custom
	table.insert(gridChoices, { value = "Custom", title = "Custom", icon = "LayoutCards" })
	local customStroke = Gui.stroke(custom, Gui.colors.accent)
	local axisSelection: { (boolean) -> () } = {}
	scope:track(custom.Activated:Connect(function()
		choose(layouts.Custom)
	end))
	local function paintSelection()
		local selected = if pendingCustom then layouts.Custom else state.FlipbookLayout
		local highlight = Theme.highlight(menu)
		local function paintTile(button: TextButton, stroke: UIStroke, labelView: TextLabel, active: boolean)
			button.BackgroundTransparency = if active then 0.8 else 0
			Gui.paint(button, "BackgroundColor3", if active then highlight else normalFill)
			stroke.Color, stroke.Enabled = highlight, active
			labelView.TextColor3 = if active then Gui.colors.text else Gui.colors.muted
		end
		for index, tile in tiles do
			local active = selected == options[index].layout
			paintTile(tile.button, tile.stroke, tile.caption, active)
			tile.icon:SetAttribute("PFXFixedPalette", active)
			Icons.color(tile.icon, if active then highlight else Gui.colors.muted)
		end
		local active = selected == layouts.Custom
		paintTile(custom, customStroke, customLabel, active)
		for _, setSelected in axisSelection do
			setSelected(active)
		end
	end
	local themeConnection = Theme.observe(menu, paintSelection)
	if themeConnection then
		scope:track(themeConnection)
	end
	local function numberField(
		parent: GuiObject,
		name: string,
		position: UDim2,
		size: Vector2,
		isAxis: boolean,
		read: () -> number,
		apply: (number) -> boolean
	)
		local box = Gui.textbox(parent, {
			Name = name,
			Position = position,
			Size = UDim2.fromOffset(size.X, size.Y),
			TextSize = 11,
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			ClearTextOnFocus = false,
			ZIndex = 64,
		})
		local setSelected = FieldOutline.attach(box, input, scope, fieldOutline)
		if isAxis then
			table.insert(axisSelection, setSelected)
		end
		local function context(): Draft.Context?
			return if menu.Visible
				then { owner = owner, epoch = epoch, revision = revision, keyId = name }
				else nil
		end
		local function clamp(value: number): number
			return if isAxis then axisValue(value) else math.max(0, value)
		end
		local function format(value: number): string
			return string.format("%.9g", value)
		end
		local draft = Draft.bind(box, scope, context, function(value)
			local n = tonumber(value)
			if not n or n ~= n or math.abs(n) == math.huge then
				ports.notice("Enter a number.")
				return false
			end
			return apply(clamp(n))
		end, read)
		local held: Draft.Context? = nil
		local candidate: number? = nil
		local function valid(): boolean
			return menu.Visible
				and not owner.closed
				and (not held or (held.epoch == epoch and held.revision == revision))
		end
		local function showValue()
			box.Text = format(candidate or read())
		end
		local function stage(value: number): boolean
			if not held or not valid() or value ~= value or math.abs(value) == math.huge then
				return false
			end
			candidate = value
			if isAxis and pendingCustom ~= box then
				pendingCustom = box
				paintSelection()
			end
			return true
		end
		local function stagedValue(): number
			return candidate or read()
		end
		local function releaseDraft(cancel: boolean): boolean
			if not cancel and box:IsFocused() and not draft.commit() then
				return false
			end
			draft.cancel()
			if box:IsFocused() then
				box:ReleaseFocus(false)
			end
			return true
		end
		local numeric = Numeric.attach(box, input, scope, {
			read = stagedValue,
			step = function()
				return 1
			end,
			clamp = clamp,
			context = context,
			format = format,
			selectAllOnClick = true,
			steps = ladderSteps,
			initialStep = 1,
			beforeDrag = function()
				releaseDraft(true)
			end,
			begin = function()
				if not valid() then
					return false
				end
				held = context()
				return held ~= nil
			end,
			change = stage,
			finish = function(cancel)
				local value, accepted = candidate, not cancel and valid()
				held, candidate = nil, nil
				if pendingCustom == box then
					pendingCustom = nil
				end
				if value ~= nil and accepted then
					apply(value)
				end
				showValue()
				paintSelection()
			end,
			wheel = {
				caption = false,
				showBadge = false,
				steps = function()
					return wheelSteps
				end,
				prepare = function()
					return releaseDraft(false)
				end,
				valid = valid,
				change = function(value)
					if not stage(value) then
						return false
					end
					showValue()
					return true
				end,
			},
		})
		draft.enableLive(numeric.options)
		table.insert(fields, { box = box, draft = draft, read = stagedValue })
		return box
	end
	local columnsBox = numberField(
		custom,
		"Columns",
		UDim2.fromOffset(57, 2),
		Vector2.new(32, 20),
		true,
		function()
			return state.FlipbookSizeX
		end,
		function(value)
			return ports.apply({ layout = layouts.Custom, columns = value })
		end
	)
	local rowsBox = numberField(
		custom,
		"Rows",
		UDim2.fromOffset(103, 2),
		Vector2.new(32, 20),
		true,
		function()
			return state.FlipbookSizeY
		end,
		function(value)
			return ports.apply({ layout = layouts.Custom, rows = value })
		end
	)
	local bothBox = numberField(
		custom,
		"ColumnsAndRows",
		columnsBox.Position,
		Vector2.new(78, 20),
		true,
		function()
			return state.FlipbookSizeX
		end,
		function(value)
			return ports.apply({ layout = layouts.Custom, columns = value, rows = value })
		end
	)
	bothBox.Visible = false
	scope:track(bothBox.FocusLost:Connect(function()
		if not bothBox:IsFocused() then
			bothBox.Visible = false
			columnsBox.Visible, rowsBox.Visible, multiply.Visible = true, true, true
		end
	end))
	local divider = Gui.frame(menu, {
		Name = "Divider",
		Position = UDim2.fromOffset(9, 89),
		Size = UDim2.fromOffset(141, 1),
		BackgroundColor3 = Gui.tint("menuDivider", Tokens.colors.menuDivider),
		Interactable = false,
		ZIndex = 61,
	})
	label(menu, "SpeedLabel", "Speed", 9, 94, 50, 20, 11)
	local speedBox = numberField(
		menu,
		"Speed",
		UDim2.fromOffset(62, 94),
		Vector2.new(44, 20),
		false,
		function()
			return speed
		end,
		function(value)
			return ports.apply({ speed = value })
		end
	)
	local speedUnit = label(menu, "SpeedUnit", "fps", 112, 94, 30, 20, 11)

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
		local width = math.max(1, math.min(requestedWidth, viewport.X - 12))
		menu.Size = UDim2.fromOffset(width, math.max(0, math.min(menuHeight, viewport.Y - top - 6)))
		if viewport.X < 140 or menu.Size.Y.Offset < 28 then
			closeMenu()
			return
		end
		local rowWidth = width - 10
		local tileWidth = math.floor((width - 19) / 4)
		for index, tile in tiles do
			tile.button.Position = UDim2.fromOffset(5 + (index - 1) * (tileWidth + 3), 20)
			tile.button.Size = UDim2.fromOffset(tileWidth, 36)
			tile.caption.Size = UDim2.fromOffset(tileWidth, 12)
			tile.icon.Position = UDim2.fromOffset(math.floor((tileWidth - 15) / 2), 5)
		end
		custom.Size = UDim2.fromOffset(rowWidth, 24)
		local fieldWidth = if rowWidth >= 149 then 32 elseif rowWidth >= 124 then 28 else 26
		local rowsX = if width >= defaultWidth then 103 + width - defaultWidth else rowWidth - 2 - fieldWidth
		local multiplyWidth = if width >= defaultWidth then 14 else 12
		local multiplyX = rowsX - multiplyWidth
		local colsX = multiplyX - fieldWidth
		customLabel.Size = UDim2.fromOffset(if width >= defaultWidth then 49 else colsX - 12, 24)
		columnsBox.Position, rowsBox.Position = UDim2.fromOffset(colsX, 2), UDim2.fromOffset(rowsX, 2)
		columnsBox.Size, rowsBox.Size = UDim2.fromOffset(fieldWidth, 20), UDim2.fromOffset(fieldWidth, 20)
		multiply.Position, multiply.Size = UDim2.fromOffset(multiplyX, 0), UDim2.fromOffset(multiplyWidth, 24)
		bothBox.Position, bothBox.Size = columnsBox.Position, UDim2.fromOffset(rowsX + fieldWidth - colsX, 20)
		divider.Size = UDim2.fromOffset(width - 18, 1)
		speedUnit.Size = UDim2.fromOffset(math.min(30, width - 112), 20)
	end
	local function showMenu(): boolean
		resize()
		if not showing or menu.Size.X.Offset < 128 or menu.Size.Y.Offset < 28 then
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
	local function focusField(box: TextBox): boolean
		if not showMenu() then
			return false
		end
		if box == bothBox and not box.Visible then
			box.Text = if state.FlipbookSizeX == state.FlipbookSizeY
				then tostring(state.FlipbookSizeX)
				else ""
			bothBox.Visible = true
			columnsBox.Visible, rowsBox.Visible, multiply.Visible = false, false, false
		end
		local ownEpoch = epoch
		Numeric.selectAll(box, function()
			return menu.Visible and epoch == ownEpoch
		end)
		return true
	end
	scope:track(multiply.Activated:Connect(function()
		focusField(bothBox)
	end))
	local grip = Gui.button(menu, "", {
		Name = "ResizeLayout",
		Size = UDim2.new(0, 4, 1, 0),
		BackgroundTransparency = 1,
		ZIndex = 63,
	})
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
		requestedWidth = math.max(defaultWidth, math.round(width))
		resize()
		return true
	end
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
		local previous, start = requestedWidth, menu.Size.X.Offset
		input:begin(event, canvas, function(_, delta)
			setWidth(math.clamp(start - delta.X, defaultWidth, maxWidth))
		end, function(cancel)
			if cancel then
				setWidth(previous)
			elseif requestedWidth ~= previous and ports.record then
				local chosen = requestedWidth
				ports.record("Resize flipbook layout", function()
					return setWidth(previous)
				end, function()
					return setWidth(chosen)
				end)
			end
		end, true, nil, nil, canvas)
	end))

	local registry = Registry.of(menu)
	local function canQuick(): boolean
		return menu.Visible and not input:modalBlocked(menu)
	end
	local function eligible(): boolean
		return showing and input.widget.Enabled
	end
	local function quickPoll(action: string): (boolean, string?)
		if ports.quick then
			return ports.quick.poll(action)
		end
		return eligible(), nil
	end
	local function openForQuick(): boolean
		return not ports.quick or ports.quick.open()
	end
	Registry.options(
		menu,
		"Texture.FlipbookGrid",
		"Flipbook layout",
		"Texture",
		optionButtons,
		gridChoices,
		function(value)
			if value == "Custom" then
				return openForQuick() and focusField(columnsBox)
			end
			return if ports.quick
				then ports.quick.apply({ layout = layoutsByName[value] })
				else choose(layoutsByName[value])
		end,
		function()
			return if ports.quick then ports.quick.current() else state.FlipbookLayout.Name
		end,
		function()
			return quickPoll("Grid")
		end,
		scope
	)
	if registry then
		local animatedChoices = { gridChoices[2], gridChoices[3], gridChoices[4] }
		registry:exclude(grip, "Resize Layout", "Drag")
		for _, box in { columnsBox, rowsBox, bothBox, speedBox } do
			local id = "Texture.Flipbook" .. box.Name
			local function numberEdit(): Registry.NumberEdit?
				local quick = ports.quick
				if not quick then
					return nil
				end
				local source, apply = quick.capture()
				if not source or not apply then
					return nil
				end
				local x, y = Properties.grid(source)
				local isSpeed = box == speedBox
				local needsLayout = isSpeed and x * y <= 1
				return {
					value = if isSpeed
						then Properties.speed(source.FlipbookFramerate)
						elseif box == rowsBox then source.FlipbookSizeY
						else source.FlipbookSizeX,
					detail = if isSpeed then "Frames per second" else "Whole number from 1 to 64",
					layouts = if needsLayout then animatedChoices else nil,
					apply = function(n, layoutName)
						if isSpeed then
							local chosenLayout = if needsLayout and layoutName
								then layoutsByName[layoutName]
								else nil
							if
								needsLayout
								and (
									not chosenLayout
									or chosenLayout == layouts.None
									or chosenLayout == layouts.Custom
								)
							then
								return false, "Choose an animated layout first."
							end
							return apply({
								layout = chosenLayout,
								speed = math.max(0, n),
							})
						end
						local axis = axisValue(n)
						return apply({
							layout = layouts.Custom,
							columns = if box ~= rowsBox then axis else nil,
							rows = if box ~= columnsBox then axis else nil,
						})
					end,
				}
			end
			registry:register({
				id = id,
				title = (if box == bothBox then "Set both grid dimensions" else "Flipbook " .. box.Name),
				group = "Texture",
				icon = "LayoutCards",
				kind = "action",
				numberEdit = if ports.quick then numberEdit else nil,
				poll = function()
					return quickPoll(box.Name)
				end,
				run = function()
					return not ports.quick and focusField(box)
				end,
			}, scope)
			registry:bind(box, id)
			if box == bothBox then
				registry:bind(multiply, id)
			end
		end
	end

	local function togglePlay(allowPending: boolean?): boolean
		if stop() then
			ports.place()
			return true
		end
		local content, ready = ports.source()
		if
			not showing
			or state.FlipbookLayout == layouts.None
			or columns * rows <= 1
			or not content
			or not (ready or allowPending)
		then
			return false
		end
		closeMenu()
		sheet.ImageContent = content
		frame, phase = 0, 0
		heartbeat = RunService.Heartbeat:Connect(advance)
		positionFrame()
		paint()
		ports.place()
		return true
	end
	layout:SetAttribute("Hint", "Flipbook grid. Right-click for Single.")
	play:SetAttribute("Hint", "Play flipbook")
	if ports.hint then
		ports.hint(layout, "Flipbook grid. Right-click for Single.")
		ports.hint(play, "Play flipbook")
	end
	scope:track(layout.Activated:Connect(toggleMenu))
	scope:track(play.Activated:Connect(function()
		togglePlay()
	end))
	Registry.control(
		layout,
		scope,
		"Texture.FlipbookLayout",
		"Flipbook grid",
		"Texture",
		"LayoutCards",
		function()
			return openForQuick() and toggleMenu()
		end,
		function()
			return quickPoll("Layout")
		end
	)
	Registry.control(
		play,
		scope,
		"Texture.FlipbookPlay",
		"Play or stop flipbook",
		"Texture",
		"Play",
		function()
			return openForQuick() and togglePlay(true)
		end,
		function()
			return quickPoll("Play")
		end
	)
	scope:addCleanup(function()
		owner.closed = true
		closeMenu()
		stop()
	end)

	return {
		window = window,
		menu = menu,
		sheet = sheet,
		layout = layout,
		layoutIcon = layoutIcon,
		play = play,
		caption = caption,
		toggle = togglePlay,
		choose = choose,
		resetSingle = resetSingle,
		openMenu = toggleMenu,
		closeMenu = closeMenu,
		key = function(name: string): boolean
			if not canQuick() or (name ~= "Escape" and name ~= "Return" and name ~= "KeypadEnter") then
				return false
			end
			closeMenu(name ~= "Escape")
			return true
		end,
		canQuick = canQuick,
		typing = function()
			return speedBox:IsFocused()
				or columnsBox:IsFocused()
				or rowsBox:IsFocused()
				or bothBox:IsFocused()
		end,
		setWidth = setWidth,
		index = function()
			return frame
		end,
		connections = function()
			return if heartbeat then 1 else 0
		end,
		frameSize = function(size: Vector2?): Vector2?
			if not heartbeat then
				return size
			end
			-- A loaded sheet can be sampled by UV cell even when Studio denies an
			-- EditableImage read. Use the same square fit as the unresolved atlas.
			local atlas = size or Vector2.one
			return Vector2.new(atlas.X / columns, atlas.Y / rows)
		end,
		project = function(projection: Geometry.Projection, viewport: Vector2)
			resize()
			local size, offset = projection.rendered, projection.offset + projection.center
			local playing = heartbeat ~= nil and projection.drawable
			window.Visible = playing
			if playing then
				window.Size = UDim2.fromOffset(size.X, size.Y)
				window.Position = UDim2.new(0.5, offset.X, 0.5, offset.Y)
			end
			if
				not playing
				and showing
				and projection.drawable
				and projection.known
				and state.FlipbookLayout ~= layouts.None
			then
				grid.render((viewport - size) / 2 + offset, size, viewport, columns, rows)
			else
				grid.hide()
			end
		end,
		sync = function(
			visible: boolean,
			nextState: Properties.State,
			nextMode: Enum.ParticleFlipbookMode,
			reset: boolean
		): boolean
			local nextColumns, nextRows = Properties.grid(nextState)
			local nextSpeed = Properties.speed(nextState.FlipbookFramerate)
			local resized = columns ~= nextColumns
				or rows ~= nextRows
				or state.FlipbookLayout ~= nextState.FlipbookLayout
			local rephase = resized or speed ~= nextSpeed or mode ~= nextMode
			local changed = rephase or showing ~= visible or reset
			if
				rephase
				or reset
				or nextState.FlipbookFramerate ~= state.FlipbookFramerate
				or nextState.FlipbookSizeX ~= state.FlipbookSizeX
				or nextState.FlipbookSizeY ~= state.FlipbookSizeY
			then
				revision += 1
			end
			showing, state, mode, columns, rows, speed =
				visible, nextState, nextMode, nextColumns, nextRows, nextSpeed
			if reset or not visible then
				closeMenu()
			end
			if reset or not visible or state.FlipbookLayout == layouts.None or columns * rows <= 1 then
				changed = stop() or changed
			elseif heartbeat and rephase then
				frame, phase = 0, 0
				positionFrame()
			end
			paintSelection()
			for _, item in fields do
				if not item.box:IsFocused() and not item.draft.editing() and not item.draft.retain() then
					item.box.Text = string.format("%.9g", item.read())
				end
			end
			paint()
			return changed
		end,
		deactivate = function()
			closeMenu()
			showing = false
			stop()
			grid.hide()
			paint()
		end,
	}
end

return View
