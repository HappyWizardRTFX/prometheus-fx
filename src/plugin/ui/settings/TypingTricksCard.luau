--!strict
-- Shows what can be typed into number fields.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Cards = require(script.Parent.Parent.SettingsCards)
local Context = require(script.Parent.Context)

local TypingTricksCard = {}

-- Creates the card.
function TypingTricksCard.create(window: Context.Context)
	local tricks = window.card("Keys", "TypingTricks", 154)
	Cards.label(tricks, "Typing tricks", 5)
	local trickPictures: { Frame } = {}
	local function showTricks(on: boolean)
		if not on then
			for _, item in trickPictures do
				item:Destroy()
			end

			table.clear(trickPictures)
			return
		end

		if #trickPictures > 0 then
			return
		end

		for i, expr in { "+2", "--2", "*2", "/2", "-x", "15" } do
			local value = require(script.Parent.Parent.Parent.editor.Arithmetic).evaluate(expr, 10)

			local row = Gui.frame(tricks, {
				Name = "Example" .. i,
				Position = UDim2.new((i - 1) % 2 * 0.5, 6, 0, 29 + math.floor((i - 1) / 2) * 29),
				Size = UDim2.new(0.5, -12, 0, 25),
				BackgroundColor3 = Gui.tint("insetField", Gui.colors.canvas),
				ZIndex = 93,
			})
			table.insert(trickPictures, row)

			Gui.corner(row, 4)
			Gui.label(row, {
				Text = "10 · type " .. expr,
				TextSize = 10,
				Position = UDim2.fromOffset(3, 0),
				Size = UDim2.new(1, -46, 1, 0),
				ZIndex = 94,
			})

			local equals = Icons.mount(row, "EqualsSign", Gui.colors.muted, 14)
			equals.Position = UDim2.new(1, -32, 0.5, 0)

			Gui.label(row, {
				Name = "Result",
				Text = tostring(value),
				TextSize = 10,
				Position = UDim2.new(1, -22, 0, 0),
				Size = UDim2.fromOffset(22, 25),
				ZIndex = 94,
			})
		end
	end
	window.showTricks = showTricks

	Cards.label(tricks, "Live input · Esc cancels", 121)
end

return TypingTricksCard
