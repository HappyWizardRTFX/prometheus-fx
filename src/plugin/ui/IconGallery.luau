--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Masks = require(script.Parent.IconMasks)

local data: { [string]: { [number]: string } } = Masks.data :: any

local Scope = require(script.Parent.Scope)
local Styles = require(script.Parent.GraphStyle)

local Gallery = {}
function Gallery.new(parent: Frame, scope: Scope.Scope)
	local frame = Gui.scroller(parent, {
		Name = "IconGallery",
		Position = UDim2.fromOffset(8, 28),
		Size = UDim2.new(1, -16, 1, -36),
		CanvasSize = UDim2.new(),
		BackgroundTransparency = 1,
		ZIndex = parent.ZIndex + 1,
	})

	local entries: { { kind: string, size: number } } = {}

	for kind, sizes in data do
		for size in sizes do
			table.insert(entries, { kind = kind, size = size })
		end
	end

	table.sort(entries, function(a, b)
		return if a.kind == b.kind then a.size < b.size else a.kind < b.kind
	end)

	local cells: { [number]: Frame } = {}
	local visible, columns, closed = false, 0, false

	local function clear()
		for index, cell in cells do
			cell:Destroy()
			cells[index] = nil
		end
	end

	local function render()
		if closed or not visible then
			clear()
			return
		end

		local width = math.max(1, PanelScale.logicalSize(frame).X - 8)
		local nextColumns = math.max(1, math.floor(width / 144))
		if columns ~= nextColumns then
			clear()
			columns = nextColumns
		end

		local rowHeight = 70
		frame.CanvasSize = UDim2.fromOffset(0, math.ceil(#entries / columns) * rowHeight)
		local firstRow = math.max(0, math.floor(PanelScale.canvasPosition(frame).Y / rowHeight) - 1)
		local lastRow = firstRow + math.ceil(math.max(1, PanelScale.logicalSize(frame).Y) / rowHeight) + 2
		local first, last = firstRow * columns + 1, math.min(#entries, (lastRow + 1) * columns)

		for index, cell in cells do
			if index < first or index > last then
				cell:Destroy()
				cells[index] = nil
			end
		end

		for index = first, last do
			if cells[index] then
				continue
			end

			local entry = entries[index]
			local cell = Gui.frame(frame, {
				Name = entry.kind .. tostring(entry.size),
				BackgroundTransparency = 1,
				Position = UDim2.fromOffset(
					((index - 1) % columns) * width / columns,
					math.floor((index - 1) / columns) * rowHeight
				),
				Size = UDim2.fromOffset(width / columns, rowHeight),
				ZIndex = frame.ZIndex + 1,
			})
			cells[index] = cell

			Gui.label(cell, {
				Text = entry.kind .. " " .. tostring(entry.size),
				TextSize = 10,
				Size = UDim2.new(1, -8, 0, 18),
				ZIndex = cell.ZIndex + 1,
			})

			for column = 0, 1 do
				local tile = Gui.frame(cell, {
					Name = if column == 0 then "Dark" else "Light",
					Position = UDim2.fromOffset(4 + column * 48, 22),
					Size = UDim2.fromOffset(42, 42),
					BackgroundColor3 = if column == 0 then Gui.colors.canvas else Styles.get("Light").canvas,
					ZIndex = cell.ZIndex + 1,
				})

				Icons.mount(
					tile,
					entry.kind,
					if column == 0 then Gui.colors.text else Styles.get("Light").point,
					entry.size
				)
			end
		end
	end

	scope:track(frame:GetPropertyChangedSignal("CanvasPosition"):Connect(render))
	scope:track(frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(render))

	scope:addCleanup(function()
		closed = true
		clear()
	end)

	return {
		frame = frame,

		setVisible = function(value: boolean)
			visible = value
			render()
		end,

		render = render,
		count = #entries,
	}
end

return Gallery
