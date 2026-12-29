--!strict
-- Shows the chosen gestures.
local Gestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Gui = require(script.Parent.Parent.Gui)
local Cards = require(script.Parent.Parent.SettingsCards)
local T = require(script.Parent.Parent.DesignTokens).colors
local TextService = game:GetService("TextService")
local PanelScale = require(script.Parent.Parent.PanelScale)
local Context = require(script.Parent.Context)

local Rendering = {}

-- Creates render.
function Rendering.create(mouse: Context.Context)
	local prefs = mouse.prefs

	mouse.render = function()
		if mouse.builtin then
			local y = 0

			for order, item in mouse.builtinFlow do
				local height = 20

				if not item.heading then
					local title = item.root:FindFirstChild("Action") :: TextLabel
					local binding = item.root:FindFirstChild("Binding") :: TextLabel
					height = math.max(
						22,
						Cards.fitText(title, nil, nil, true) + 4,
						Cards.fitText(binding, nil, nil, true) + 4
					)
				end

				item.root.LayoutOrder = order
				item.root.Size = UDim2.new(1, 0, 0, height)
				y += height
			end

			mouse.builtin.height = y
			mouse.builtin.list.Size = UDim2.new(1, 0, 0, y)
			mouse.builtin.section:SetAttribute(
				"MouseExtraHeight",
				if mouse.builtin.expanded then y + 8 else 0
			)
		end

		for id in mouse.helpRows do
			mouse.updateHelp(id)
		end

		if mouse.counter then
			mouse.counter.Text = tostring(Gestures.conflictCount(prefs.mouse)) .. " conflicts"
		end

		for id, v in mouse.views do
			local spec = Gestures.byId[id]
			local value = Gestures.value(id, prefs.mouse)
			if v.gesture and v.value ~= value then
				v.control.Size = UDim2.fromOffset(mouse.pill(v.gesture, id, value), 26)
			end

			v.value = value
			for key, button in v.buttons do
				local selected = key == value
				Gui.paint(
					button,
					"BackgroundColor3",
					if selected then Gui.tint("selection", T.selFill) else Gui.tint("segFill", T.segFill)
				)

				v.strokes[key].Enabled = selected
			end

			local changed = value ~= spec.factory
			v.stripe.Visible, v.reset.Visible = changed, changed
			local width = v.control.Size.X.Offset
			local rowWidth = PanelScale.logicalSize(v.root).X
			local example = v.root:FindFirstChild("Example") :: GuiObject?
			local exampleWidth = if example then 28 else 0
			local offWidth = if v.off then 44 else 0
			local inline = math.max(1, rowWidth - 30 - 8 - width - exampleWidth - offWidth - 28)
			local titleInline = if id == "preserve" then inline + 6 else inline
			local factor = PanelScale.scaleOf(v.title)
			local twoLines = math.ceil(
				TextService:GetTextSize(
					"Ag\nAg",
					math.ceil(v.title.TextSize * factor),
					v.title.Font,
					Vector2.new(4096, 4096)
				).Y / factor
			) + 1

			local titleHeight = Cards.fitText(v.title, 16, titleInline)

			-- Move controls below the text when the location hint has no room
			-- alongside them. Measuring wide avoids guessing scaled line breaks.
			local hintWidth = TextService:GetTextSize(
				v.where.Text,
				math.ceil(v.where.TextSize * factor),
				v.where.Font,
				Vector2.new(4096, 4096)
			).X
			local stacked = titleHeight > twoLines or hintWidth > math.floor(inline * factor)
			local availableText = if stacked then math.max(1, rowWidth - 38 - exampleWidth - 22) else inline
			local availableTitle = if stacked then availableText else titleInline
			v.title.Size = UDim2.fromOffset(availableTitle, 16)

			titleHeight = math.min(twoLines, Cards.fitText(v.title, 16, availableTitle))
			v.title.Size = UDim2.fromOffset(availableTitle, titleHeight)
			v.title.TextTruncate = Enum.TextTruncate.AtEnd
			v.where.Size = UDim2.fromOffset(availableText, 14)
			local y = math.max(21, v.title.Position.Y.Offset + titleHeight + 3)
			v.where.Position = UDim2.fromOffset(30, y)
			local whereHeight = Cards.fitText(v.where, 14, availableText)
			local controlY = if stacked then y + whereHeight + 6 else 7
			v.control.Position = UDim2.new(1, -8, 0, controlY)

			if v.off and v.offStroke then
				v.off.Position =
					UDim2.new(1, -8 - width - (if stacked then 0 else exampleWidth) - offWidth, 0, controlY)
				v.offStroke.Enabled = value == "Off"
			end

			if example then
				example.Position = UDim2.new(1, if stacked then -8 else -8 - width - 6, 0, 20)
			end

			v.reset.Position = UDim2.new(
				1,
				if stacked then -8 - exampleWidth - 22 else -8 - width - exampleWidth - offWidth - 22,
				0,
				7
			)
			v.headerHeight = math.max(40, y + whereHeight + 5, controlY + v.control.Size.Y.Offset + 7)
			v.fill.Size = UDim2.new(1, 0, 0, v.headerHeight)
			v.number.Size = UDim2.fromOffset(14, 40)
			v.root:SetAttribute("PFXBindingHeaderHeight", v.headerHeight)

			mouse.layoutConflict(v)
		end

		if mouse.reset then
			local changed = Gestures.changed(prefs.mouse)
			mouse.reset.Active = changed
			mouse.reset.BackgroundTransparency = if changed then 0 else 0.62
			mouse.reset.TextTransparency = if changed then 0 else 0.62
		end
	end
end

return Rendering
