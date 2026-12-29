--!strict
-- The buttons with the possible gestures.
local Gestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Recorder = require(script.Parent.Parent.MouseRecorder)
local T = require(script.Parent.Parent.DesignTokens).colors
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Pills = {}

-- Creates pill.
function Pills.create(mouse: Context.Context)
	local input = mouse.input

	local function pill(button: TextButton, id: string, value: string): number
		for _, o in button:GetChildren() do
			if o:IsA("GuiObject") then
				o:Destroy()
			end
		end

		button.Text = if value == "Off" then "Off" else ""

		if value == "Off" then
			return 60
		end

		local g = assert(Gestures.parse(value))
		local factoryMove = id == "moveItem" and value == Gestures.byId.moveItem.factory
		local x = 9
		local mods: { [string]: boolean } = { Ctrl = g.ctrl, Shift = g.shift, Alt = g.alt }

		for _, text in { "Ctrl", "Shift", "Alt" } do
			if not mods[text] then
				continue
			end

			local w = if factoryMove then 29 else Helpers.textWidth(text, 10, Enum.Font.RobotoMono) + 10
			local chip = Gui.label(button, {
				Name = text,
				Text = text,
				TextSize = 10,
				Font = Enum.Font.RobotoMono,
				TextXAlignment = Enum.TextXAlignment.Center,
				BackgroundColor3 = Gui.tint("insetField", T.insetField),
				BackgroundTransparency = 0,
				Position = UDim2.fromOffset(x, 4.5),
				Size = UDim2.fromOffset(w, 17),
				ZIndex = 94,
			})
			Gui.corner(chip, 3)
			Gui.stroke(chip, Gui.tint("chipStroke", T.chipStroke))

			x += w + 5
			local plusWidth = Helpers.textWidth("+", 11, Enum.Font.Gotham)
			Gui.label(button, {
				Name = "Plus",
				Text = "+",
				TextSize = 11,
				Position = UDim2.fromOffset(x, 0),
				Size = UDim2.fromOffset(plusWidth, 26),
				ZIndex = 94,
			})

			x += plusWidth + 5
		end

		local glyph = Icons.mount(button, "Mouse" .. g.button, Gui.colors.text, 16)
		glyph.Position = UDim2.fromOffset(x + 8, 13)
		x += 21

		local w = Helpers.textWidth(g.action, 11, Enum.Font.Gotham)
		Gui.label(button, {
			Name = "Action",
			Text = g.action,
			TextSize = 11,
			Position = UDim2.fromOffset(x, 0),
			Size = UDim2.fromOffset(w, 26),
			ZIndex = 94,
		})

		-- Keep the approved drag control width with the verb at its measured width.
		return x + (if factoryMove then math.max(31, w + 8) else w + 9)
	end
	mouse.pill = pill

	if input then
		mouse.recorder = Recorder.new(input, mouse.scope, function(id, value)
			mouse.choose(id, value)
		end, function()
			if mouse.recordFrame then
				mouse.recordFrame:Destroy()
				mouse.recordFrame = nil
			end

			if mouse.recordingRow then
				mouse.recordingRow.root:SetAttribute(
					"MouseExtraHeight",
					if mouse.recordingRow.warning and mouse.recordingRow.warning.Visible then 46 else 0
				)

				mouse.recordingRow = nil
			end

			mouse.redraw()
		end)
	end
end

return Pills
