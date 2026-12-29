--!strict
-- The Paths button and its settings popup.
local SavedColorStore = require(script.Parent.Parent.studio.SavedColorStore)
local Icons = require(script.Parent.Parent.ui.Icons)
local Gui = require(script.Parent.Parent.ui.Gui)
local ColorPickerLayout = require(script.Parent.ColorPickerLayout)
local PathController = require(script.Parent.Parent.studio.PathController)
local PathsPopover = require(script.Parent.Parent.ui.PathsPopover)
local ActionLease = require(script.Parent.Parent.ui.ActionLease)
local Context = require(script.Parent.Context)

local PathControls = {}

-- Creates the Paths button, the paths in the viewport and their settings.
function PathControls.create(app: Context.Context)
	local scope = app.scope
	local preferences = app.preferences
	local view = app.view
	local actionNotice = app.actionNotice
	local rail = app.rail
	local panelUi = app.panelUi
	local input = app.input
	local controller = app.controller
	local savePreferences = app.savePreferences

	local pathsButton = Gui.button(rail, "", {
		Name = "TogglePaths",
		AnchorPoint = Vector2.new(0, 1),
		Size = UDim2.fromOffset(28, 28),
	})
	app.pathsButton = pathsButton
	app.pathsIcon = Icons.mount(pathsButton, "Paths", Gui.colors.muted, 16)

	Gui.label(rail, {
		Name = "PathsLabel",
		Text = "Paths",
		TextSize = 8,
		TextXAlignment = Enum.TextXAlignment.Center,
		Size = UDim2.fromOffset(40, 12),
	})

	local function togglePaths(): boolean
		local before = app.paths.on()
		local ok, message = app.paths.toggle()
		if ok then
			local function restore(enabled: boolean): boolean
				if app.paths.on() == enabled then
					return true
				end

				local changed = app.paths.toggle()
				return changed
			end

			app.uiHistory.record("Toggle particle paths", function()
				return restore(before)
			end, function()
				return restore(not before)
			end)
		else
			local source = if app.quick and app.quick.actionPoint()
				then app.quick.actionPoint()
				else panelUi.anchor(pathsButton)
			actionNotice.show(message, false, source)
		end

		return ok
	end
	app.togglePaths = togglePaths

	pathsButton:SetAttribute("HintOnly", true)
	pathsButton:SetAttribute("PFXLongHintDelay", true)
	view.hint(pathsButton, "Show or hide particle paths. Right-click for settings.")

	ActionLease.bind(pathsButton, scope, input, function()
		return { owner = app.preferenceOwner, epoch = 0, revision = 0, keyId = "Paths" }
	end, function()
		return 0
	end, function()
		return true
	end, togglePaths)

	do
		local pathFields = { "pathLines", "pathThickness", "pathColor", "pathCustom" }
		local pathAccent = app.theme.accentColor

		local pathWeights = require(script.Parent.Parent.editor.PathModel).thickness

		local pathDraft: PathsPopover.Values? = nil
		local pathPaint: { lines: number, thickness: number, color: string, custom: Color3? } =
			{ lines = preferences.pathLines, thickness = 2, color = "Theme" }

		local lastHex: string? = nil
		app.paths = PathController.new(scope, {
			targets = function(): { Instance }
				if app.groupMode then
					if app.groupSelection.result and not app.groupSelection.pending then
						return app.groupSelection.result.members
					end

					return {}
				end

				return if controller.target then { controller.target } else {}
			end,

			visible = function()
				return app.widget.Enabled and preferences.panelOpen and not app.compact
			end,

			authored = function(target, property)
				return app.spawnPreview:authoredProperty(target, property)
			end,

			accent = pathAccent,

			settings = function()
				local state = pathDraft or preferences
				pathPaint.lines, pathPaint.thickness, pathPaint.color =
					state.pathLines, pathWeights[state.pathThickness], state.pathColor

				if state.pathCustom ~= lastHex then
					lastHex = state.pathCustom
					pathPaint.custom = if lastHex then Color3.fromHex(lastHex) else nil
				end

				return pathPaint
			end,

			changed = function()
				app.renderPending = true
			end,
		})

		app.pathsPopup = PathsPopover.new(app.panelRoot, pathsButton, input, scope, {
			anchor = function()
				return panelUi.anchor(pathsButton)
			end,

			read = function()
				return {
					pathLines = preferences.pathLines,
					pathThickness = preferences.pathThickness,
					pathColor = preferences.pathColor,
					pathCustom = preferences.pathCustom,
				}
			end,

			preview = function(value)
				pathDraft = value
				app.paths.step()
			end,

			commit = function(before, after, title)
				local edits = {}
				local colorChanged = before.pathColor ~= after.pathColor
					or before.pathCustom ~= after.pathCustom

				for _, field in pathFields do
					local from, to = (before :: any)[field], (after :: any)[field]
					if from ~= to or (colorChanged and (field == "pathColor" or field == "pathCustom")) then
						table.insert(edits, { field = field, before = from, after = to })
					end
				end

				local ok, reason = app.prefHistory.patch(title, edits)
				if not ok and reason then
					actionNotice.show(reason, false, panelUi.anchor(pathsButton))
				end

				return ok
			end,

			count = app.paths.lineCount,
			particle = app.paths.particle,
			on = app.paths.on,
			toggle = togglePaths,

			enable = function()
				if not app.paths.on() and togglePaths() then
					actionNotice.show("Paths on", true, panelUi.anchor(pathsButton))
				end
			end,

			accent = pathAccent,

			beforeOpen = function()
				input:finish(true)
				app.closeOverlays()
			end,

			hint = view.hint,
			palette = app.undoableSavedColors(
				SavedColorStore.new(app.pluginInstance, preferences, app.preferenceStore)
			),
			rectangle = ColorPickerLayout.new(preferences, savePreferences),
			pathRectangle = {
				read = function()
					return Vector2.new(preferences.pathsWidth, preferences.pathsHeight),
						Vector2.new(preferences.pathsX, preferences.pathsY)
				end,

				write = function(size, position)
					preferences.pathsWidth, preferences.pathsHeight = size.X, size.Y
					preferences.pathsX, preferences.pathsY = position.X, position.Y
					savePreferences("Paths window layout")
				end,
			},
		})

		app.pathsPopup.themeCard = app.pathsPopup.card(app.settings.pathsCard)
	end
end

return PathControls
