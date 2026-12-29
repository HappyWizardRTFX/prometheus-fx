--!strict
local Layout = {}

export type Result = {
	position: Vector2,
	size: Vector2,
	suspended: boolean,
	innerWidth: number,
	contentHeight: number,
	headerY: number,
	editorY: number,
	editorHeight: number,
	listY: number,
	listHeight: number,
	hintY: number,
	hintHeight: number,
	messageY: number,
	messageHeight: number,
	dividerY: number,
	modesY: number,
	modeColumns: number,
	modesHeight: number,
	captionY: number,
	captionHeight: number,
}

function Layout.calculate(
	viewport: Vector2,
	anchor: Vector2,
	count: number,
	editor: string?,
	firstHint: boolean,
	messageHeight: number,
	captionHeight: number
): Result
	local width = math.max(1, math.min(240, viewport.X - 8))
	local inner = math.max(1, width - 10)
	local columns = if inner >= 105 then 4 elseif inner >= 51 then 2 else 1
	local modeRows = math.ceil(4 / columns)
	local modeHeight = modeRows * 26 + (modeRows - 1) * 3

	local editHeight = if editor == "Save"
		then (if inner >= 52 then 64 else 90)
		elseif editor == "Rename" then 40
		else 0

	local hintHeight = if firstHint then 26 else 0
	local caption = math.max(14, captionHeight)
	local message = math.clamp(messageHeight, 0, 96)
	local fixed = 10 + 24 + editHeight + hintHeight + message + 7 + modeHeight + 3 + caption
	local wantedList = math.min(10, math.max(1, count)) * 24
	local maximum = math.max(1, viewport.Y - 8)
	local height = math.min(maximum, fixed + wantedList)
	local listHeight = math.max(24, math.min(wantedList, height - fixed))
	local modesY = 5
	local captionY = modesY + modeHeight + 3
	local dividerY = captionY + caption + 3
	local headerY = dividerY + 4
	local editorY = headerY + 24
	local listY = editorY + editHeight
	local hintY = listY + listHeight
	local messageY = hintY + hintHeight
	local content = messageY + message + 5

	local x = if anchor.X <= 44 then 4 else math.clamp(anchor.X, 4, math.max(4, viewport.X - width - 4))
	local above = anchor.Y - height - 4
	local below = anchor.Y + 32
	local maxY = math.max(4, viewport.Y - height - 4)
	local y = if above >= 4
		then above
		elseif below <= maxY then below
		elseif anchor.Y < viewport.Y / 2 then maxY
		else 4

	return {
		position = Vector2.new(
			math.min(x, math.max(0, viewport.X - width)),
			math.min(y, math.max(0, viewport.Y - height))
		),
		size = Vector2.new(width, height),
		suspended = inner < 24 or viewport.Y <= 8,
		innerWidth = inner,
		contentHeight = content,
		headerY = headerY,
		editorY = editorY,
		editorHeight = editHeight,
		listY = listY,
		listHeight = listHeight,
		hintY = hintY,
		hintHeight = hintHeight,
		messageY = messageY,
		messageHeight = message,
		dividerY = dividerY,
		modesY = modesY,
		modeColumns = columns,
		modesHeight = modeHeight,
		captionY = captionY,
		captionHeight = caption,
	}
end

return Layout
