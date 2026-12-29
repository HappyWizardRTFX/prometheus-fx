--!strict
-- The rows and what they show now.
local Gestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Help = require(script.Parent.Parent.HelpContent)
local Gui = require(script.Parent.Parent.Gui)
local Context = require(script.Parent.Context)

local State = {}

-- Sets the starting state.
function State.create(mouse: Context.Context)
	local scope = mouse.scope
	local prefs = mouse.prefs

	mouse.views = {}

	mouse.requestReset = function(_anchor: TextButton?)
		return false
	end

	mouse.builtin = nil
	mouse.builtinFlow = {}

	mouse.setBuiltinExpanded = function()
		return false
	end

	mouse.mounted = false
	local rowCount = 0
	local helpRows: { [string]: GuiObject } = {}
	mouse.helpRows = helpRows
	local helpKeys: { [string]: string } = {}
	local function updateHelp(id: string)
		local spec = Gestures.byId[id]
		local key = Help.bindingKey("Mouse", id, prefs.mouse, prefs.shortcuts)

		if id == "openNew" or id == "radial" then
			key ..= ":" .. (prefs.newLeftMenu or "List") .. ":" .. (prefs.newRightMenu or "Ring")
		end

		if helpKeys[id] ~= key then
			local model = Help.card(
				"Mouse",
				id,
				prefs.mouse,
				prefs.shortcuts,
				{ left = prefs.newLeftMenu, right = prefs.newRightMenu }
			) or Help.fromText(spec.hint, spec.title)
			Help.apply(helpRows[id], model)

			helpKeys[id] = key
		end
	end
	mouse.updateHelp = updateHelp

	local function numberRow(row: GuiObject, spec: Gestures.Spec): TextLabel
		rowCount += 1
		local number = Gui.label(row, {
			Name = "RowNumber",
			Text = tostring(rowCount),
			Position = UDim2.fromOffset(6, 0),
			Size = UDim2.new(0, 14, 1, 0),
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Right,
			TextColor3 = Gui.colors.muted,
			ZIndex = 94,
		})

		helpRows[spec.id] = row
		updateHelp(spec.id)
		number.TextSize = 10
		mouse.hint(row, row:GetAttribute("Hint") :: string)

		scope:track(row.MouseEnter:Connect(function()
			Gui.paint(number, "TextColor3", Gui.colors.accent)
		end))

		scope:track(row.MouseLeave:Connect(function()
			Gui.paint(number, "TextColor3", Gui.colors.muted)
		end))

		return number
	end
	mouse.numberRow = numberRow

	mouse.recorder = nil
	mouse.recordFrame = nil
	mouse.recordingRow = nil

	mouse.beginRecording = function()
		return false
	end

	mouse.reset = nil
	mouse.render = function() end
	mouse.counter = nil
end

return State
