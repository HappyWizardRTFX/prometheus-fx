--!strict
local Layout = { inspectorGap = 0, fieldTop = 19, fieldBottom = 10, shapeHeight = 26, graphBottom = 10 }

export type Options = { color: boolean?, templates: number?, notice: boolean?, toolbarHeight: number? }

function Layout.trailingSlot(count: number, columns: number, pitch: number, width: number, scrolling: boolean)
	local column = if count > 0 and count % columns == 0 then columns else count % columns
	local x = column * pitch + (pitch - 24) / 2
	local y = math.max(0, math.ceil(count / columns) - 1) * pitch + (pitch - 24) / 2

	return x, y, math.clamp(width - x - (if scrolling then 4 else 0), 0, 24)
end

function Layout.calculate(
	width: number,
	height: number,
	inspectorHeight: number?,
	reservedHeight: number?,
	options: Options?
)
	width, height = math.max(0, width), math.max(0, height)
	local color = options ~= nil and options.color == true
	local count = if color then 0 else math.max(0, if options then options.templates or 11 else 11)
	local available = math.max(0, width - 30)
	local toolCount = if color then 4 else 5
	local toolPitch = 30
	local toolColumns = math.min(toolCount, math.max(1, math.floor((available + 2) / toolPitch)))
	local toolWidth = toolColumns * toolPitch - 2
	local toolHeight = math.ceil(toolCount / toolColumns) * toolPitch - 2
	local beside = count > 0 and available - toolWidth - 8 >= 56
	local templateWidth = if beside then available - toolWidth - 8 else available

	-- Keep real buttons at24px and reserve room for defaults plus a spare slot
	-- when the panel can accommodate them. The spare never creates a row.
	local templatePitch = math.clamp(templateWidth / 13, 24, 26)
	local columns = math.max(1, math.floor(templateWidth / templatePitch + 1e-6))
	local rows = if count > 0 then math.ceil(count / columns) else 0
	if rows > 2 then
		columns = math.max(1, math.floor(math.max(0, templateWidth - 4) / templatePitch))
		rows = math.ceil(count / columns)
	end

	local templateHeight = math.min(2, rows) * templatePitch
	local emptyX, emptyY, emptyWidth =
		Layout.trailingSlot(count, columns, templatePitch, templateWidth, rows > 2)

	local templateY = if beside then 8 else 8 + toolHeight + 8
	local header = 8
		+ (if beside
			then math.max(toolHeight, templateHeight)
			else toolHeight + (if rows > 0 then 8 + templateHeight else 0))
		+ 6
	local toolbarHeight = if options and options.toolbarHeight then options.toolbarHeight else header
	header = toolbarHeight

	local noticeHeight = if not color and options and options.notice then 28 else 0
	header += noticeHeight
	local usable = width >= 48 and height >= toolHeight + 14

	header = math.min(height, header)
	local requested = math.clamp(inspectorHeight or 72, 72, 144)
	local font = 14 + (requested - 72) / 12
	local reserved = math.max(0, reservedHeight or 0)

	-- Restore the original field heights. On compact panels the graph keeps
	-- its minimum drawable height and each field keeps room for its digits.
	local chrome = Layout.fieldTop + Layout.fieldBottom
	local availableField = height - header - reserved - 80 - Layout.inspectorGap - chrome
	local fieldHeight = math.clamp(availableField, font + 12, requested - 41)
	local inspector = if not color
			and width >= 150
			and availableField >= font + 12
		then chrome + fieldHeight
		else 0

	local graph =
		math.max(0, height - header - inspector - (if inspector > 0 then Layout.inspectorGap else 0))

	return {
		header = header,
		inspector = inspector,
		numberFont = font,
		fieldHeight = fieldHeight,
		graph = graph,
		drawable = usable and width >= 120 and graph - reserved >= 80,
		usable = usable,
		toolColumns = toolColumns,
		toolPitch = toolPitch,
		toolWidth = toolWidth,
		toolHeight = toolHeight,
		toolbarHeight = math.min(height, toolbarHeight),
		noticeY = math.min(height, toolbarHeight),
		noticeHeight = math.min(noticeHeight, math.max(0, height - toolbarHeight)),
		toolX = math.max(8, width - 20 - toolWidth),
		templateWidth = templateWidth,
		templateY = templateY,
		templateHeight = templateHeight,
		templateColumns = columns,
		templatePitch = templatePitch,
		templateCanvasHeight = rows * templatePitch,
		emptyTemplateVisible = rows > 0 and emptyWidth > 0,
		emptyTemplateX = emptyX,
		emptyTemplateY = emptyY,
		emptyTemplateWidth = emptyWidth,
	}
end

function Layout.settings(width: number, height: number, editor: boolean)
	local available = math.max(0, width - 16)
	local count = if editor then 5 else 4
	local columns = math.min(count, math.max(1, math.floor((available + 3) / 47)))
	local rows = math.ceil(count / columns)
	local tabWidth = math.max(0, math.floor((available - (columns - 1) * 3) / columns))
	local tabHeight = rows * 43 - 3
	local pageY = 38 + tabHeight + 8

	return {
		columns = columns,
		tabWidth = tabWidth,
		tabHeight = tabHeight,
		pageY = pageY,
		pageHeight = math.max(0, height - pageY - 30),
	}
end

function Layout.emitterRow(viewportHeight: number): number
	return math.round(28 + 8 * math.clamp((viewportHeight - 420) / 480, 0, 1))
end

return Layout
