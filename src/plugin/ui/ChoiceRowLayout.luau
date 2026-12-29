--!strict
local Gui = require(script.Parent.Gui)
local RowFlow = require(script.Parent.RowFlow)

local Flow = {}
-- Preserve the existing card's horizontal geometry and bottom padding; its
-- heading grows to contain the real example target before choices begin.
function Flow.attach(card: Frame, choices: { TextButton }, top: number, baseHeight: number)
	local headingHeight, choiceHeight = top, 0
	local members: { [GuiObject]: boolean } = {}

	for _, button in choices do
		members[button] = true
		choiceHeight = math.max(choiceHeight, button.Size.Y.Offset)
	end

	local headingItems: { GuiObject } = {}

	for _, node in card:GetChildren() do
		if node:IsA("GuiObject") and not members[node] then
			table.insert(headingItems, node)
			headingHeight = math.max(
				headingHeight,
				node.Position.Y.Offset + (1 - node.AnchorPoint.Y) * node.Size.Y.Offset
			)
		end
	end

	local rows = RowFlow.attach(card, 0)
	rows.HorizontalAlignment = Enum.HorizontalAlignment.Center

	local heading = Gui.frame(card, {
		Name = "HeadingRow",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, headingHeight),
		LayoutOrder = 1,
	})

	for _, node in headingItems do
		node.Parent = heading
	end

	local options = Gui.frame(card, {
		Name = "ChoiceRow",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, -12, 0, choiceHeight),
		LayoutOrder = 2,
	})

	local horizontal = Instance.new("UIListLayout")
	horizontal.FillDirection, horizontal.SortOrder = Enum.FillDirection.Horizontal, Enum.SortOrder.LayoutOrder
	horizontal.Padding, horizontal.Parent = UDim.new(0, 12), options

	for index, button in choices do
		button.Parent, button.LayoutOrder = options, index
		button.Size = UDim2.new(1 / #choices, -12 + 12 / #choices, 0, button.Size.Y.Offset)
	end

	Gui.frame(card, {
		Name = "BottomPadding",
		BackgroundTransparency = 1,
		Size = UDim2.new(1, 0, 0, math.max(0, baseHeight - top - choiceHeight)),
		LayoutOrder = 3,
	})
end

return Flow
