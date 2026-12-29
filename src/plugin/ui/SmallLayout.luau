--!strict
local TextService = game:GetService("TextService")
local Layout = require(script.Parent.PanelLayout)
local Fit = require(script.Parent.PresetRowFit)

local Small = {}
Small.gutter = 6
Small.tabHeight = 32
Small.captionWidth = math.max(
	TextService:GetTextSize("Time", 10, Enum.Font.Gotham, Vector2.new(1000, 20)).X,
	TextService:GetTextSize("Value", 10, Enum.Font.Gotham, Vector2.new(1000, 20)).X,
	TextService:GetTextSize("Envelope", 10, Enum.Font.Gotham, Vector2.new(1000, 20)).X
)

function Small.toolbar(
	width: number,
	count: number,
	toolCount: number,
	color: boolean,
	brightness: boolean,
	previous: Fit.Row?
)
	local leading = if color or brightness then 66 else 0
	local besideModes = width - 14 - leading
	local belowModes = leading > 0 and besideModes < 30
	local toolSpace = if belowModes then width - 14 else besideModes
	local columns = math.min(toolCount, math.max(1, math.floor(toolSpace / 30)))
	local toolWidth, toolHeight = columns * 30 - 2, math.ceil(toolCount / columns) * 30 - 2
	local fit = Fit.calculate(width, count, toolWidth, previous, leading)
	local toolY = if belowModes or (fit.wrapped and not brightness) then 40 else 8
	local presetY = if brightness and (fit.wrapped or belowModes) then toolY + toolHeight + 6 else 8

	return {
		fit = fit,
		columns = columns,
		toolWidth = toolWidth,
		toolHeight = toolHeight,
		toolY = toolY,
		presetY = presetY,
		bottom = math.max(toolY + toolHeight, presetY + 24) + 6,
	}
end

function Small.normalWorks(
	width: number,
	height: number,
	rail: number,
	count: number,
	inspector: number?,
	reserve: number
): boolean
	width, height = width - rail, height - Small.tabHeight
	local ordinary = Small.toolbar(width, count, 4, false, false, nil)
	local layout = Layout.calculate(width, height, inspector, reserve, { toolbarHeight = ordinary.bottom })

	return layout.drawable and layout.inspector > 0
end

function Small.rows(
	width: number,
	viewport: number,
	reserve: number,
	color: boolean,
	notice: boolean,
	modeRow: boolean
)
	local fieldWidth = (width - 18) / 3
	local stacked = fieldWidth < Small.captionWidth
	local fields = if color then 0 elseif stacked then 72 else 40
	local toolsY = 4
	local fixed = toolsY + 24 + 4 + (if notice then 28 else 0) + (if modeRow then 28 else 0)
	local scrolls = viewport < fixed + reserve + 80 + fields + 8
	local graph = if scrolls
		then math.max(80, viewport - fixed - reserve - 12)
		else viewport - fixed - reserve - fields - 8

	return {
		toolsY = toolsY,
		fixed = fixed,
		fieldWidth = fieldWidth,
		stacked = stacked,
		fields = fields,
		graph = graph,
		content = fixed + graph + reserve + fields + 8,
	}
end

return Small
