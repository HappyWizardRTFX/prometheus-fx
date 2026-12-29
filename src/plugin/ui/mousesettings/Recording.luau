--!strict
-- Waits for the gesture the user wants.
local Gestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Recording = {}

-- Creates beginRecording.
function Recording.create(mouse: Context.Context)
	mouse.beginRecording = function(id: string): boolean
		local active = mouse.recorder
		local spec, v = Gestures.byId[id], mouse.views[id]
		if not active or not spec or spec.kind ~= "gesture" or not v then
			return false
		end

		active.stop()
		mouse.clearWarnings()

		local area = Gui.frame(v.root, {
			Name = "RecordArea",
			Position = UDim2.fromOffset(0, (v.headerHeight or 40) + 6),
			Size = UDim2.new(1, 0, 0, 46),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			BackgroundTransparency = 0.92,
			Active = true,
			ZIndex = 93,
		})
		Gui.corner(area, 7)

		local stroke = Gui.stroke(area, Gui.tint("accent", Gui.colors.accent, nil, true))
		stroke.Thickness = 1.5
		local text = "Do the gesture here · Esc cancels"
		local width = Helpers.textWidth(text, 11, Enum.Font.Gotham)
		local glyph = Icons.mount(area, "Mouse", Gui.colors.text, 16)
		glyph.Position = UDim2.new(0.5, -(width + 21) / 2 + 8, 0.5, 0)

		local label = Gui.label(area, {
			Name = "Instruction",
			Text = text,
			TextSize = 11,
			Position = UDim2.new(0.5, -(width + 21) / 2 + 21, 0, 0),
			Size = UDim2.fromOffset(width, 46),
			ZIndex = 94,
		})

		mouse.recordFrame, mouse.recordingRow = area, v
		active.start(id, v.root, area, label, spec.action)
		area.InputBegan:Connect(active.press)
		v.root:SetAttribute("MouseExtraHeight", 52)
		mouse.redraw()

		return true
	end
end

return Recording
