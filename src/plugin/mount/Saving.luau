--!strict
-- Saves preferences and puts their changes on the Undo history.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Shortcuts = require(script.Parent.Parent.editor.ShortcutController)
local Target = require(script.Parent.Parent.studio.TargetController)
local PreferenceStore = require(script.Parent.Parent.studio.PreferenceStore)
local SettingsRead = require(script.Parent.Parent.studio.SettingsRead)
local Confirm = require(script.Parent.Parent.ui.ConfirmDialog)
local Context = require(script.Parent.Context)

local Saving = {}

-- Creates the store, the preference history and the shortcuts.
function Saving.create(app: Context.Context)
	local stored = app.stored
	local preferences = app.preferences

	local controller = Target.new(app.definition, function()
		if app.widget.Enabled and not app.cleaned then
			app.renderPending = true
		end
	end)
	app.controller = controller

	app.shortcuts = Shortcuts.new(preferences.shortcuts)
	app.projectPreferences = function(_dirty) end
	local preferenceStore = PreferenceStore.new(
		app.pluginInstance,
		function(message)
			app.actionMessage = message
			app.renderPending = true

			if controller.session and not app.cleaned then
				controller.session.message = message
				controller.session:emit()
			end
		end,
		app.settingsAvailable,
		function(dirty)
			app.projectPreferences(dirty)
		end,
		preferences
	)
	app.preferenceStore = preferenceStore

	app.commands.context = function()
		return {
			module = app.module,
			settingsWritable = preferenceStore:canSave() and not (type(stored) == "table" and type(
				stored.behaviorVersion
			) == "number" and stored.behaviorVersion > Preferences.version),
		}
	end

	local appearanceActions: { [string]: string } = {
		ThemeMode = "themeMode",
		ThemeTint = "themeTint",
		Accent = "accent",
		AccentCustom = "accentCustom",
		LightBrightness = "lightBrightness",
		Style = "style",
		GridStyle = "gridStyle",
		EnvelopeFill = "envelopeFill",
	}

	local prefHistory = require(script.Parent.Parent.studio.PreferenceHistory).new(
		preferences,
		preferenceStore,
		app.uiHistory,
		function(changes)
			local dirty = {}

			for _, change in changes do
				dirty[change.field] = true
			end

			app.projectPreferences(dirty)
			app.render()
		end,
		function(edits)
			if app.isolation.active() then
				for _, edit in edits do
					if edit.field == "showMutedInExplorer" then
						return false
					end
				end
			end

			return true
		end
	)
	app.prefHistory = prefHistory

	local function savePreferences(actionName: string?, explicitFields: { [string]: boolean }?): boolean
		app.projectPreferences(nil)
		local field = if actionName then appearanceActions[actionName] else nil
		local saved, before, after, receipt = preferenceStore:save(
			preferences,
			explicitFields or (if field then { [field] = true } else {}),
			actionName ~= nil
		)

		if actionName then
			if saved then
				prefHistory.record(actionName, before, after, receipt)
			else
				prefHistory.sync()
			end
		end

		return saved
	end
	app.savePreferences = savePreferences
end

-- Puts panel size changes on the Undo history of Studio.
function Saving.connectHistory(app: Context.Context)
	local uiHistory = app.uiHistory
	local panelUi = app.panelUi
	local prefHistory = app.prefHistory

	-- Ctrl+Z pressed in Studio goes to Studio's native history, so
	-- proportion changes and Saved colors edits leave a native waypoint whose Undo
	-- restores them (the GradientHistory bridge, as Texture Recent uses).
	local nativeBridges: { [string]: any } = {}

	local function nativeBridge(recording: string, folder: string, subject: string)
		local bridge = nativeBridges[recording]
		if not bridge then
			bridge = require(script.Parent.Parent.studio.GradientHistory).new(
				app.pluginInstance,
				function() end,
				nil,
				{
					recording = recording,
					folder = folder,
					subject = subject,
					record = uiHistory.record,
					owner = uiHistory,
				}
			)
			nativeBridges[recording] = bridge

			app.scope:addCleanup(bridge.close)
			uiHistory.guardNative(recording, bridge.prepareSetting)
		end

		return bridge
	end
	app.nativeBridge = nativeBridge

	local function recordProportion(label: string, field: string, before: any, after: any): (boolean, string?)
		if SettingsRead.equal(before, after) then
			return true, nil
		end

		local edits = {
			{
				field = field,
				before = SettingsRead.copy(before),
				after = SettingsRead.copy(after),
			},
		}

		local bridge =
			nativeBridge("PrometheusFX.Proportions", "Prometheus FX Proportion Undo", "Proportions")

		local ok, reason = bridge.changeSetting(label, function(redo: boolean): (boolean, string?)
			local saved, problem = app.preferenceStore:patchUserSettings(app.preferences, edits, not redo)
			if saved then
				prefHistory.sync()

				-- The panel must show the new value at once, also after Undo and Redo.
				app.projectPreferences({ [field] = true })
				app.renderPending = true
			end

			return saved, problem
		end)

		if not ok and ChangeHistoryService:IsRecordingInProgress() then
			-- Studio is recording another edit; keep the change via checked local history.
			local saved, problem = prefHistory.patch(label, edits)
			if saved then
				if field == "railWidth" and panelUi.requestSmall then
					panelUi.requestSmall()
				end

				app.renderPending = true
			end

			return saved, problem
		end

		return ok, reason
	end
	app.recordProportion = recordProportion
