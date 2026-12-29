--!strict
-- What the commands of the quick menu share.
local Selection = game:GetService("Selection")
local SelectionEmitters = require(script.Parent.Parent.studio.SelectionEmitters)
local Context = require(script.Parent.Context)

local CommandHelpers = {}

-- Defines the helpers used to register commands.
function CommandHelpers.create(app: Context.Context)
	local commands = app.commands
	local widget = app.widget

	app.names = require(script.Parent.Parent.editor.ShortcutNames)

	local function addAction(
		id: string,
		title: string,
		group: string,
		icon: string?,
		button: GuiButton?,
		run: () -> ...any,
		available: (() -> (boolean, string?))?
	)
		commands:register({
			id = id,
			title = title,
			group = group,
			icon = icon,
			kind = "action",
			shortcut = if app.preferences.shortcuts[id] ~= nil then id else nil,

			poll = function()
				if widget.Enabled and available then
					return available()
				end

				return widget.Enabled and (not button or button.Active), nil
			end,

			run = function()
				return run() ~= false
			end,
		})

		if button then
			commands:bind(button, id)
		end
	end
	app.addAction = addAction

	app.propertyOptions = {}
	app.propertyTargets = {}
	app.propertyControls = {}

	local function selectionIsCurrent(): boolean
		return SelectionEmitters.same(app.groupSelection.roots, Selection:Get())
	end
	app.selectionIsCurrent = selectionIsCurrent

	local function quickCurveContext(): (boolean, string?)
		if not widget.Enabled or app.cleaned then
			return false, "The editor is closed."
		elseif app.module ~= "Curves" or (app.groupMode and not app.groupEdit.open) then
			return false, "Open the Curves tab"
		elseif app.settings.frame.Visible then
			return false, "Close Settings first"
		elseif not selectionIsCurrent() then
			return false, "The selection changed. Try again."
		end

		return true, nil
	end
	app.quickCurveContext = quickCurveContext
end

return CommandHelpers
