--!strict
-- Creates the Settings window and connects it to the open curve.
local Selection = game:GetService("Selection")
local FitAccuracy = require(script.Parent.Parent.editor.FitAccuracy)
local Draft = require(script.Parent.Parent.ui.TextDraft)
local Settings = require(script.Parent.Parent.ui.SettingsView)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Context = require(script.Parent.Context)

local SettingsWindow = {}

-- Registers the Curves page and the change of the curve accuracy.
function SettingsWindow.prepare(app: Context.Context)
	local preferences = app.preferences
	local colorContext = app.colorContext

	app.modules.Curves = {
		root = app.view.root,

		render = function()
			app.graph:render()

			if colorContext.gradient then
				colorContext.gradient.render()
			end
		end,

		typing = function()
			return app.inspector.typing() or (colorContext.gradient ~= nil and colorContext.gradient.typing())
		end,
	}

	local function setAccuracy(mode: string, custom: number?, reset: boolean?): boolean
		if
			app.originalDefinition.id == Definitions.Color.id
			or app.originalDefinition.id == Definitions.Brightness.id
		then
			return false
		end

		local absolute, relative = FitAccuracy.resolve(
			app.originalDefinition,
			mode,
			custom or preferences.tolerances[app.definition.id]
		)
		if absolute == nil or relative == nil then
			return false
		end

		local s = app.controller.session
		if s and not s:setTolerance(absolute, relative) then
			return false
		end

		app.definition.absoluteTolerance, app.definition.relativeTolerance = absolute, relative
		preferences.tolerance = absolute
		preferences.fitModes[app.definition.id] = mode

		if reset then
			preferences.tolerances[app.definition.id] = nil
		elseif mode == "Custom" then
			preferences.tolerances[app.definition.id] = absolute
		end

		app.savePreferences("Fit accuracy")
		app.render()
		return true
	end
	app.setAccuracy = setAccuracy
end

-- Creates the Settings window.
function SettingsWindow.create(app: Context.Context)
	local preferences = app.preferences
	local controller = app.controller
	local preferenceStore = app.preferenceStore
	local prefHistory = app.prefHistory
	local savePreferences = app.savePreferences
	local setAccuracy = app.setAccuracy

	local fitCountCache: { session: Session.Session, revision: number, counts: { [string]: number }? }? = nil

	local settings = Settings.new(
		app.overlays,
		app.scope,
		preferences,
		function(name, value)
			return app.settingsAction(name, value)
		end,
		function(n, reset)
			return setAccuracy(if reset then "Normal" else "Custom", n, reset)
		end,
		function()
			savePreferences("Settings layout")
		end,
		app.input,
		function()
			return app.originalDefinition.absoluteTolerance
		end,
		function()
			return preferences.fitModes[app.definition.id] == "Custom"
		end,
		function()
			return app.definition.relativeTolerance > 0
		end,
		function()
			local s = controller.session

			return {
				owner = if s then Draft.owner(s) else app.preferenceOwner,
				epoch = if s then s.epoch else 0,
				revision = if s then s.revision else 0,
				keyId = app.definition.id,
			}
		end,
		{
			definition = function()
				return app.originalDefinition
			end,

			mode = function()
				return preferences.fitModes[app.definition.id] or "Normal"
			end,

			choose = function(mode)
				return setAccuracy(mode)
			end,

			counts = function(): { [string]: number }?
				local s = controller.session
				if not s then
					return nil
				end

				local cache = fitCountCache
				if cache and cache.session == s and cache.revision == s.revision then
					return cache.counts
				end

				local Compiler = require(script.Parent.Parent.Shared.compile.BackendCompiler)

				local result: { [string]: number } = {}

				for _, mode in { "Loose", "Normal", "Precise" } do
					local absolute, relative = FitAccuracy.resolve(app.originalDefinition, mode, nil)
					local policy = table.clone(s.definition)
					policy.absoluteTolerance, policy.relativeTolerance =
						absolute :: number, relative :: number

					local ok, artifact = pcall(
						Compiler.compile,
						s.document,
						policy,
						policy.backends[1] or "Unsupported",
						s.revision
					)

					if not ok or not artifact or not artifact.points then
						fitCountCache = { session = s, revision = s.revision, counts = nil }
						return nil
					end

					result[mode] = #artifact.points
				end

				fitCountCache = { session = s, revision = s.revision, counts = result }
				return result
			end,

			artifact = function()
				local s = controller.session
				local artifact = if s then s.compiled else nil

				return if s
						and artifact
						and artifact.revision == s.revision
						and not artifact.provisional
					then artifact
					else nil
			end,
		},
		app.view.root,
		{
			read = function()
				return preferenceStore:readShortcuts(preferences)
			end,

			write = function(name, expected, desired, guard)
				prefHistory.sync()
				local ok, reason = preferenceStore:patchShortcut(preferences, name, expected, desired, guard)
				if ok then
					prefHistory.record("Shortcut")
				end

				return ok, reason
			end,

			transaction = function(expected, desired, guard)
				prefHistory.sync()

				local ok, reason =
					preferenceStore:patchBindings(preferences, "shortcuts", expected, desired, guard)
				if ok then
					prefHistory.record("Shortcuts")
				end

				return ok, reason
			end,
		},
		{
			read = function()
				local label, button = app.runtimeController:label()
				local state = app.runtimeController:displayStatus()

				return label,
					button,
					if app.runtimeController.review
						then app.runtimeController.diff
						else app.runtimeController.message,
					state ~= "Current"
						and state ~= "Newer"
						and (state ~= "Conflict" or app.runtimeController.conflict ~= nil),
					app.runtimeController:canRemove(),
					app.runtimeController:card()
			end,

			auto = function()
				return preferences.autoGameScript, app.autoScript.reason()
			end,

			toggleAuto = function()
				local previous = preferences.autoGameScript
				preferences.autoGameScript = not previous

				if savePreferences("Auto game script") then
					app.autoScript.set(preferences.autoGameScript)
				else
					preferences.autoGameScript = previous
				end

				app.renderPending = true
			end,

			remove = function()
				return app.runtimeController:remove()
			end,

			activate = function()
				if app.runtimeController.conflict then
					Selection:Set({ app.runtimeController.conflict })
				else
					app.runtimeController:activate()
				end
			end,
		},
		app.uiHistory.record
	)
	app.settings = settings

	settings.onLayoutRequested(function()
		app.renderPending = true
	end)
end

return SettingsWindow
