--!strict
-- Actions the user can bind in the Studio shortcut settings.
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local Context = require(script.Parent.Context)

local StudioActions = {}

-- Creates the actions.
function StudioActions.create(app: Context.Context)
	local pluginInstance = app.pluginInstance
	local scope = app.scope
	local controller = app.controller
	local shortcuts = app.shortcuts

	local previewStudioActions: { [string]: PluginAction } = {}
	app.previewStudioActions = previewStudioActions

	for _, name in
		{
			"DeleteKeys",
			"FitAll",
			"FitSelection",
			"ToggleSnap",
			"Refresh",
			"Normalize",
			"Auto",
			"Break",
			"Linear",
			"Constant",
			"Weighted",
			"PlayEmitter",
		}
	do
		local action = pluginInstance:CreatePluginAction(
			Identity.idPrefix .. app.definition.id .. "." .. name,
			Identity.displayPrefix .. (if name == "PlayEmitter" then "Emit selection" else name),
			if name == "PlayEmitter"
				then "Assign / in Customize Shortcuts to preview the Explorer selection."
				else "Assign a shortcut in Studio",
			"",
			true
		)
		scope:own(action)

		if name == "PlayEmitter" then
			previewStudioActions.EmitSelection = action
		end

		scope:track(action.Triggered:Connect(function()
			if name == "PlayEmitter" then
				app.triggerPreview("EmitSelection", "Studio")
				return
			end

			if
				not app.widget.Enabled
				or not app.actionAllowed(name)
				or app.typing()
				or not shortcuts.focused
				or not (shortcuts.hovered or shortcuts.owned)
			then
				return
			end

			if name == "DeleteKeys" and controller.session then
				app.perform({ kind = "Delete", ids = controller.session.selection })
			elseif name == "ToggleSnap" then
				app.setSnap(not app.preferences.snap)
			elseif name == "Refresh" then
				app.refresh()
			else
				app.dispatch(name)
			end
		end))
	end

	previewStudioActions.StopPreview = pluginInstance:CreatePluginAction(
		Identity.idPrefix .. "StopPreview",
		Identity.displayPrefix .. "Stop preview",
		"Stop the active PFX preview and cancel Replay.",
		"",
		true
	)
	scope:own(previewStudioActions.StopPreview)

	scope:track(previewStudioActions.StopPreview.Triggered:Connect(function()
		app.triggerPreview("StopPreview", "Studio")
	end))

	local quickStudioAction = pluginInstance:CreatePluginAction(
		Identity.idPrefix .. "OpenQuickMenu",
		Identity.displayPrefix .. "Open Quick Favorites",
		"Assign a Studio shortcut to open Quick Favorites over the editor without clicking first.",
		"",
		true
	)
	app.quickStudioAction = quickStudioAction
	scope:own(quickStudioAction)

	scope:track(quickStudioAction.Triggered:Connect(function()
		-- The widget's own keyboard route is authoritative while it has focus.
		if not shortcuts.focused and not app.cleaned and not app.compact and not app.quick.isOpen() then
			if app.quick.open() and app.pathsPopup.frame.Visible then
				app.pathsPopup.close(false)
			end
		end
	end))

	local isolationActions = {}
	app.isolationActions = isolationActions

	for _, entry in
		{
			{ "SoloGlobal", "Solo selected emitters", "Ctrl+Alt+S" },
			{ "RestoreEmitters", "Unmute all emitters", "Ctrl+Alt+Shift+S" },
		}
	do
		local name = entry[1]
		local action = pluginInstance:CreatePluginAction(
			Identity.idPrefix .. name,
			Identity.displayPrefix .. entry[2],
			"Assign " .. entry[3] .. " in Customize Shortcuts for Explorer use",
			"",
			true
		)
		isolationActions[name] = action

		scope:own(action)
		scope:track(action.Triggered:Connect(function()
			if app.cleaned or app.typing() or app.input:modalBlocked() then
				return
			end

			app.keyboardIsolation(name)
		end))
	end
end

return StudioActions
