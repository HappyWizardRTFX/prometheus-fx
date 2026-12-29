--!strict
-- Creates each page when it is first opened, and switches between pages.
local Selection = game:GetService("Selection")
local SavedColorStore = require(script.Parent.Parent.studio.SavedColorStore)
local ShelfLayoutStore = require(script.Parent.Parent.studio.ShelfLayoutStore)
local ColorPickerLayout = require(script.Parent.ColorPickerLayout)
local ColorView = require(script.Parent.Parent.ui.ColorView)
local GroupAuthoring = require(script.Parent.Parent.studio.GroupAuthoring)
local GroupEditView = require(script.Parent.Parent.ui.GroupEditView)
local SelectionEmitters = require(script.Parent.Parent.studio.SelectionEmitters)
local Context = require(script.Parent.Context)

local Editors = {}

-- Defines how a page is created on first use.
function Editors.create(app: Context.Context)
	-- The Texture and Emitter pages are built when they are first opened.
	local function ensureEditor(name: string)
		if name == "Texture" and not app.textureEditor then
			app.createTextureEditor()
		elseif name == "Emitter" and not app.spawnEditor then
			app.createEmitterEditor()
		end
	end
	app.ensureEditor = ensureEditor
end

-- Creates the color editor on first use and switches between pages.
function Editors.switchModule(app: Context.Context)
	local pluginInstance = app.pluginInstance
	local scope = app.scope
	local uiHistory = app.uiHistory
	local preferences = app.preferences
	local view = app.view
	local panelUi = app.panelUi
	local colorContext = app.colorContext
	local groupEdit = app.groupEdit
	local modules = app.modules
	local graph = app.graph
	local preferenceStore = app.preferenceStore
	local settlement = app.settlement
	local bind = app.bind

	local function ensureColor()
		if not colorContext.gradient then
			colorContext.gradient = ColorView.new(
				view.graphParent,
				view.root,
				app.input,
				scope,
				pluginInstance,
				app.getSession,
				app.perform,
				function()
					return graph.crossing
				end,
				function()
					return if graph:snapping() then graph.snapStep else nil
				end,
				view.hint,
				app.undoableSavedColors(SavedColorStore.new(pluginInstance, preferences, preferenceStore)),
				ShelfLayoutStore.new(pluginInstance, preferences, preferenceStore, uiHistory.record),
				{
					read = function()
						return preferences.colorRamp
					end,

					write = function(size, expected)
						local ok, problem =
							app.recordProportion("Color gradient size", "colorRamp", expected, size)
						if not ok then
							app.actionMessage = problem or "Gradient size could not be saved"
							app.renderPending = true
						end
					end,
				},
				ColorPickerLayout.new(preferences, app.savePreferences),
				app.theme.accentColor
			)
		end
	end
	app.ensureColor = ensureColor

	app.switchModule = function(name, remember, keepGroupDifferences, requested)
		if name ~= "Curves" and name ~= "Texture" and name ~= "Emitter" then
			return false
		end

		if
			not settlement.all(
				app.module == "Emitter",
				if app.module == "Emitter" then "Commit" else "CancelInput"
			)
		then
			return false
		end

		local before = app.module

		if
			requested
			and (
				not app.groupMode
				or groupEdit.open
				or groupEdit.gesture
				or app.groupSelection.pending
				or #groupEdit.order.members() < 2
				or not table.find(groupEdit.order.members(), requested)
				or not SelectionEmitters.same(app.groupSelection.roots, Selection:Get())
				or GroupAuthoring.blocked(requested)
			)
		then
			return false
		end

		local function publishModule()
			if app.textureEditor and name ~= "Texture" then
				app.textureEditor.deactivate()
			end

			graph:stopFeedback()

			if name ~= "Curves" then
				graph:cancelGeometry()
			end

			app.closeOverlays(nil, name ~= "Curves", nil, keepGroupDifferences)
			app.module = name

			if panelUi.bodyScroll and name ~= before then
				panelUi.bodyScroll.reset()
			end
		end

		if
			app.groupMode
			and #groupEdit.order.members() > 1
			and not app.groupSelection.pending
			and (not groupEdit.open or name ~= before)
		then
			local roster = groupEdit.prepare(name, requested)
			if requested and roster.target ~= requested then
				return false
			end

			if
				not bind(roster.target, function()
					if requested then
						groupEdit.order.use(requested)
					end

					publishModule()
					groupEdit.open = true
					groupEdit.refresh(false, roster)

					if not groupEdit.chrome then
						groupEdit.chrome = GroupEditView.new(app.panelRoot, scope, view.hint, function()
							if settlement.all(true, "Commit") then
								bind(nil, groupEdit.clear)
							end
						end, {
							goTo = function(destination, row)
								groupEdit.goTo(destination, row)
							end,

							match = function(row)
								return groupEdit.match(row)
							end,
						})
					end
				end)
			then
				return false
			end
		else
			publishModule()
		end

		view.root.Visible = not app.compact and name == "Curves"
		app.tabs.Visible = not app.compact and name == "Curves"

		if name == "Texture" then
			app.shortcuts:release()
		end

		app.ensureEditor(name)

		for id, entry in modules do
			entry.root.Visible = not app.compact and id == name
		end

		if modules[name] then
			if app.inputRouter then
				app.inputRouter.synchronize(modules[name].root)
			end
		end

		app.render()

		if remember and name ~= before and not groupEdit.open then
			uiHistory.record("Switch to " .. name, function()
				return app.switchModule(before)
			end, function()
				return app.switchModule(name)
			end, function()
				return not app.groupMode and not groupEdit.open
			end)
		end

		return true
	end
end

return Editors
