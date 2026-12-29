--!strict
local PanelScale = require(script.Parent.PanelScale)
local EmptyField = require(script.Parent.EmptyField)
local Gui = require(script.Parent.Gui)
local Tokens = require(script.Parent.DesignTokens)
local Icons = require(script.Parent.Icons)
local Layout = require(script.Parent.PanelLayout)
local Presets = require(script.Parent.Parent.editor.Presets)
local Scope = require(script.Parent.Scope)
local Tooltip = require(script.Parent.Tooltip)
local Overflow = require(script.Parent.CurveOverflow)
local PresetRowFit = require(script.Parent.PresetRowFit)
local WorkspaceLayout = require(script.Parent.WorkspaceLayout)
local SmallLayout = require(script.Parent.SmallLayout)

local View = {}
function View.new(widget: DockWidgetPluginGui, property: string, scope: Scope.Scope)
	local root = Gui.frame(widget, {
		Name = "PropertyEditor",
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		Size = UDim2.fromScale(1, 1),
		Active = true,
		ClipsDescendants = true,
	})

	-- The scrolling area behind every row.
	local function addBody()
		local body = Gui.scroller(root, {
			Name = "Body",
			Size = UDim2.fromScale(1, 1),
			AutomaticCanvasSize = Enum.AutomaticSize.None,
			CanvasSize = UDim2.new(),
			ElasticBehavior = Enum.ElasticBehavior.Never,
			ScrollingDirection = Enum.ScrollingDirection.Y,
			VerticalScrollBarInset = Enum.ScrollBarInset.None,
			ScrollBarImageColor3 = Gui.colors.muted,
			ScrollBarImageTransparency = 0.35,
			ScrollBarThickness = 0,
			ScrollingEnabled = false,
			ClipsDescendants = true,
		})

		body:SetAttribute("PFXBodyPassive", true)
		Gui.paint(body, "ScrollBarImageColor3", Gui.tint("SubText", Gui.colors.muted))

		return body
	end

	local body = addBody()

	local settings = Gui.button(root, "", {
		Name = "SettingsToggle",
		Position = UDim2.fromOffset(10, 8),
		Size = UDim2.fromOffset(28, 28),
		ZIndex = 5,
	})
	Icons.scale(Icons.mount(settings, "Settings", Gui.colors.muted), 0.9)

	Gui.label(root, {
		Name = "PropertyTitle",
		Visible = false,
		Text = property,
		Position = UDim2.fromOffset(46, 9),
		Size = UDim2.fromOffset(40, 26),
		TextSize = 14,
	})

	local templateRoot = Gui.scroller(root, {
		Name = "Templates",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(248, 28),
		CanvasSize = UDim2.new(),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4,
	})

	local templates: { TextButton } = {}
	local templateScopes: { [TextButton]: Scope.Scope } = {}
	local function createTemplate(preset: Presets.Entry): TextButton
		local button = Gui.button(templateRoot, "", {
			Name = if preset.legacyIndex
				then "Template" .. preset.legacyIndex
				else if preset.id == Presets.graph1Id
					then "TemplateGraph1"
					else "SavedCurve" .. preset.id,
			Size = UDim2.fromOffset(24, 24),
			ZIndex = 5,
		})

		if preset.glyph then
			local glyph = Gui.label(button, {
				Name = "ConstantGlyph",
				Text = preset.glyph,
				TextSize = 15,
				TextXAlignment = Enum.TextXAlignment.Center,
				Size = UDim2.fromScale(1, 1),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromScale(0.5, 0.5),
				ZIndex = 6,
			})
			Icons.scale(glyph, 0.9)
		elseif preset.icon then
			Icons.scale(
				Icons.mount(button, assert(preset.icon, "Preset has no approved icon"), Gui.colors.muted, 22),
				0.9
			)
		end

		button:SetAttribute("PresetId", preset.id)
		button:SetAttribute("Hint", preset.name)
		button:SetAttribute("PFXGestureZone", "Preset")
		templateScopes[button] = Scope.new()

		return button
	end

	for _, preset in Presets.catalog do
		table.insert(templates, createTemplate(preset))
	end

	local emptyTemplate = Gui.frame(templateRoot, {
		Name = "EmptyActions",
		BackgroundTransparency = 1,
		Active = true,
		Size = UDim2.fromOffset(24, 24),
		ZIndex = 5,
	})

	scope:addCleanup(function()
		for _, owner in templateScopes do
			owner:destroy()
		end

		table.clear(templateScopes)
	end)

	-- The row of tools and curve presets above the graph.
	local function addToolbar()
		local tools = Gui.frame(root, {
			Name = "CompactTools",
			BackgroundTransparency = 1,
			AnchorPoint = Vector2.new(1, 0),
			Position = UDim2.new(1, -10, 0, 8),
			Size = UDim2.fromOffset(130, 28),
			ZIndex = 5,
		})

		local toolbar = Gui.frame(root, {
			Name = "CurveToolbar",
			BackgroundTransparency = 1,
			Active = true,
			ZIndex = 0,
		})
		tools.Parent, templateRoot.Parent = toolbar, toolbar

		local toolGrid = Instance.new("UIGridLayout")
		toolGrid.CellSize, toolGrid.CellPadding = UDim2.fromOffset(28, 28), UDim2.fromOffset(2, 2)
		toolGrid.SortOrder, toolGrid.Parent = Enum.SortOrder.LayoutOrder, tools

		return tools, toolbar, toolGrid
	end

	local tools, toolbar, toolGrid = addToolbar()

	local noticeHost = Gui.frame(root, {
		Name = "CurveNoticeHost",
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Visible = false,
	})

	local buttons = {}
	settings.Parent = tools

	-- Adds one graph tool.
	local function addTool(i: number, name: string)
		local button = Gui.button(tools, "", {
			Name = name,
			Position = UDim2.fromOffset((i - 1) * 34, 0),
			Size = UDim2.fromOffset(28, 28),
			ZIndex = 5,
		})
		local icon = Icons.mount(button, name, Gui.colors.muted)
		Icons.scale(icon, 0.9)

		if name == "Snap" then
			-- The authored magnet spans y=4..19 in a 24 px master.
			icon.Position = UDim2.new(0.5, 0, 0.5, 0.5)
		end

		table.insert(buttons, button)
	end

	for i, name in { "FitAll", "FitSelection", "Snap" } do
		addTool(i, name)
	end

	local colorReset = Gui.button(tools, "", {
		Name = "ResetColor",
		Position = UDim2.fromOffset(34, 0),
		Size = UDim2.fromOffset(28, 28),
		Visible = false,
		ZIndex = 5,
	})
	Icons.scale(Icons.mount(colorReset, "Reset", Gui.colors.muted), 0.9)

	local graphParent = Gui.frame(root, { Name = "GraphArea", BackgroundTransparency = 1 })
	-- The rows around the graph that only some properties show.
	local function addRows()
		local brightnessResult = Gui.frame(root, {
			Name = "BrightnessResult",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 16),
			Visible = false,
		})

		local brightnessLighting = Gui.frame(root, {
			Name = "BrightnessLighting",
			BackgroundTransparency = 1,
			Size = UDim2.new(1, 0, 0, 92),
			Visible = false,
		})

		local lifeStrip =
			Gui.frame(root, { Name = "ParticleLifeStrip", Size = UDim2.new(1, 0, 0, 46), Visible = false })

		local shapeBar = Gui.frame(root, {
			Name = "KeyShapeBar",
			BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
			Size = UDim2.new(1, 0, 0, Layout.shapeHeight),
			Visible = false,
		})

		return brightnessResult, brightnessLighting, lifeStrip, shapeBar
	end

	local brightnessResult, brightnessLighting, lifeStrip, shapeBar = addRows()

	local empty, emptyLabel = EmptyField.new(graphParent)
	local small = Gui.label(body, {
		Name = "SmallWindow",
		Text = "Enlarge the panel",
		Visible = false,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromScale(1, 1),
	})

	local inspector =
		Gui.frame(root, { Name = "Inspector", BackgroundColor3 = Gui.tint("panel", Gui.colors.panel) })
	Gui.corner(inspector, 5)

	local fields = {}

	-- Adds one number field of the selected point.
	local function addField(i: number, name: string)
		local caption = Gui.label(inspector, {
			Name = name .. "Label",
			Active = true,
			Text = name,
			TextColor3 = Gui.colors.muted,
			TextMinimum = 3,
			TextSize = 10,
			Position = UDim2.new((i - 1) / 3, 8, 0, 0),
			Size = UDim2.new(1 / 3, -8, 0, 14),
		})

		local box = Gui.textbox(inspector, {
			Name = name,
			Position = UDim2.new((i - 1) / 3, 6, 0, Layout.fieldTop),
			Size = UDim2.new(1 / 3, -12, 0, 31),
		})

		-- Curve inspector hints wait three times longer than other number fields.
		caption:SetAttribute("PFXCurveFieldHintMultiplier", 3)
		box:SetAttribute("PFXCurveFieldHintMultiplier", 3)

		table.insert(
			fields,
			{ box = box, caption = caption, channel = if i == 3 then "envelope" else "value", time = i == 1 }
		)
	end

	for i, name in { "Time", "Value", "Envelope" } do
		addField(i, name)
	end

	-- The short message in the corner of the graph.
	local function addStatus()
		local status = Gui.label(graphParent, {
			Name = "Status",
			Text = "",
			TextSize = 10,
			TextColor3 = Tokens.colors.statusText,
			BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
			BackgroundTransparency = 0.15,
			Font = Enum.Font.Gotham,
			AnchorPoint = Vector2.new(0, 1),
			Position = UDim2.new(0, 62, 1, -18),
			Size = UDim2.fromOffset(0, 18),
			AutomaticSize = Enum.AutomaticSize.X,
			ZIndex = 20,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Visible = false,
		})

		Gui.corner(status, 9)
		local statusPadding = Instance.new("UIPadding")
		statusPadding.PaddingLeft, statusPadding.PaddingRight = UDim.new(0, 8), UDim.new(0, 8)
		statusPadding.Parent = status

		local statusSize = Instance.new("UISizeConstraint")
		statusSize.Parent = status

		return status, statusSize
	end

	local status, statusSize = addStatus()
	local pendingStatus: thread? = nil
	local statusText, statusOwner = "", nil :: any

	local function cancelStatus()
		if pendingStatus then
			task.cancel(pendingStatus)
			pendingStatus = nil
		end
	end

	local function setStatus(text: string, owner: any?)
		text = string.gsub(text, "Verifying curve bounds%.%.%.", "Checking the curve...")
		if statusText == text and statusOwner == owner then
			return
		end

		cancelStatus()
		statusText, statusOwner = text, owner
		status.Visible = false
		status.Text = text

		if text == "Checking the curve..." then
			pendingStatus = task.delay(Tokens.timing.statusDelay, function()
				pendingStatus = nil

				if
					not scope.destroyed
					and root.Visible
					and graphParent.Visible
					and statusText == text
					and statusOwner == owner
				then
					status.Visible = true
				end
			end)
		else
			status.Visible = text ~= ""
		end
	end

	scope:addCleanup(cancelStatus)
	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(function()
		if not root.Visible then
			cancelStatus()
			statusText, statusOwner = "", nil
			status.Visible = false
		end
	end))

	local host: GuiBase2d = if type(widget) == "table" then (widget :: any).container else widget
	local hints = Tooltip.new(host, scope, nil, function()
		return PanelScale.mousePosition(widget)
	end)
	local tooltip = hints.frame

	local function hint(button: GuiObject, text: string, owner: Scope.Scope?)
		hints.register(button, text, owner)
	end

	-- Explains the tools and presets under the mouse.
	local function addHints()
		buttons[3]:SetAttribute("PFXGestureZone", "Snap")
		settings:SetAttribute("PFXLongHintDelay", true)
		hint(settings, "Settings — Change how the editor looks and works.")
		hint(colorReset, "Reset to white — Set this color back to pure white.")

		for i, text in
			{
				"Fit All (S) — Zoom the graph to see the whole curve.",
				"Fit Selection (Shift+S) — Zoom into the selected points.",
				"Snap — Line points up neatly to grid steps.",
			}
		do
			buttons[i]:SetAttribute("PFXLongHintDelay", true)
			hint(buttons[i], text)
		end

		for _, button in templates do
			hint(button, button:GetAttribute("Hint") :: string, templateScopes[button])
		end
	end

	addHints()

	local overflow = Overflow.new(
		root,
		toolbar,
		tools,
		templateRoot,
		templates,
		emptyTemplate,
		{ buttons[3], colorReset },
		scope
	)

	-- The button that stands in for the presets when the panel is narrow.
	local function addSmallPresets()
		local smallPresets = Gui.button(toolbar, "", {
			Name = "SmallPresets",
			Size = UDim2.fromOffset(40, 22),
			Visible = false,
			ZIndex = 5,
		})
		Gui.corner(smallPresets, 5)

		local presetGlyph = Icons.mount(smallPresets, "PresetCustom", Gui.colors.muted, 16)
		presetGlyph.AnchorPoint, presetGlyph.Position = Vector2.zero, UDim2.fromOffset(6, 3)
		local presetChevron = Icons.mount(smallPresets, "ChevronDown", Gui.colors.muted, 16)
		Icons.scale(presetChevron, 0.5)
		presetChevron.AnchorPoint, presetChevron.Position = Vector2.zero, UDim2.fromOffset(28, 7)
		hint(smallPresets, "Curve presets — Pick a ready-made curve shape.")

		return smallPresets
	end

	local smallPresets = addSmallPresets()

	scope:track(smallPresets.Activated:Connect(overflow.togglePresets))

	local workspaceRows = WorkspaceLayout.new(
		body,
		toolbar,
		noticeHost,
		lifeStrip,
		graphParent,
		brightnessResult,
		shapeBar,
		inspector,
		brightnessLighting
	)

	hint(overflow.button, "More tools — Show extra graph buttons and presets.")
	hint(overflow.presetsMore, "More presets — Show the rest of the curve shapes.")
	local lastSize: Vector2? = nil
	local lastInspector: number? = nil
	local lastColor: boolean? = nil
	local lastBrightness: boolean? = nil
	local lastShape: boolean? = nil
	local lastLife: boolean? = nil
	local lastNotice: boolean? = nil
	local lastSmall = false

	local lastFit: PresetRowFit.Row? = nil

	local function resizeSmall(
		size: Vector2,
		lifeHeight: number,
		shape: boolean,
		color: boolean,
		brightness: boolean,
		notice: boolean
	)
		local width, h = size.X, size.Y
		local largeTools: { TextButton } = if color
			then { buttons[3] }
			else { buttons[1], buttons[2], buttons[3] }
		local slots = math.clamp(math.floor((width - (if color then 32 else 76)) / 24), 0, #largeTools)
		local keep = if color
			then { [buttons[3]] = true }
			else {
				[buttons[1]] = slots >= 1,
				[buttons[3]] = slots >= 2,
				[buttons[2]] = slots >= 3,
			}

		local leading = if color then 4 else 48
		local modeRow = (color or brightness) and width < leading + slots * 24 + 22 + 72
		local resultHeight = if brightness then 16 + Layout.graphBottom - (if shape then 0 else 4) else 0
		local lightingHeight = if brightness then 92 else 0
		local shapeHeight = if shape then Layout.shapeHeight else 0
		local reserves = lifeHeight + shapeHeight + resultHeight + lightingHeight
		local rows = SmallLayout.rows(width, h, reserves, color, notice, modeRow)

		local function place(row: GuiObject, x: number, y: number, w: number, height: number)
			row.Position, row.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(w, height)
		end

		local w = math.max(0, width - 10)
		workspaceRows.root.Size = UDim2.fromOffset(width, rows.content)
		place(toolbar, 0, 0, width, rows.fixed - (if notice then 28 else 0))
		place(smallPresets, 4, rows.toolsY + 1, 40, 22)
		smallPresets.Visible = not color
		tools.AnchorPoint, tools.Visible = Vector2.zero, true

		place(tools, leading, rows.toolsY + 1, slots * 24 + 22, 22)
		toolGrid.Parent = nil
		local rare: { TextButton } = {}
		local nextX = 0

		for _, button in largeTools do
			if keep[button] then
				place(button, nextX, 0, 22, 22)
				nextX += 24
			else
				table.insert(rare, button)
			end
		end

		if color then
			table.insert(rare, colorReset)
		end

		colorReset.Visible = false
		table.insert(rare, settings)
		place(overflow.button, nextX, 0, 22, 22)

		overflow.layout(width, true, color, true, {
			wrapped = false,
			visible = math.min(#templates, math.max(1, math.floor((width - 16) / 26))),
			hidden = #templates,
			count = #templates,
			width = width - 16,
		}, rows.toolsY + 30, rare, smallPresets)

		local modes = toolbar:FindFirstChild("ColorModes")
		if modes and modes:IsA("GuiObject") then
			modes.Position = UDim2.fromOffset(
				if modeRow then 1 else leading + nextX + 24,
				rows.toolsY + (if modeRow then 24 else -3)
			)
		end

		noticeHost.Visible, workspaceRows.notice.Visible = notice, notice
		place(workspaceRows.notice, 4, rows.fixed - 28, w, 24)
		place(noticeHost, 0, 0, w, 24)

		local y = rows.fixed
		place(graphParent, 4, y, w, rows.graph)
		graphParent.Visible = true
		y += rows.graph
		place(lifeStrip, 4, y, w, lifeHeight)
		lifeStrip.Visible = lifeHeight > 0

		y += lifeHeight
		place(brightnessResult, 4, y, w, resultHeight)
		brightnessResult.Visible = brightness
		y += resultHeight
		place(shapeBar, 4, y, w, shapeHeight)
		shapeBar.Visible = shape

		y += shapeHeight + 4
		place(workspaceRows.fields, 4, y, w, rows.fields)
		place(inspector, 0, 0, w, rows.fields)
		workspaceRows.fields.Visible, inspector.Visible = rows.fields > 0, rows.fields > 0

		for index, field in fields do
			local labelWidth = SmallLayout.captionWidth + 8
			local x = (index - 1) * (rows.fieldWidth + 4)

			if rows.stacked then
				place(field.caption, 0, (index - 1) * 24, labelWidth, 22)
				place(field.box, labelWidth, (index - 1) * 24, w - labelWidth, 22)
			else
				place(field.caption, x, 0, rows.fieldWidth, 12)
				place(field.box, x, 15, rows.fieldWidth, 25)
			end

			field.box.TextSize = 12
		end

		place(brightnessLighting, 4, y + rows.fields, w, lightingHeight)
		brightnessLighting.Visible = brightness
		small.Visible = false
		statusSize.MaxSize = Vector2.new(math.max(0, width - 74), 18)
		body.Size = UDim2.new(1, 0, 1, h - PanelScale.logicalSize(root).Y)
		body.CanvasSize = UDim2.fromOffset(0, rows.content)
		body:SetAttribute("PFXContentHeight", rows.content)
	end

	local function resize()
		local full = PanelScale.logicalSize(root)
		local reserve = math.max(0, (root:GetAttribute("BottomOverlayReserve") :: number?) or 0)
		local size = Vector2.new(full.X, math.max(0, full.Y - reserve))
		local height = root:GetAttribute("InspectorHeight") :: number?
		local colorMode = root:GetAttribute("ColorGradient") == true
		local brightnessMode = root:GetAttribute("ColorBrightness") == true
		local shape = root:GetAttribute("ShapeBar") == true and not colorMode
		local life = root:GetAttribute("LifeStrip") == true
		local smallMode = root:GetAttribute("PFXSmallLayout") == true

		local notice = root:GetAttribute("CurveNotice") == true
			or root:GetAttribute("CurveRangeNotice") == true
		if
			size == lastSize
			and height == lastInspector
			and colorMode == lastColor
			and brightnessMode == lastBrightness
			and shape == lastShape
			and life == lastLife
			and notice == lastNotice
			and smallMode == lastSmall
		then
			return
		end

		lastSize, lastInspector, lastColor = size, height, colorMode
		lastBrightness = brightnessMode
		lastShape = shape
		lastLife = life
		lastNotice = notice

		local changedMode = lastSmall ~= smallMode
		lastSmall = smallMode
		local lifeHeight = if life then (if colorMode then 32 else 46) else 0

		if changedMode then
			workspaceRows.setSmall(smallMode)
			body:SetAttribute("PFXBodyPassive", not smallMode)
			graphParent:SetAttribute("PFXBodyWheel", smallMode)
			PanelScale.setCanvasPosition(body, Vector2.zero)

			if not smallMode then
				body.Size, body.CanvasSize = UDim2.fromScale(1, 1), UDim2.new()
				body:SetAttribute("PFXContentHeight", 0)
				smallPresets.Visible = false
				toolGrid.Parent = tools

				local modes = toolbar:FindFirstChild("ColorModes")
				if modes and modes:IsA("GuiObject") then
					modes.Position = UDim2.fromOffset(7, 5)
				end
			end
		end

		if smallMode then
			resizeSmall(size, lifeHeight, shape, colorMode, brightnessMode, notice)
			return
		end

		brightnessResult.Size = UDim2.new(1, 0, 0, 16 + Layout.graphBottom - (if shape then 0 else 2))
		local narrowColor = colorMode and size.X < 300

		local reserved = lifeHeight
			+ (if shape then Layout.shapeHeight else 0)
			+ (
				if brightnessMode
					then brightnessResult.Size.Y.Offset + brightnessLighting.Size.Y.Offset
					else 0
			)

		local visibleTools: { TextButton } = if colorMode
			then { buttons[3], colorReset, settings }
			else { buttons[1], buttons[2], buttons[3], settings }

		if narrowColor then
			visibleTools = { settings, overflow.button }
		end

		local measured = SmallLayout.toolbar(
			size.X,
			if colorMode then 0 else #templates,
			#visibleTools,
			colorMode,
			brightnessMode,
			lastFit
		)
		local fit, presetY, toolY = measured.fit, measured.presetY, measured.toolY
		local toolWidth, toolHeight, toolColumns = measured.toolWidth, measured.toolHeight, measured.columns

		lastFit = fit

		local layout = Layout.calculate(size.X, size.Y, height, reserved, {
			color = colorMode,
			templates = 0,
			notice = notice,
			toolbarHeight = measured.bottom,
		})

		tools.AnchorPoint = Vector2.zero
		tools.Size = UDim2.fromOffset(toolWidth, toolHeight)

		-- Keep the tools aligned with the panel edge, independent of graph gutters.
		tools.Position = UDim2.fromOffset(math.max(4, size.X - 8 - toolWidth), toolY)
		tools.Visible = layout.usable
		toolGrid.FillDirectionMaxCells = toolColumns

		for i, button in visibleTools do
			button.LayoutOrder = i
			button.Visible = layout.usable
		end

		overflow.layout(size.X, narrowColor, colorMode, layout.usable, fit, presetY)
		toolbar.Size = UDim2.new(1, 0, 0, layout.toolbarHeight)
		noticeHost.Size = UDim2.new(1, -20, 0, math.min(24, layout.noticeHeight))
		noticeHost.Visible = layout.usable and layout.noticeHeight >= 24

		local header = layout.header
		local graphHeight = math.max(0, layout.graph - reserved)
		lifeStrip.Visible = life and layout.drawable
		lifeStrip.Size = UDim2.new(1, 0, 0, lifeHeight)

		graphParent.Size = UDim2.new(
			1,
			0,
			0,
			if colorMode then math.max(0, size.Y - header - lifeHeight - 8) else graphHeight
		)

		shapeBar.Visible = shape and layout.drawable
		graphParent.Visible = layout.drawable
		brightnessResult.Visible = brightnessMode and layout.drawable
		brightnessLighting.Visible = brightnessMode and layout.drawable
		inspector.Visible = layout.inspector > 0 and root:GetAttribute("ColorGradient") ~= true
		inspector.Size = UDim2.new(1, -16, 0, layout.inspector)

		workspaceRows.apply(reserve, layout.noticeHeight, layout.inspector)

		for i, field in fields do
			field.caption.Position = UDim2.new((i - 1) / 3, 8, 0, if shape then 0 else 2)
			field.caption.Size = UDim2.new(1 / 3, -8, 0, 14)
			field.box.Position = UDim2.new((i - 1) / 3, 6, 0, Layout.fieldTop)
			field.box.TextSize = layout.numberFont
			field.box.Size = UDim2.new(1 / 3, -12, 0, layout.fieldHeight)
		end

		statusSize.MaxSize = Vector2.new(math.max(0, size.X - 74), 18)
		small.Visible = not layout.drawable
	end

	local function toggleOverflow()
		if not overflow.toggle() then
			return false
		end

		lastSize = nil
		resize()
		return true
	end

	scope:track(overflow.button.Activated:Connect(toggleOverflow))

	local function togglePresets()
		return overflow.togglePresets()
	end

	scope:track(overflow.presetsMore.Activated:Connect(togglePresets))
	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(resize))
	scope:track(root:GetAttributeChangedSignal("ColorGradient"):Connect(resize))
	scope:track(root:GetAttributeChangedSignal("ColorBrightness"):Connect(resize))
	scope:track(root:GetAttributeChangedSignal("InspectorHeight"):Connect(resize))
	scope:track(root:GetAttributeChangedSignal("ShapeBar"):Connect(resize))
	scope:track(root:GetAttributeChangedSignal("LifeStrip"):Connect(resize))
	scope:track(root:GetAttributeChangedSignal("CurveNotice"):Connect(resize))
	scope:track(root:GetAttributeChangedSignal("CurveRangeNotice"):Connect(resize))
	scope:track(root:GetAttributeChangedSignal("BottomOverlayReserve"):Connect(resize))
	scope:track(root:GetAttributeChangedSignal("PFXSmallLayout"):Connect(resize))

	resize()

	local function syncTemplates(entries: { Presets.Entry })
		local previous: { [string]: TextButton } = {}

		for _, button in templates do
			previous[button:GetAttribute("PresetId") :: string] = button
		end

		table.clear(templates)

		for _, entry in entries do
			local button = previous[entry.id]
			if not button then
				local fresh = createTemplate(entry)
				hint(fresh, fresh:GetAttribute("Hint") :: string, templateScopes[fresh])
				button = fresh
			end

			table.insert(templates, button)
			previous[entry.id] = nil
		end

		for _, button in previous do
			templateScopes[button]:destroy()
			templateScopes[button] = nil
			button:Destroy()
		end

		lastSize = nil
		resize()
		root:SetAttribute("PFXTemplateCount", #templates)
	end

	return {
		root = root,
		body = body,
		smallPresets = smallPresets,
		graphParent = graphParent,
		brightnessResult = brightnessResult,
		brightnessLighting = brightnessLighting,
		shapeBar = shapeBar,
		lifeStrip = lifeStrip,
		empty = empty,
		emptyLabel = emptyLabel,
		fields = fields,
		settings = settings,
		templates = templates,
		templateRoot = templateRoot,
		overflow = overflow,
		toggleOverflow = toggleOverflow,
		togglePresets = togglePresets,
		emptyTemplate = emptyTemplate,
		toolbar = toolbar,
		noticeHost = noticeHost,
		templateScopes = templateScopes,
		syncTemplates = syncTemplates,
		tools = buttons,
		colorReset = colorReset,
		status = status,
		setStatus = setStatus,
		tooltip = tooltip,
		hints = hints,

		setHintFilter = function(filter: (GuiObject) -> boolean)
			hints.setFilter(filter)
		end,

		hint = hint,
		resize = resize,
	}
end

return View