end

-- Makes changes of saved colors undoable, and reports the state of the storage.
function Saving.connectPalettes(app: Context.Context)
	local preferences = app.preferences

	local function refreshSavedPalettes()
		local gradient = app.colorContext.gradient
		if gradient and gradient.picker and gradient.picker.palette then
			gradient.picker.palette.render()
		end

		if app.pathsPopup and app.pathsPopup.picker and app.pathsPopup.picker.palette then
			app.pathsPopup.picker.palette.render()
		end
	end

	local function undoableSavedColors(port: any): any
		return {
			read = port.read,

			write = function(edit: ({ string }) -> boolean): (boolean, string?)
				local before = port.read()
				local after = table.clone(before)
				local edited, accepted = pcall(edit, after)
				if not edited or accepted ~= true then
					return port.write(edit)
				end

				if SettingsRead.equal(before, after) then
					return true, nil
				end

				local function filled(slots: { string }): number
					local count = 0

					for _, value in slots do
						if type(value) == "string" and value ~= "" then
							count += 1
						end
					end

					return count
				end

				-- Only a removal gets its own Undo step; saves and moves keep the plain
				-- write, and an active picker recording is never interrupted.
				if filled(after) >= filled(before) then
					return port.write(edit)
				end

				if ChangeHistoryService:IsRecordingInProgress() then
					local saved, issue = port.write(edit)
					if saved then
						app.uiHistory.record("Saved colors", function()
							local okRestore = port.write(function(slots)
								table.clear(slots)

								for index, value in before do
									slots[index] = value
								end

								return true
							end)

							refreshSavedPalettes()
							app.renderPending = true
							return okRestore
						end, function()
							local okRedo = port.write(function(slots)
								table.clear(slots)

								for index, value in after do
									slots[index] = value
								end

								return true
							end)

							refreshSavedPalettes()
							app.renderPending = true
							return okRedo
						end)
					end

					return saved, issue
				end

				local bridge = app.nativeBridge(
					"PrometheusFX.SavedColors",
					"Prometheus FX Saved Colors Undo",
					"Saved colors"
				)

				local ok, problem = bridge.changeSetting(
					"Saved colors",
					function(redo: boolean): (boolean, string?)
						local target = if redo then after else before
						local saved, issue = port.write(function(slots)
							table.clear(slots)

							for index, value in target do
								slots[index] = value
							end

							return true
						end)

						refreshSavedPalettes()
						app.renderPending = true
						return saved, issue
					end
				)

				if not ok and ChangeHistoryService:IsRecordingInProgress() then
					return port.write(edit)
				end

				return ok, problem
			end,
		}
	end
	app.undoableSavedColors = undoableSavedColors

	Confirm.get(app.input).storage(function()
		return Vector2.new(preferences.confirmWidth, preferences.confirmHeight)
	end, function(size)
		preferences.confirmWidth, preferences.confirmHeight = size.X, size.Y
		app.savePreferences("Resize confirmation")
	end)

	app.preferenceOwner = {
		closed = false,
		message = "",

		emit = function()
			app.renderPending = true
		end,
	}
end

return Saving
