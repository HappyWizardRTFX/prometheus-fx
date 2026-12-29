--!strict
-- Opens, closes and collapses the panel.
local Selection = game:GetService("Selection")
local Draft = require(script.Parent.Parent.ui.TextDraft)
local Context = require(script.Parent.Context)

local PanelVisibility = {}

-- Defines opening, closing and collapsing.
function PanelVisibility.create(app: Context.Context)
	local preferences = app.preferences
	local widget = app.widget
	local rail = app.rail
	local groupEdit = app.groupEdit
	local launcherCard = app.launcherCard

	app.setOpen = function(open: boolean, collapsed: boolean?)
		if not open or collapsed then
			Draft.finishNumbers(app.physicalHost)
		end

		if app.cleaned then
			return
		end

		if not open or collapsed == true then
			app.wheel.finish(false)
		end

		if (open or collapsed ~= true) and preferences.panelOpen ~= open then
			preferences.panelOpen = open
			app.savePreferences()
		end

		app.closeOverlays(nil, not open or collapsed == true)
		app.compact = collapsed == true
		if not open or app.compact then
			app.lifeStrip.setActive(false)

			if app.textureEditor then
				app.textureEditor.deactivate()
			end

			app.input:finish(true)
			app.saveView()
			app.controller:release()
			app.graph:setSession(nil)
			app.pendingFit, app.pendingRefit = false, false
			app.pendingNormalize = false

			app.shortcuts:release()
		end

		if open and not app.compact then
			app.selectionSessions.resume(
				app.groupMode,
				groupEdit.open,
				app.explorerSelection.target(),
				if groupEdit.roster then groupEdit.roster.target else nil
			)
		end

		app.expectedEnabled = open

		if widget.Enabled ~= open then
			widget.Enabled = open
		end

		app.updatePreview(0)

		if (not open or app.compact) and app.spawnBinding:groupEditing() then
			app.spawnBinding:finish(true)
		end

		app.launcherRoot.Visible = open and app.compact

		if app.compact then
			app.soloButton.Parent = launcherCard
			app.soloButton.Visible = true
			app.soloButton.AnchorPoint = Vector2.zero
			app.soloButton.Position = UDim2.new(0.5, 3, 0, 130)
			app.soloButton.Size = UDim2.new(0.5, -19, 0, 26)
		elseif app.soloButton.Parent == launcherCard then
			app.soloButton.Parent = rail
			app.soloButton.AnchorPoint = Vector2.new(0, 1)
		end

		app.soloButton.Text = if app.compact then "" else "S"
		app.soloIcon.Visible = app.compact
		app.soloCaption.Visible = app.compact

		if app.inputRouter then
			app.inputRouter.synchronize(app.soloButton)
		end

		rail.Visible = not app.compact and not app.panelUi.smallLayout

		if app.paths then
			app.paths.sync()
		end

		if app.railResize then
			app.railResize.layout()
		end

		app.view.root.Visible = not app.compact and app.module == "Curves"
		app.tabs.Visible = not app.compact and app.module == "Curves"

		for id, entry in app.modules do
			entry.root.Visible = not app.compact and id == app.module
		end

		app.toggle:SetActive(preferences.panelOpen)
		app.groupSelection:set(Selection:Get(), preferences.panelOpen)

		if not preferences.panelOpen then
			app.groupMode = false
			groupEdit.clear()
			app.groupCard.setVisible(false)
		end

		if open then
			app.render()
		end
	end
end

return PanelVisibility
