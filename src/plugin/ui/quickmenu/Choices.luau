--!strict
-- Shows the values that a command offers.
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Choices = {}

-- Creates choose.
function Choices.create(quick: Context.Context)
	local registry = quick.registry
	local choices = quick.choices
	local clearChoices = quick.clearChoices
	local menu = quick.menu
	local execute = quick.execute
	local editNumber = quick.editNumber

	quick.choose = function(data, point)
		quick.cancelChoiceTimer()

		if not data or not data.allowed then
			return
		end

		local command = data.command
		local origin = point or quick.anchor + Vector2.new(34, Helpers.rowHeight)

		if command and command.numberEdit then
			local editor = command.numberEdit()
			if not editor then
				quick.ports.notice(
					data.reason or "This value cannot be edited for the current selection.",
					false,
					quick.anchor
				)
			elseif not editor.layouts then
				editNumber(editor, origin, data.title)
			else
				clearChoices()
				local entries = {}

				for _, option in editor.layouts do
					table.insert(entries, {
						title = option.title,
						icon = option.icon,

						run = function()
							editNumber(editor, origin, data.title .. " · " .. option.title, option.value)
						end,
					})
				end

				menu(choices, origin, "Choose a layout", entries, quick.choiceScope)
			end

			return
		end

		if not data.submenu then
			execute(data)
			return
		end

		clearChoices()
		local entries = {}
		local current = command.value and command.value(registry.context())

		for _, option in command.options do
			local allowed, reason = registry:poll(command.id, option.value)
			local optionData = {
				id = command.id,
				value = option.value,
				command = command,
				title = option.title,
				icon = option.icon or command.icon,
				allowed = allowed,
				reason = reason,
				current = current == option.value,
			}

			optionData.run = function()
				execute(optionData)
			end

			table.insert(entries, optionData)
		end

		menu(choices, origin, command.title, entries, quick.choiceScope)
	end
end

return Choices
