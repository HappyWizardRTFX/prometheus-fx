--!strict
-- Preserve the existing R313 Bump drawing; it has no replacement raster master.
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Drawing = require(script.Parent.SettingsExampleFrames)
local Placement = require(script.Parent.PopoverPlacement)

local Popup = {}
function Popup.new(settingsFrame: Frame, anchor: TextButton, life: Scope.Scope, prefs: any)
	local id, spec = "Bump", Drawing.specs.Bump
	local panel = Gui.frame(settingsFrame, {
		Name = "SettingExample",
		Active = true,
		InputSink = Enum.InputSink.All,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ClipsDescendants = true,
		ZIndex = 111,
	})

	life:own(panel)
	Gui.corner(panel, 6)
	Gui.stroke(panel, Gui.tint("border", Gui.colors.border))

	local title = Gui.label(panel, {
		Name = "Title",
		Text = spec.title,
		Position = UDim2.fromOffset(9, 5),
		Size = UDim2.new(1, -18, 0, 23),
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		ZIndex = 113,
	})

	local footer = Gui.label(panel, {
		Name = "Caption",
		Text = spec.caption,
		Position = UDim2.new(0, 9, 1, -36),
		Size = UDim2.new(1, -18, 0, 32),
		TextWrapped = true,
		TextSize = 10,
		ZIndex = 113,
	})

	local function place()
		local area = PanelScale.logicalSize(settingsFrame)
		local p = PanelScale.logicalPosition(anchor, settingsFrame)
		local sz = PanelScale.logicalSize(anchor, settingsFrame)
		local rect = Placement.calculate(
			area,
			{ x = p.X, y = p.Y, width = sz.X, height = sz.Y },
			Vector2.new(290, 140)
		)

		panel.Position, panel.Size =
			UDim2.fromOffset(rect.x, rect.y), UDim2.fromOffset(rect.width, rect.height)
	end

	place()
	local width = panel.Size.X.Offset
	local choice = Drawing.selected(id, prefs)

	if id == "KeepRange" then
		footer.Text = if choice == "true"
			then "The curve stops at the limit and goes flat."
			else "The curve can go past the limit."
	end

	local sample: ImageLabel? = nil
	local slot = math.max(1, math.floor((width - 16) / #spec.variants))

	for i, variant in spec.variants do
		local card = Gui.frame(panel, {
			Name = "Frame" .. i,
			Position = UDim2.fromOffset(7 + (i - 1) * slot, 31),
			Size = UDim2.fromOffset(slot - 4, 60),
			BackgroundColor3 = Gui.tint("canvas", Gui.colors.canvas),
			ClipsDescendants = true,
			Interactable = false,
			ZIndex = 113,
		})

		local picked = variant[1] == choice
		card:SetAttribute("Selected", picked)
		card:SetAttribute("Variant", variant[1])
		Drawing.draw(card, id, variant[1], slot - 4, prefs, sample)
		Drawing.label(card, "Variant", variant[2], 0, 41, slot - 4, 16)

		if picked then
			local top = card.ZIndex

			for _, node in card:GetDescendants() do
				if node:IsA("GuiObject") then
					top = math.max(top, node.ZIndex)
				end
			end

			local border = Gui.frame(card, {
				Name = "SelectionBorder",
				Size = UDim2.fromScale(1, 1),
				BackgroundTransparency = 1,
				Interactable = false,
				ZIndex = top + 1,
			})
			local stroke = Gui.stroke(border, Gui.tint("accent", Gui.colors.accent, nil, true), 1)
			stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner
		end
	end

	life:track(anchor:GetPropertyChangedSignal("AbsolutePosition"):Connect(place))
	life:track(settingsFrame:GetPropertyChangedSignal("AbsoluteSize"):Connect(place))

	title.Interactable, footer.Interactable = false, false
	return { panel = panel, place = place }
end

return Popup
