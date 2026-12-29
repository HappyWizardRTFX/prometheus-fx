--!strict
-- Applies changed preferences to the open panel.
local FitAccuracy = require(script.Parent.Parent.editor.FitAccuracy)
local PreferenceProjection = require(script.Parent.Parent.studio.PreferenceProjectionController)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Context = require(script.Parent.Context)

local Projection = {}

-- Defines projectPreferences. It touches only what depends on the changed fields.
function Projection.create(app: Context.Context)
	local preferences = app.preferences
	local theme = app.theme
	local view = app.view
	local panelUi = app.panelUi
	local graph = app.graph
	local controller = app.controller

	app.projectPreferences = PreferenceProjection.new(preferences, graph, function(dirty)
		if panelUi.requestSmall and (dirty.railWidth or dirty.keyShapeBar or dirty.lifeStrip) then
			panelUi.requestSmall()
		end

		if dirty.snapStep then
			app.snap.sync()
		end

		if
			dirty.themeMode
			or dirty.lightBrightness
			or dirty.accent
			or dirty.accentCustom
			or dirty.themeTint
			or dirty.style
			or dirty.envelopeFill
			or dirty.gridStyle
		then
			theme.setMode(preferences.themeMode)
			theme.setLightBrightness(preferences.lightBrightness)
			theme.setAccent(preferences.accent, preferences.accentCustom)
			theme.setTint(preferences.themeTint)
			app.applyGraphStyle()
		end

		if dirty.panelScale then
			app.panelScale.set(preferences.panelScale)
		end

		if dirty.popupScale then
			app.input.root:SetAttribute(
				require(script.Parent.Parent.ui.PopupScale).attribute,
				preferences.popupScale
			)
		end

		if dirty.showMutedInExplorer then
			app.isolation.setExplorerNames(preferences.showMutedInExplorer)
		end

		if dirty.quickMenu and app.quick then
			app.quick.model:project(preferences.quickMenu)
			app.quick.render()
		end

		if dirty.autoGameScript then
			app.autoScript.set(preferences.autoGameScript)
		end

		if dirty.textureCopyLabel then
			app.spawnPreview:setLabelVisible(preferences.textureCopyLabel)

			if app.textureEditor then
				app.textureEditor.controller.preview.setLabelVisible(preferences.textureCopyLabel)
			end
		end

		if dirty.showTooltips and not preferences.showTooltips then
			view.hints.hide()
		end

		if dirty.keepInRange then
			local enabled = if app.definition.valueType == "Scalar"
					and app.definition.id ~= Definitions.Brightness.id
				then preferences.keepInRange
				else nil

			if controller.session then
				controller.session:projectKeepInRange(enabled)
				controller.session:flush()
			end

			app.definition.keepInRange = enabled
			graph:stopFeedback()
			graph:fit(false)
		end

		if
			(dirty.fitModeRecords or dirty.toleranceRecords or dirty.fitModes or dirty.tolerances)
			and app.definition.id ~= Definitions.Color.id
			and app.definition.id ~= Definitions.Brightness.id
		then
			local absolute, relative = FitAccuracy.resolve(
				app.originalDefinition,
				preferences.fitModes[app.definition.id] or "Normal",
				preferences.tolerances[app.definition.id]
			)
			if absolute and relative then
				preferences.tolerance, app.definition.absoluteTolerance, app.definition.relativeTolerance =
					absolute, absolute, relative

				if controller.session then
					controller.session:setTolerance(absolute, relative)
				end
			end
		end

		if dirty.inspectorHeight then
			view.root:SetAttribute("InspectorHeight", preferences.inspectorHeight)
		end

		if dirty.emptySelection or dirty.otherSelection then
			app.refreshSelection()
		end

		if app.creation then
			app.creation.refresh()
		end

		if app.launcherCreation then
			app.launcherCreation.refresh()
		end

		app.renderPending = true
	end)
end

return Projection
