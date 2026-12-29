--!strict
local Gui = require(script.Parent.Gui)
local Colors = require(script.Parent.DesignTokens).colors
local Icons = require(script.Parent.Icons)

local Pictures = {}
function Pictures.new(buttons: { [string]: TextButton })
	local roots: { [string]: Frame } = {}
	local outlines: { [string]: UIStroke } = {}
	local function clear()
		for _, root in roots do
			root:Destroy()
		end

		table.clear(roots)
		table.clear(outlines)
	end

	local function show(enabled: boolean, selected: string)
		if not enabled then
			clear()
			return
		end

		for name, b in buttons do
			if not roots[name] then
				local picture = Gui.frame(b, {
					Name = "LayoutPicture",
					Position = UDim2.fromOffset(0, 0),
					Size = UDim2.fromScale(1, 1),
					BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
					ZIndex = b.ZIndex + 1,
				})
				Gui.corner(picture, 6)

				outlines[name] = Gui.stroke(picture, Gui.tint("border", Gui.colors.border))
				roots[name] = picture

				local label = Gui.label(picture, {
					Name = "Caption",
					Text = name,
					TextSize = 10,
					TextXAlignment = Enum.TextXAlignment.Center,
					Position = UDim2.new(0, 0, 1, -19),
					Size = UDim2.new(1, 0, 0, 18),
					ZIndex = b.ZIndex + 3,
				})
				label.Interactable = false

				if name == "Cards" then
					local modes = Gui.frame(picture, {
						Name = "Modes",
						Position = UDim2.fromOffset(9, 6),
						Size = UDim2.new(1, -18, 0, 21),
						BackgroundTransparency = 1,
						ZIndex = b.ZIndex + 2,
					})

					for i, choice in
						{
							{ name = "ModeStream", kind = "ModeStream", color = Gui.colors.text },
							{ name = "ModeBurst", kind = "ModeBurst", color = Gui.colors.curve },
							{ name = "ModeBoth", kind = "CardBoth", color = Gui.colors.muted },
						}
					do
						local index = i - 1
						local tile = Gui.frame(modes, {
							Name = choice.name,
							Position = UDim2.new(index / 3, index, 0, 0),
							Size = UDim2.new(1 / 3, -2, 1, 0),
							BackgroundColor3 = if index == 0
								then Gui.tint("selection", Colors.selFill)
								else Gui.tint("cardFill", Colors.cardFill),
							ZIndex = b.ZIndex + 2,
						})
						Gui.corner(tile, 3)

						if index == 0 then
							Gui.stroke(tile, Gui.tint("selStroke", Colors.selStroke, nil, true))
						end

						local icon = Icons.mount(tile, choice.kind, choice.color, 14)
						icon.Position = UDim2.fromScale(0.5, 0.5)
						icon.ZIndex = b.ZIndex + 3
					end

					local life = Gui.frame(picture, {
						Name = "Life",
						Position = UDim2.fromOffset(9, 30),
						Size = UDim2.new(1, -18, 0, 12),
						BackgroundColor3 = Gui.tint("insetField", Gui.colors.canvas),
						ZIndex = b.ZIndex + 2,
					})
					Gui.corner(life, 3)

					Gui.label(life, {
						Text = "Life",
						TextSize = 10,
						TextColor3 = Gui.colors.dim,
						Position = UDim2.fromOffset(4, 0),
						Size = UDim2.fromScale(0.6, 1),
						ZIndex = b.ZIndex + 3,
						Interactable = false,
					})

					local value = Gui.frame(life, {
						Name = "Value",
						Position = UDim2.new(1, -24, 0.5, -2),
						Size = UDim2.fromOffset(20, 4),
						BackgroundColor3 = Gui.colors.dim,
						ZIndex = b.ZIndex + 3,
					})
					Gui.corner(value, 2)
				else
					for i = 1, 3 do
						local row = Gui.frame(picture, {
							Name = "Track" .. i,
							Position = UDim2.fromOffset(9, 6 + (i - 1) * 12),
							Size = UDim2.new(1, -18, 0, 12),
							BackgroundColor3 = Gui.tint("insetField", Gui.colors.canvas),
							ZIndex = b.ZIndex + 2,
						})

						if i > 1 then
							Gui.frame(row, {
								Name = "Divider",
								Size = UDim2.new(1, 0, 0, 1),
								BackgroundColor3 = Gui.tint("divider", Gui.colors.border),
								ZIndex = b.ZIndex + 3,
							})
						end

						Gui.label(row, {
							Text = tostring(i),
							TextSize = 10,
							Position = UDim2.fromOffset(4, 0),
							Size = UDim2.fromScale(0.6, 1),
							ZIndex = b.ZIndex + 3,
						})
					end
				end
			end

			local stroke = outlines[name]
			stroke.Thickness = if name == selected then 2 else 1
			Gui.paint(
				stroke,
				"Color",
				if name == selected
					then Gui.tint("selectedStroke", Gui.colors.accent)
					else Gui.tint("border", Gui.colors.border)
			)
		end
	end

	return { show = show, clear = clear }
end

return Pictures
