--!strict
-- Play, Stop and Solo as commands.
local RunService = game:GetService("RunService")
local Selection = game:GetService("Selection")
local PreviewActions = require(script.Parent.Parent.studio.PreviewActions)
local Context = require(script.Parent.Context)

local PreviewCommands = {}

-- Creates the playback actions and the hint filter.
function PreviewCommands.create(app: Context.Context)
	local widget = app.widget
	local input = app.input
	local menu = app.menu

	app.previewActions = PreviewActions.new({
		selection = function()
			return Selection:Get()
		end,

		guard = function()
			if app.cleaned then
				return false, "The editor is closed."
			end

			if RunService:IsRunning() then
				return false, "Stop Play before previewing the selection."
			end

			local scriptOk, activeScript = pcall(function()
				return game:GetService("StudioService").ActiveScript
			end)

			local focusOk, focused = pcall(function()
				return game:GetService("UserInputService"):GetFocusedTextBox()
			end)
			if not scriptOk or not focusOk then
				return false, "Studio focus information is unavailable."
			end

			if activeScript then
				return false, "Finish editing the script before previewing."
			end

			if focused or app.typing() or input.active or input.state == "Wheel" then
				return false, "Finish the current input before using a preview shortcut."
			end

			if input:modalBlocked() then
				return false, "Close the open menu before using a preview shortcut."
			end

			return true, nil
		end,

		settle = function()
			if not widget.Enabled or app.compact or (app.groupMode and not app.groupEdit.open) then
				return true
			end

			return app.settlement.all(app.module == "Emitter", "Commit")
		end,

		emit = function(roots)
			app.spawnPreview:setEditFocused(true)
			app.updatePreview(0)
			return app.spawnPreview:emitExplicit(roots, "StudioAction", "Selection")
		end,

		stop = function()
			app.stopPreview()
		end,
	})

	app.triggerPreview = function(name, source)
		local accepted = app.previewActions:trigger(name, source)
		if not accepted and app.previewActions.message ~= "" then
			app.actionMessage = app.previewActions.message
			app.spawnBinding.message = app.previewActions.message

			if widget.Enabled then
				app.renderPending = true
			end
		end

		return accepted
	end

	app.view.setHintFilter(function(button)
		return not input:modalBlocked(button)
			and (not menu.frame.Visible or button:IsDescendantOf(menu.frame))
			and (app.preferences.showTooltips or button:IsDescendantOf(app.settings.frame))
	end)
end

-- Adds Solo and Emit to the quick menu.
function PreviewCommands.register(app: Context.Context)
	local names = app.names
	local addAction = app.addAction

	addAction("SoloGlobal", names.labels.SoloGlobal, "Panel", "Solo", app.soloButton, function()
		return app.isolate("SoloGlobal")
	end)

	addAction("EmitSelection", names.labels.EmitSelection, "Emitter", "Emit", nil, function()
		return app.triggerPreview("EmitSelection", "Local")
	end)
end

return PreviewCommands
