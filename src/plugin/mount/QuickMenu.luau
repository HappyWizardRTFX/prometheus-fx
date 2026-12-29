--!strict
-- Creates the quick menu from the registered commands.
local CommandRegistry = require(script.Parent.Parent.editor.CommandRegistry)
local Confirm = require(script.Parent.Parent.ui.ConfirmDialog)
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local Context = require(script.Parent.Context)

local QuickMenu = {}

-- Creates the menu.
function QuickMenu.create(app: Context.Context)
	local preferences = app.preferences
	local panelRoot = app.panelRoot
	local input = app.input
	local preferenceStore = app.preferenceStore
	local settings = app.settings
	local snap = app.snap

	local model = require(script.Parent.Parent.editor.QuickMenu).new(app.commands, {
		read = function()
			return preferenceStore:readQuickMenu(preferences)
		end,

		patch = function(before, after)
			return preferenceStore:patchQuickMenu(preferences, before, after)
		end,

		record = app.uiHistory.record,
	})

	app.quick = require(script.Parent.Parent.ui.QuickMenuView).new(panelRoot, app.scope, input, model, {
		hint = app.view.hint,

		turnOnQuickAdd = function(): boolean
			return app.settingsAction(
				"MouseGesture",
				{ id = "quickAdd", value = MouseGestures.defaults.quickAdd }
			)
		end,

		scopeLabel = function(): string?
			local result = app.groupSelection.result
			if not result or #result.members < 2 then
				return nil
			end

			local picked = #app.groupCard.list.selection()
			return if picked > 0
				then ("%d of %d selected"):format(picked, #result.members)
				else ("%d emitters"):format(#result.members)
		end,

		snapshot = function()
			app.favorites.refresh()

			for _, item in model.data.items do
				if
					type(item) == "table"
					and type(item.id) == "string"
					and item.id:match("^New%.Preset:.+")
				then
					app.effectPresets:refresh()
					break
				end
			end
		end,

		contextAllowed = function(object: GuiObject, binding: CommandRegistry.Binding): boolean
			if Confirm.get(input).frame.Visible or snap.frame.Visible or settings.recordingKey() then
				return false
			end

			local inGame = app.spawnEditor and app.spawnEditor.popover
			local flipbook = if app.module == "Texture" and app.textureEditor
				then app.textureEditor.flipbook
				else nil
			if flipbook and flipbook.canQuick() and object:IsDescendantOf(flipbook.menu) then
				return binding.eligible
			end

			if
				binding.id == "Emitter.BackToPlain"
				and inGame
				and inGame.frame.Visible
				and inGame.plain.Visible
			then
				return object == inGame.plain or object:IsDescendantOf(inGame.plain)
			end

			local target = app.quickCodec.target(binding.id)
			if app.creation.isOpen() and target and target.kind == "EffectPreset" then
				local row = app.creation.presetRows[target.presetId]

				return row ~= nil
					and row.button.Visible
					and row.button.Active
					and (object == row.button or object:IsDescendantOf(row.button))
					and object ~= row.more
					and not object:IsDescendantOf(row.more)
			end

			return false
		end,

		modal = function()
			local flipbook = if app.module == "Texture" and app.textureEditor
				then app.textureEditor.flipbook
				else nil

			return Confirm.get(input).frame.Visible
				or app.creation.frame.Visible
				or snap.frame.Visible
				or settings.recordingKey()
				or (
					input:modalBlocked(settings.frame)
					and not (app.quick and app.quick.isOpen())
					and not (flipbook and flipbook.canQuick())
				)
		end,

		typing = app.typing,

		before = function()
			return app.widget.Enabled and input:inside(panelRoot)
		end,

		bindings = function()
			return preferences.shortcuts
		end,

		pick = function()
			return app.inputRouter and app.inputRouter.pick()
		end,

		notice = app.actionNotice.show,

		epoch = function()
			local s = app.controller.session

			return tostring(app.module)
				.. ":"
				.. tostring(app.groupSelection.epoch)
				.. ":"
				.. tostring(app.definition.id)
				.. ":"
				.. tostring(app.effectPresets.readSerial)
				.. ":"
				.. tostring(s and s.revision)
				.. ":"
				.. tostring(app.paths.on())
				.. ":"
				.. tostring(app.transport.currentLoop())
				.. ":"
				.. tostring(settings.frame.Visible)
		end,

		shortcut = function(command)
			if command.shortcut and app.openSettings() and settings.setPage("Keys") then
				settings.beginBinding(command.shortcut)
			end
		end,

		contextOptions = function(binding: CommandRegistry.Binding, picked: Instance?)
			local entries = {}
			local node = picked
			while node and node ~= app.rail do
				local name = node:GetAttribute("PFXRailSlot")
				if type(name) == "string" then
					local expected = app.railState()
					table.insert(entries, {
						title = "Hide from left column",
						plain = true,

						run = function()
							app.showRail(expected, name, false)
						end,
					})

					break
				end

				node = node.Parent
			end

			local name = binding.id:match("^Settings%.[^.]+%.(.+)$")
			if settings.frame.Visible and name and settings.examples.available(name) then
				table.insert(entries, {
					title = "Show example",
					plain = true,

					run = function()
						settings.examples.open(name)
					end,
				})
			end

			return entries
		end,
	})
end

return QuickMenu
