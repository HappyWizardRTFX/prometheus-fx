--!strict
-- Native row layout. Owners set row visibility/size, never a following row's Y.
local Flow = {}
function Flow.attach(root: GuiObject, gap: number): UIListLayout
	root.AutomaticSize = Enum.AutomaticSize.Y
	local rows = Instance.new("UIListLayout")
	rows.Name = "Rows"
	rows.SortOrder = Enum.SortOrder.LayoutOrder
	rows.Padding = UDim.new(0, gap)
	rows.Parent = root

	return rows
end

return Flow
