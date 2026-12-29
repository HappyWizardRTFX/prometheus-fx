--!strict
-- Draws the parts around the pages: tabs, Paths, the Solo banner and page positions.
local Icons = require(script.Parent.Parent.ui.Icons)
local Gui = require(script.Parent.Parent.ui.Gui)
local Help = require(script.Parent.Parent.ui.HelpContent)
local GroupEditView = require(script.Parent.Parent.ui.GroupEditView)
local Tokens = require(script.Parent.Parent.ui.DesignTokens)
local Context = require(script.Parent.Context)

local PanelRendering = {}

-- Defines the functions that draw the parts around the pages.
function PanelRendering.create(app: Context.Context)
	local preferences = app.preferences
	local view = app.view
	local tabs = app.tabs
	local panelUi = app.panelUi
	local isolation = app.isolation
	local isolationBanner = app.isolationBanner
	local isolationWarning = app.isolationWarning
	local controller = app.controller
	local pathsButton = app.pathsButton

	local function renderHeader(pathsOn: boolean)
		app.rail.Visible = not app.compact and not panelUi.smallLayout

		if not panelUi.smallLayout then
			app.railResize.layout()
		end

		app.pathsPopup.refresh()

		Gui.paint(
			pathsButton,
			"BackgroundColor3",
			if pathsOn
				then Gui.tint("selection", Tokens.colors.selFill)
				else Gui.tint("buttonFill", Gui.colors.button)
		)

		Icons.color(app.pathsIcon, if pathsOn then Gui.colors.accent else Gui.colors.muted)
		local pathsHelp = Help.working("Paths", { mouse = preferences.mouse, keys = preferences.shortcuts })
		if pathsHelp then
			local detail = app.paths.hint()
			if detail ~= "" then
				table.insert(pathsHelp.paragraphs, { text = detail, literal = true })
			end

			Help.apply(pathsButton, pathsHelp)
		end

		app.propertyLabels()
		Help.apply(app.soloButton, app.soloHint())
		local selectHelp = Help.working("Select", { mouse = preferences.mouse, keys = preferences.shortcuts })
		if selectHelp then
			Help.apply(app.selectEmitters.button, selectHelp)
		end

		local tabLeft = if panelUi.smallLayout then 40 else preferences.railWidth
		tabs.BackgroundTransparency = if panelUi.smallLayout then 1 else 0
		tabs.Position, tabs.Size = UDim2.fromOffset(tabLeft, 0), UDim2.new(1, -tabLeft, 0, panelUi.tabHeight)
		app.narrowPanel.update()
		app.theme.setTint(preferences.themeTint)
		view.hints.setStyle(app.graph.style.id)
	end
	app.renderHeader = renderHeader

	-- Shows the Solo banner and tells whether it is on screen.
	local function renderSoloBanner(): boolean
		local isolationStatus = isolation.summary()
		local muted, names = isolation.mutedInfo()
		local issue, targets, restoredSession = isolation.issueInfo()
		local soloActive = muted > 0 or issue ~= "" or restoredSession

		app.selectSoloIssues.Visible = #targets > 0
		isolationWarning.Size = UDim2.new(1, if #targets > 0 then -132 else -82, 1, -4)
		isolationBanner.Visible = soloActive
		isolationWarning.Text = isolationStatus
		isolationWarning:SetAttribute("Hint", names)

		return soloActive
	end
	app.renderSoloBanner = renderSoloBanner

	local function placePages(
		soloActive: boolean,
		editingGroup: boolean,
		railWidth: number,
		moduleTop: number
	)
		local groupHeight = if editingGroup then GroupEditView.GROUP_BAR else 0
		local curvesTop = panelUi.tabHeight + groupHeight

		if editingGroup and not panelUi.smallLayout then
			tabs.Position = UDim2.fromOffset(railWidth, groupHeight)
		end

		local left = if app.compact then 0 else railWidth
		isolationBanner.Position = UDim2.new(0, left, 1, -36)
		isolationBanner.Size = UDim2.new(1, -left, 0, 36)
		view.root.Position = UDim2.fromOffset(railWidth, curvesTop)
		view.root.Size = UDim2.new(1, -railWidth, 1, -curvesTop)

		-- The curve gives up 36 pixels at the bottom only while the Restore banner is
		-- visible. The rest of the panel stays where it is.
		local bottomReserve = if isolationBanner.Visible then 36 else 0
		app.layoutScriptToast()
		view.root:SetAttribute("BottomOverlayReserve", bottomReserve)

		for id, entry in app.modules do
			if id ~= "Curves" then
				local top = moduleTop + groupHeight
				entry.root.Position = UDim2.fromOffset(railWidth, top)
				entry.root.Size = UDim2.new(1, -railWidth, 1, -top)
				entry.root:SetAttribute("PFXSmallLayout", panelUi.smallLayout)
				entry.root:SetAttribute("BottomOverlayHeight", if soloActive then 36 else 0)
			end
		end
	end
	app.placePages = placePages

	local function renderSoloButton(pathsOn: boolean)
		app.bannerRestore.Active = isolation.active()
		local soloOwner = controller.target ~= nil and isolation.soloed(controller.target)

		if panelUi.smallModules then
			panelUi.smallModules.layout(
				panelUi.smallLayout and not app.compact,
				app.module,
				app.railState(),
				soloOwner,
				pathsOn
			)
		end

		Gui.paint(app.soloButton, "TextColor3", if soloOwner then Gui.colors.accent else Gui.colors.text)
		Icons.color(app.soloIcon, if soloOwner then Gui.colors.accent else Gui.colors.muted)
	end
	app.renderSoloButton = renderSoloButton
end

return PanelRendering
