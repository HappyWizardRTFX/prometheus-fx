--!strict
-- The property tabs, the graph and switching between curves.
local RunService = game:GetService("RunService")
local Input = require(script.Parent.Parent.ui.InputAdapter)
local PopupScale = require(script.Parent.Parent.ui.PopupScale)
local PanelScale = require(script.Parent.Parent.ui.PanelScale)
local Graph = require(script.Parent.Parent.ui.GraphView)
local Styles = require(script.Parent.Parent.ui.GraphStyle)
local Icons = require(script.Parent.Parent.ui.Icons)
local Gui = require(script.Parent.Parent.ui.Gui)
local NarrowPanel = require(script.Parent.Parent.ui.NarrowPanel)
local LifeStrip = require(script.Parent.Parent.ui.ParticleLifeStrip)
local WheelDiagnostics = require(script.Parent.Parent.ui.WheelDiagnostics)
local WheelNumbers = require(script.Parent.Parent.ui.WheelNumbers)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local ColorLighting = require(script.Parent.Parent.studio.ColorLighting)
local GroupAuthoring = require(script.Parent.Parent.studio.GroupAuthoring)
local GroupEditView = require(script.Parent.Parent.ui.GroupEditView)
local GroupEditTargets = require(script.Parent.Parent.ui.GroupEditTargets)
local GroupDifferences = require(script.Parent.Parent.studio.GroupDifferences)
local Tokens = require(script.Parent.Parent.ui.DesignTokens)
local Context = require(script.Parent.Context)

local Navigation = {}

