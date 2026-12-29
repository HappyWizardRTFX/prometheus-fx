--!strict
local Gui = require(script.Parent.Gui)
local Layout = require(script.Parent.PanelLayout)

local Rows = {}
function Rows.new(
	root: GuiObject,
	toolbar: Frame,
	notice: Frame,
	life: Frame,
	graph: Frame,
	result: Frame,
	shape: Frame,
	inspector: Frame,
	lighting: Frame
)
	local content =
		Gui.frame(root, { Name = "WorkspaceRows", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })

	local flow = Instance.new("UIListLayout")
	flow.SortOrder, flow.HorizontalAlignment, flow.Parent =
		Enum.SortOrder.LayoutOrder, Enum.HorizontalAlignment.Center, content

	local noticeSlot =
		Gui.frame(content, { Name = "NoticeRow", Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1 })

	local inspectorSlot = Gui.frame(content, {
		Name = "InspectorRow",
		Size = UDim2.fromScale(1, 0),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
	})

	local space = Gui.frame(content, {
		Name = "InspectorGap",
		Size = UDim2.new(1, 0, 0, Layout.inspectorGap),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
	})
	for order, row in { toolbar, noticeSlot, life, graph, result, shape, space, inspectorSlot, lighting } do
		row.Parent, row.LayoutOrder = content, order
	end

	notice.Parent, notice.Position = noticeSlot, UDim2.fromOffset(10, 0)
	inspector.Parent, inspector.Position = inspectorSlot, UDim2.fromOffset(8, 0)
	local normal: { [Frame]: { position: UDim2, size: UDim2, visible: boolean } }? = nil

	return {
		root = content,
		notice = noticeSlot,
		fields = inspectorSlot,

		setSmall = function(active: boolean)
			if active and not normal then
				local state = {}

				for _, item in
					{
						toolbar,
						noticeSlot,
						notice,
						life,
						graph,
						result,
						shape,
						space,
						inspectorSlot,
						inspector,
						lighting,
					}
				do
					state[item] = { position = item.Position, size = item.Size, visible = item.Visible }
				end

				normal = state
				flow.Parent = nil
				space.Visible = false
			elseif not active and normal then
				for item, state in normal do
					item.Position, item.Size, item.Visible = state.position, state.size, state.visible
				end

				normal = nil
				flow.Parent = content
			end
		end,

		apply = function(reserve: number, noticeHeight: number, inspectorHeight: number)
			content.Size = UDim2.new(1, 0, 1, -reserve)
			noticeSlot.Visible, noticeSlot.Size = notice.Visible, UDim2.new(1, 0, 0, noticeHeight)
			inspectorSlot.Visible, space.Visible = inspector.Visible, inspector.Visible
			inspectorSlot.Size = UDim2.new(1, 0, 0, inspectorHeight)
		end,
	}
end

return Rows
