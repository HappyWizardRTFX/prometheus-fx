--!strict
-- Draws the whole panel. Everything that changes the panel asks for this.
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local GroupEditTargets = require(script.Parent.Parent.ui.GroupEditTargets)
local Context = require(script.Parent.Context)

local Rendering = {}

-- Defines render.
function Rendering.create(app: Context.Context)
	local preferences = app.preferences
	local widget = app.widget
	local theme = app.theme
	local view = app.view
	local panelUi = app.panelUi
	local groupEdit = app.groupEdit
	local modules = app.modules
	local lifeStrip = app.lifeStrip
	local frameMetrics = app.frameMetrics
	local settings = app.settings

	local function renderGroupEdit(railWidth: number, moduleTop: number)
		local roster = groupEdit.roster
		local context = {
			module = app.module,
			tab = app.definition.id,
			small = panelUi.smallLayout,
			members = groupEdit.order.members(),
			roster = roster,
			reports = groupEdit.models,
			property = app.definition.property,
		}

		groupEdit.targets = GroupEditTargets.fields(
			app.module,
			app.spawnEditor,
			if roster.lead then roster.lead.details or {} else {},
			app.colorContext.view,
			app.definition.id == Definitions.Brightness.id,
			app.textureEditor
		)
		groupEdit.chrome.render(context, railWidth, moduleTop)

		groupEdit.chrome.marks(
			GroupEditTargets.marks(
				context,
				app.panelRoot,
				app.rail,
				panelUi.buttons,
				panelUi.icons,
				groupEdit.targets
			)
		)
	end

	app.render = function()
		if app.cleaned then
			return
		end

		app.renderPending = false

		if
			(preferences.themeMode == "Light" or preferences.style == "Light")
			and app.renderedLightBrightness ~= preferences.lightBrightness
		then
			app.applyGraphStyle()
		end

		local pathsOn = app.paths.on()
		app.renderHeader(pathsOn)
		app.updateDiagnostics()
		local soloActive = app.renderSoloBanner()

		local railWidth = if panelUi.smallLayout then 0 else preferences.railWidth
		local moduleTop = if panelUi.smallLayout then 32 else 0
		local editingGroup = groupEdit.open and not app.compact and widget.Enabled

		app.placePages(soloActive, editingGroup, railWidth, moduleTop)
		app.renderSoloButton(pathsOn)

		app.groupCard.root.Position = UDim2.fromOffset(railWidth, moduleTop)
		app.groupCard.root.Size = UDim2.new(1, -railWidth, 1, -moduleTop)
		app.groupCard.root:SetAttribute("BottomOverlayHeight", if soloActive then 36 else 0)

		local showCard = app.groupMode and not editingGroup
		view.root:SetAttribute("GroupAuthoring", if editingGroup then true else nil)
		view.root.Visible = not app.compact and not showCard and app.module == "Curves"
		app.tabs.Visible = not app.compact and not showCard and app.module == "Curves"

		for id, entry in modules do
			entry.root.Visible = not app.compact and not showCard and id == app.module
		end

		if groupEdit.chrome and not editingGroup then
			groupEdit.chrome.hide()
		end

		if showCard then
			lifeStrip.setActive(false)
			app.graph:cancelGeometry()
			app.groupCard.setVisible(widget.Enabled and not app.compact)

			if settings.frame.Visible then
				settings.render()
			end

			theme.reconcile()
			return
		end

		app.groupCard.setVisible(false, editingGroup)
		frameMetrics.renders += 1

		if app.module == "Curves" then
			app.renderCurves(soloActive, railWidth)
		else
			lifeStrip.setActive(false)
		end

		settings.frame:SetAttribute("Module", app.module)
		settings.frame:SetAttribute("Property", app.definition.property)
		settings.frame:SetAttribute("EditorKind", app.definition.valueEditor)

		if settings.frame.Visible then
			settings.render()
			frameMetrics.settingsRenders += 1
		end

		if modules[app.module] then
			modules[app.module].render()
		end

		if editingGroup and groupEdit.chrome and groupEdit.roster and groupEdit.models then
			renderGroupEdit(railWidth, moduleTop)
		end

		if app.quick and app.quick.isOpen() then
			app.quick.render()
		end

		theme.reconcile()
		frameMetrics.graphRenders += 1
	end
end

return Rendering
