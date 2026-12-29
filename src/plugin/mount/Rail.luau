--!strict
-- The button column on the left: order, hidden buttons and width.
local Confirm = require(script.Parent.Parent.ui.ConfirmDialog)
local EffectCreator = require(script.Parent.Parent.studio.EffectCreator)
local CreateEffectMenu = require(script.Parent.Parent.ui.CreateEffectMenu)
local RailLayout = require(script.Parent.Parent.editor.RailLayout)
local Context = require(script.Parent.Context)

local Rail = {}

-- Showing, hiding and moving the buttons of the column.
function Rail.create(app: Context.Context)
	local preferences = app.preferences
	local widget = app.widget
	local actionNotice = app.actionNotice
	local rail = app.rail

	local function railState(): RailLayout.State
		return RailLayout.project(preferences.railOrder, preferences.railHidden)
	end
	app.railState = railState

	local function changeRail(
		before: RailLayout.State,
		after: RailLayout.State,
		title: string,
		message: string,
		beforeTop: number?,
		afterTop: number?
	): boolean
		local function patch(
			expected: RailLayout.State,
			wanted: RailLayout.State,
			expectedTop: number?,
			wantedTop: number?
		): (boolean, string?)
			local ok, problem =
				app.preferenceStore:patchRail(preferences, expected, wanted, expectedTop, wantedTop)

			if app.railResize then
				app.railResize.layout()
			end

			app.renderPending = true
			return ok, problem
		end

		local ok, problem = patch(before, after, beforeTop, afterTop)
		if not ok then
			if problem then
				actionNotice.show(problem, false, nil)
			end

			return false
		end

		app.uiHistory.record(title, function()
			return patch(after, before, afterTop, beforeTop)
		end, function()
			return patch(before, after, beforeTop, afterTop)
		end)

		if message ~= "" then
			actionNotice.show(message, true, nil)
		end

		return true
	end
	app.changeRail = changeRail

	local function showRail(before: RailLayout.State, name: string, show: boolean): boolean
		local desired, problem = RailLayout.withVisibility(before, name, show)
		if not desired then
			if problem then
				actionNotice.show(problem, false, nil)
			end

			return false
		end

		return changeRail(
			before,
			desired,
			if show then "Show rail icon" else "Hide rail icon",
			if show
				then name .. " is back in the left column"
				else name .. " hidden. Ctrl+Z or right-click empty column space to bring it back."
		)
	end
	app.showRail = showRail

	local function toggleRail(name: string): boolean
		local before = railState()
		return showRail(before, name, table.find(before.hidden, name) ~= nil)
	end
	app.toggleRail = toggleRail

	local function restoreRail(): boolean
		if app.cleaned or not widget.Enabled or not rail.Parent then
			return false
		end

		local before = railState()

		return Confirm.get(app.input).show(
			rail,
			"Restore the default left column?",
			"Show all left-column icons and put them back in their original order.",
			"Restore column",
			function(accepted)
				return not accepted
					or (
						not app.cleaned
						and widget.Enabled
						and changeRail(
							before,
							RailLayout.project(nil, nil),
							"Restore left column",
							"Left column restored",
							preferences.railTopCount,
							RailLayout.defaultTop
						)
					)
			end
		)
	end
	app.restoreRail = restoreRail
end

-- Makes the column resizable and creates the New button of the launcher.
function Rail.connect(app: Context.Context)
	local scope = app.scope
	local preferences = app.preferences
	local view = app.view
	local panelUi = app.panelUi
	local input = app.input
	local railState = app.railState
	local changeRail = app.changeRail

	local railResizeStart: number? = nil

	app.railResize = require(script.Parent.Parent.ui.RailResize).new(
		app.rail,
		scope,
		input,
		app.soloButton,
		app.creation,
		view.hint,
		function()
			return preferences.railWidth
		end,
		function(w)
			if w ~= preferences.railWidth then
				if railResizeStart == nil then
					railResizeStart = preferences.railWidth
				elseif w == railResizeStart then
					railResizeStart = nil
				end

				preferences.railWidth = w

				if panelUi.requestSmall then
					panelUi.requestSmall()
				end

				app.render()
			end
		end,
		function()
			local before = railResizeStart
			railResizeStart = nil

			if before == nil then
				app.savePreferences("Rail width")
			else
				app.recordProportion("Rail width", "railWidth", before, preferences.railWidth)
			end
		end,
		function()
			return preferences.bumpAtLimits
		end,
		app.selectEmitters,
		function()
			return preferences.railOrder
		end,
		function(before, after, capturedHidden)
			local hidden = capturedHidden or preferences.railHidden

			return changeRail(
				RailLayout.project(before, hidden),
				RailLayout.project(after, hidden),
				"Move rail icon",
				""
			)
		end,
		{
			paths = app.pathsButton,
			read = railState,
			toggle = app.toggleRail,
			restore = app.restoreRail,

			hide = function(before, name)
				return app.showRail(before, name, false)
			end,

			top = function()
				return preferences.railTopCount
			end,

			setTop = function(count)
				local previous = preferences.railTopCount
				if previous == count then
					return false
				end

				local current = railState()
				return changeRail(current, current, "Move rail icon", "", previous, count)
			end,

			setSplit = function(before, after, capturedHidden, beforeTop, afterTop)
				local hidden = capturedHidden or preferences.railHidden

				return changeRail(
					RailLayout.project(before, hidden),
					RailLayout.project(after, hidden),
					"Move rail icon",
					"",
					beforeTop,
					afterTop
				)
			end,
		}
	)

	input.priorityPress = app.railResize.press
	app.launcherCreation = CreateEffectMenu.new(
		app.uiHost,
		app.launcherRoot,
		scope,
		app.launcherInput,
		EffectCreator.options,
		function(button, text)
			view.hint(button, text)
		end,
		app.availableCreation,
		app.activateCreation,
		app.beforeCreationOpen,
		app.getCreationMode,
		app.setCreationMode,
		app.launcherButton,
		app.presetMenuConfig
	)
end

return Rail
