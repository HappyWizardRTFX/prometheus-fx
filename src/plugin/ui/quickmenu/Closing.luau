--!strict
-- Closes the menu and its submenus.
local Scope = require(script.Parent.Parent.Scope)
local Scale = require(script.Parent.Parent.PanelScale)
local Names = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local Context = require(script.Parent.Context)

local Closing = {}

-- Creates close and the functions around it.
function Closing.create(quick: Context.Context)
	local scope = quick.scope
	local input = quick.input
	local choices = quick.choices
	local body = quick.body

	local function place(view, point, width, height)
		local extent, factor = Scale.logicalSize(quick.parent), view.factor.Scale
		width = math.max(1, math.min(math.clamp(width, 200, 340), (extent.X - 8) / factor))
		height = math.max(1, math.min(height, (extent.Y - 8) / factor))
		view.root.Size = UDim2.fromOffset(width, height)
		view.root.Position = UDim2.fromOffset(
			math.clamp(point.X, 4, math.max(4, extent.X - width * factor - 4)),
			math.clamp(point.Y, 4, math.max(4, extent.Y - height * factor - 4))
		)

		return width, height
	end
	quick.place = place

	local function fixedKey(command)
		local name = if command then command.shortcut else nil
		return if name and name ~= "OpenQuickMenu" and table.find(Names.actions, name) then name else nil
	end
	quick.fixedKey = fixedKey

	local function keyText(command)
		local key = fixedKey(command)
		local value = if key then quick.ports.bindings()[key] else nil
		return if value and value ~= "" then Names.display(value) else ""
	end
	quick.keyText = keyText

	local function cancelChoiceTimer()
		if quick.pendingChoice then
			task.cancel(quick.pendingChoice)
			quick.pendingChoice = nil
		end
	end
	quick.cancelChoiceTimer = cancelChoiceTimer

	local function clearChoices()
		quick.numberEdit = nil
		choices.root.Visible = false
		choices.entries, choices.buttons, choices.active, choices.scroll = {}, {}, 0, nil
		quick.choiceScope:destroy()
		quick.choiceScope = Scope.new()
	end
	quick.clearChoices = clearChoices

	local function clearSubmenus()
		cancelChoiceTimer()
		quick.source.root.Visible, quick.item.root.Visible = false, false
		quick.contextScope:destroy()
		quick.contextScope = Scope.new()
		clearChoices()
	end
	quick.clearSubmenus = clearSubmenus

	quick.close = function()
		if input.activeSurface == body then
			input:finish(true)
		end

		quick.opened, quick.shield.Visible, quick.main.root.Visible = false, false, false
		quick.openEpoch += 1
		clearSubmenus()

		for _, row in quick.window do
			if row.button.Parent == body then
				row.button.Parent = quick.windowCache
			end
		end

		quick.windowFirst, quick.windowLast = -1, -1
		quick.rows, quick.observed = {}, nil
	end

	scope:addCleanup(quick.close)
	scope:track(input.widget.WindowFocusReleased:Connect(quick.close))
end

return Closing