-- Creates the input adapter, the property tabs and the page buttons.
function Navigation.create(app: Context.Context)
	local scope = app.scope
	local view = app.view
	local rail = app.rail
	local panelUi = app.panelUi

	-- The cursor belongs to the whole panel. Owning only the editor gave the icon back
	-- to Studio between the button column and the editor, and it flashed for a frame.
	local input = Input.new(app.widget, view.root, scope, app.pluginInstance, app.panelRoot)
	app.input = input
	local propertyHints: { [string]: string } = {
		Size = "Size — Make particles bigger or smaller over their life.",
		Transparency = "Transparency — Make particles fade in or out.",
		Squash = "Squash — Stretch particles tall or wide.",
		Color = "Color — Change how particles change color over time.",
	}

	for i, def in Definitions.product do
		local button = Gui.button(app.tabs, def.property, {
			Name = "Property" .. def.property,
			Position = UDim2.fromScale((i - 1) / #Definitions.product, 0),
			Size = UDim2.new(1 / #Definitions.product, -2, 1, -2),
			TextSize = 10,
		})
		panelUi.buttons[def.id] = button

		panelUi.labelWidth = math.max(
			panelUi.labelWidth,
			game:GetService("TextService")
				:GetTextSize(def.property, button.TextSize, button.Font, Vector2.new(1000, 32)).X
		)

		button.LayoutOrder = i
		local icon = Icons.mount(button, panelUi.iconNames[def.property], Gui.colors.text, 16)
		icon.Visible = false
		panelUi.icons[def.id] = icon
		button:SetAttribute("PFXLongHintDelay", true)
		view.hint(button, propertyHints[def.property] or def.property)

		scope:track(button.Activated:Connect(function(event)
			if not event or (not input:pressConsumed(event) and not Input.eventModifiers(event)) then
				app.switchProperty(def)
			end
		end))
	end

	local moduleHints: { [string]: string } = {
		Curves = "Curves — Shape how particles change over their life.",
		Emitter = "Emitter — Control how fast and when particles spawn.",
		Texture = "Texture — Pick the picture or flipbook each particle uses.",
	}

	for i, name in { "Curves", "Emitter", "Texture" } do
		local button = Gui.button(rail, "", {
			Name = name,
			Position = UDim2.fromOffset(8, 8 + (i - 1) * 48),
			Size = UDim2.fromOffset(28, 28),
			TextSize = 10,
		})

		Gui.label(rail, {
			Name = name .. "Label",
			Text = name,
			TextSize = 8,
			TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(2, 38 + (i - 1) * 48),
			Size = UDim2.fromOffset(40, 12),
		})

		Icons.mount(button, name, Gui.colors.muted, 18)
		button:SetAttribute("PFXLongHintDelay", true)
		view.hint(button, moduleHints[name] or name)

		scope:track(button.Activated:Connect(function()
			app.switchModule(name, true)
		end))
	end
end

-- Creates the graph and gives it the saved curve preferences.
function Navigation.createGraph(app: Context.Context)
	local scope = app.scope
	local preferences = app.preferences
	local theme = app.theme
	local view = app.view
	local input = app.input

	input.wheelDiagnostics = WheelDiagnostics.new(scope)
	view.overflow.bind(input)
	input.mouseSettings = preferences.mouse
	input.root:SetAttribute(PopupScale.attribute, preferences.popupScale)

	local wheel = WheelNumbers.new(input, scope, view.hints)
	app.wheel = wheel
	input.wheel = wheel
	view.setHintFilter(function(button)
		return not input:modalBlocked(button)
	end)

	local graph = Graph.new(view.graphParent, input, scope, function()
		return preferences.newKeyShape, preferences.newKeyTangents
	end)
	app.graph = graph
	graph.mouseSettings = preferences.mouse

	app.renderPending = true
	app.lifeStrip = LifeStrip.new(view.lifeStrip, scope, function()
		app.renderPending = true
	end, view.hint)

	graph.snap = preferences.snap
	graph.snapStep = preferences.snapStep
	graph.crossing = preferences.crossing
	graph.autoFit = true
	graph.autoShrink = preferences.autoShrink
	graph.edgeBehavior = preferences.edgeBehavior
	graph.growSpeed = preferences.growSpeed
	graph.bumpAtLimits = preferences.bumpAtLimits
	graph.dragValues = preferences.dragValues

	local function applyGraphStyle()
		local style = Styles.get("A", preferences.themeMode, preferences.lightBrightness, preferences.accent)
		style.gridStyle = preferences.gridStyle
		style.filledEnvelope = if preferences.envelopeFill == "Default"
			then style.classic
			else preferences.envelopeFill == "Filled"
		style.envelopeFillColor = if preferences.envelopeFill == "Filled" then theme.accentColor() else nil

		if preferences.envelopeFill == "Outline" then
			-- The outline follows the chosen Highlight instead of the fixed theme envelope color.
			local accent = theme.accentColor()
			style.envelope, style.envelopeHandle = accent, accent
			style.continuationEnvelope = accent:Lerp(style.canvas, 0.45)
		end

		graph:setStyle(style)
		app.renderedLightBrightness = preferences.lightBrightness
	end
	app.applyGraphStyle = applyGraphStyle

	applyGraphStyle()
	scope:track(theme.changed:Connect(function()
		if preferences.envelopeFill == "Filled" or preferences.envelopeFill == "Outline" then
			applyGraphStyle()
			app.renderPending = true
		end
	end))
end

-- Shortens the tab labels when the panel is narrow.
function Navigation.fitLabels(app: Context.Context)
	local scope = app.scope
	local preferences = app.preferences
	local panelRoot = app.panelRoot
	local panelUi = app.panelUi
	local input = app.input

	local panelHost: GuiBase2d = panelRoot
	app.narrowPanel = NarrowPanel.new(
		panelHost,
		app.settings.frame,
		function()
			return PopupScale.factor(input.root)
		end,
		scope,
		function()
			input:finish(true)
		end,
		function()
			app.renderPending = true
			PanelScale.invalidate()
		end
	)

	local function propertyLabels()
		if panelUi.smallLayout then
			local width = PanelScale.logicalSize(panelRoot).X
			local pitch = math.max(1, math.min(27, math.floor((width - 43) / 4)))
			panelUi.tabHeight = 32
			panelUi.grid.FillDirectionMaxCells = 4
			panelUi.grid.CellSize, panelUi.grid.CellPadding =
				UDim2.fromOffset(pitch - 1, 26), UDim2.fromOffset(1, 0)
			panelUi.padding.PaddingTop, panelUi.padding.PaddingBottom = UDim.new(0, 3), UDim.new()

			for _, def in Definitions.product do
				local button, icon = panelUi.buttons[def.id], panelUi.icons[def.id]
				button.LayoutOrder = table.find(preferences.propertyOrder, def.property) or 0
				button.Text, icon.Visible = "", true
				button:SetAttribute("PFXCompactHint", true)
				Icons.color(icon, button.TextColor3)
			end

			return
		end

		local width = math.max(1, PanelScale.logicalSize(panelHost).X - preferences.railWidth)
		local iconsOnly = width / #Definitions.product - 2 < panelUi.labelWidth + 12
		local columns = if iconsOnly
			then math.min(#Definitions.product, math.max(1, math.floor((width + 2) / 34)))
			else #Definitions.product
		local rows = math.ceil(#Definitions.product / columns)
		panelUi.tabHeight = if iconsOnly then rows * 24 + (rows - 1) * 2 + 8 else 32
		panelUi.grid.FillDirectionMaxCells = columns
		panelUi.grid.CellSize = if iconsOnly
			then UDim2.fromOffset(32, 24)
			else UDim2.new(1 / #Definitions.product, -2, 0, 30)
		panelUi.grid.CellPadding = UDim2.fromOffset(2, if iconsOnly then 2 else 0)
		panelUi.padding.PaddingTop, panelUi.padding.PaddingBottom =
			UDim.new(0, if iconsOnly then 4 else 0), UDim.new(0, if iconsOnly then 4 else 0)

		for _, def in Definitions.product do
			local button, icon = panelUi.buttons[def.id], panelUi.icons[def.id]
			button.LayoutOrder = table.find(preferences.propertyOrder, def.property) or 0
			button.Text = if iconsOnly then "" else def.property
			icon.Visible = iconsOnly
			button:SetAttribute("PFXCompactHint", iconsOnly)
			Icons.color(icon, button.TextColor3)
		end
	end
	app.propertyLabels = propertyLabels

	scope:track(panelHost:GetPropertyChangedSignal("AbsoluteSize"):Connect(propertyLabels))
	propertyLabels()
end

-- Switching to another property, also from a group difference.
function Navigation.connect(app: Context.Context)
	local panelUi = app.panelUi
	local colorContext = app.colorContext
	local groupEdit = app.groupEdit
	local controller = app.controller

	app.switchProperty = function(nextDefinition, exactColorView, keepGroupDifferences)
		if not app.settlement.all(app.module == "Emitter", "CancelCurve") then
			return
		end

		app.closeOverlays(nil, nil, nil, keepGroupDifferences)
		app.saveView()
		local target = controller.target
		if
			not exactColorView
			and nextDefinition.id == Definitions.Color.id
			and ColorLighting.mode(target) == "Brightness"
		then
			nextDefinition = Definitions.Brightness
		end

		colorContext.setDefinition(nextDefinition)

		if groupEdit.open then
			target = groupEdit.refresh(false)
		end

		controller:bind(target, if groupEdit.open then groupEdit.wrap else nil)
		app.attachSession(false)
		colorContext.updatePresentation()

		local tab = if app.definition.id == Definitions.Brightness.id
			then Definitions.Color.id
			else app.definition.id

		for id, button in panelUi.buttons do
			Gui.paint(
				button,
				"BackgroundColor3",
				if id == tab
					then Gui.tint("selection", Tokens.colors.selFill)
					else Gui.tint("panel", Gui.colors.panel)
			)
		end

		app.switchModule("Curves", nil, keepGroupDifferences)

		if app.inputRouter then
			app.inputRouter.synchronize()
		end

		app.pendingFit = false
		app.pendingNormalize = false
		app.render()
	end

	groupEdit.goTo = function(name: string, row: GroupDifferences.Row?)
		if not groupEdit.current() then
			return
		end

		if name ~= app.module and not app.switchModule(name) then
			return
		end

		if not row then
			groupEdit.chrome.popup.toggle()
			return
		end

		local tab = row.target

		if name == "Curves" then
			if tab == "LightInfluence" or tab == "LightEmission" then
				tab = Definitions.Brightness.id
			end

			local property = GroupEditTargets.definition(tab)
			if property and property.id ~= app.definition.id then
				app.switchProperty(property, true)
			end
		elseif name == "Emitter" then
			local index = tonumber(string.match(row.target, "^Burst(%d+)%."))
			local streamIndex = tonumber(string.match(row.target, "^Stream(%d+)%."))
			local track: (string | number)? = if string.match(row.target, "^Stream%.")
				then "stream"
				elseif streamIndex then (if streamIndex == 1
					then "stream"
					else "stream" .. tostring(streamIndex))
				else index

			if track and app.spawnBinding:trackId(track) then
				app.spawnBinding:selectTrack(track, true)
				app.render()
			end
		end

		local members = groupEdit.order.members()
		task.defer(function()
			RunService.Heartbeat:Wait()

			if
				app.cleaned
				or not groupEdit.current()
				or app.module ~= name
				or groupEdit.order.members() ~= members
			then
				return
			end

			local field = groupEdit.targets and groupEdit.targets[row.target]
			local target = if field
				then field.focus
				else if name == "Curves"
					then panelUi.buttons[if tab == Definitions.Brightness.id
						then Definitions.Color.id
						else tab]
					else nil

			if target and target:IsDescendantOf(app.panelRoot) then
				GroupEditView.reveal(target)
			end
		end)
	end

	groupEdit.match = function(row: GroupDifferences.Row): boolean
		local spec = row.match
		if not spec or not groupEdit.current() or not app.settleCurves() then
			return false
		end

		local label = "Match starred " .. row.label
		local applied = false

		if app.module == "Emitter" and app.spawnEditor and app.spawnEditor.settle() then
			applied = app.spawnBinding:matchStarred(spec.kind, spec.field, spec.index, label)
		elseif spec.kind == "Texture" and app.textureEditor then
			applied = app.textureEditor.matchStarred(spec.field, label)
		elseif spec.kind == "Lighting" and spec.field then
			local roster = GroupAuthoring.lightingRoster(groupEdit.order.members(), groupEdit.order.first())
			local target = roster.target
			if target then
				local value = if spec.field == "LightEmission"
					then target.LightEmission
					else target.LightInfluence
				applied = GroupAuthoring.applyLighting(roster, spec.field, value, groupEdit.current, label)
			end
		elseif spec.kind == "Curve" and spec.field then
			local property = GroupEditTargets.definition(spec.field)
			if property and app.definition.id ~= property.id then
				app.switchProperty(property, true, true)
			end

			local session = controller.session
			if session and session.definition.id == spec.field and not session.operation then
				local ok, result = pcall(function(): boolean
					if
						not session:command({
							kind = "Replace",
							preset = session:view(),
							historyLabel = label,
						})
					then
						return false
					end

					local operation = session.operation
					if not operation then
						return false
					end

					session:commit()
					session:settle()
					local outcome = session.lastResult

					return outcome ~= nil and outcome.token == operation.token and outcome.status == "Applied"
				end)

				applied = ok and result == true
				if not applied and session.operation then
					session:cancel()
				end

				if not ok then
					error(result, 0)
				end
			end
		end

		if applied then
			if groupEdit.cache then
				groupEdit.cache.rebuild = true
			end

			groupEdit.flushPending = true
			app.applySelection()
		end

		return applied
	end
end

return Navigation
