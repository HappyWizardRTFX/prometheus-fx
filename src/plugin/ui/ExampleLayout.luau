--!strict
-- PFX-FINAL R406 removes outer arrows; P078 frame/reflow rules remain.
local Layout = {}

export type Item = { kind: string, id: string?, caption: string? }

export type Slot = {
	id: string,
	x: number,
	y: number,
	scale: number,
	captionHeight: number,
	arrow: boolean,
	arrowX: number,
	arrowY: number,
}

function Layout.calculate(items: { Item }, width: number, captionHeight: (string, number) -> number)
	local available = math.max(1, width)
	local scale = if available >= 200 then 1 else math.max(0.7, available / 200)
	local slots: { Slot } = {}
	local dividers: { number } = {}
	local y, x, rowHeight, inRow = 0, 0, 0, 0

	for _, item in items do
		if item.kind == "row" then
			if inRow > 0 then
				y += rowHeight + 10
			end

			table.insert(dividers, y)
			y += 9
			x, rowHeight, inRow = 0, 0, 0
		else
			local gap = if inRow > 0 then 20 * scale else 0
			if inRow > 0 and x + gap + 200 * scale > available + 1e-4 then
				y += rowHeight + 10
				x, rowHeight, inRow = 0, 0, 0
				gap = 0
			end

			x += gap
			local h = captionHeight(item.caption or "", scale)
			table.insert(slots, {
				id = assert(item.id, "ExampleLayout: item.id"),
				x = x,
				y = y,
				scale = scale,
				captionHeight = h,
				arrow = false,
				arrowX = 0,
				arrowY = 0,
			})

			x += 200 * scale
			rowHeight = math.max(rowHeight, (120 + 4 + h) * scale)
			inRow += 1
		end
	end

	return { slots = slots, dividers = dividers, width = available, height = y + rowHeight, scale = scale }
end

return Layout
