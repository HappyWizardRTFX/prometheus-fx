--!strict
-- L18 content painter for Tooltip. Ownership, delay and placement stay in Tooltip.
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Scale = require(script.Parent.PanelScale)
local Content = require(script.Parent.HelpContent)
local Cards = require(script.Parent.SettingsCards)
local Text = game:GetService("TextService")

local View = {}
function View.new(body: Frame, scope: Scope.Scope, changed: () -> ())
	local style = Content.style
	local base = body.ZIndex
	local title = Gui.label(body, {
		Name = "Text",
		TextXAlignment = Enum.TextXAlignment.Left,
		TextYAlignment = Enum.TextYAlignment.Top,
		TextWrapped = true,
		TextColor3 = Gui.colors.text,
		TextTruncate = Enum.TextTruncate.None,
		Interactable = false,
		ZIndex = base + 3,
	})
	Cards.masterTextSize(title, style.titleSize, 11)

	local family = Font.fromEnum(Enum.Font.Gotham).Family
	title.FontFace = Font.new(family, Enum.FontWeight.SemiBold)

	local scroll = Gui.scroller(body, {
		Name = "Content",
		BackgroundTransparency = 1,
		BorderSizePixel = 0,
		ScrollBarThickness = 3,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(),
		Active = false,
		ScrollingEnabled = false,
		ZIndex = base + 2,
	})
	local rows = Gui.frame(scroll, { Name = "Rows", BackgroundTransparency = 1, ZIndex = base + 2 })

	local paragraphs: { TextLabel } = {}
	local rowViews: { { root: Frame, combo: TextLabel, result: TextLabel } } = {}
	local ready: { [TextLabel]: string } = setmetatable({}, { __mode = "k" }) :: any
	local painting = false
	local function watch(label: TextLabel)
		scope:track(label:GetPropertyChangedSignal("TextBounds"):Connect(function()
			ready[label] = label.Text

			if not painting and body.Visible then
				changed()
			end
		end))
	end

	watch(title)

	local function label(parent: GuiObject, name: string, combo: boolean?): TextLabel
		local object = Gui.label(parent, {
			Name = name,
			RichText = false,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextColor3 = if combo then Gui.colors.accent else Gui.colors.text,
			TextTruncate = Enum.TextTruncate.None,
			Interactable = false,
			ZIndex = base + 3,
		})
		Cards.masterTextSize(object, style.bodySize)

		object.FontFace =
			Font.new(family, if combo then Enum.FontWeight.SemiBold else Enum.FontWeight.Regular)
		watch(object)

		return object
	end

	local function height(object: TextLabel, value: string, width: number, minimum: number): number
		local plain = value:gsub("%*%*", "")
		local factor = Scale.scaleOf(object)
		local estimate = Text:GetTextSize(
			plain,
			math.ceil(object.TextSize * factor),
			if object == title then Enum.Font.GothamMedium else Enum.Font.Gotham,
			Vector2.new(math.max(1, math.floor(width * factor + 1e-5)), 10000)
		).Y / factor

		local measured = if ready[object] == object.Text
			then object.TextBounds.Y / math.max(0.01, Scale.scaleOf(object))
			else 0

		return math.max(minimum, math.ceil(estimate) + 1, math.ceil(measured) + 1)
	end

	local function paragraph(index: number): TextLabel
		if not paragraphs[index] then
			paragraphs[index] = label(scroll, "Paragraph" .. index)
		end

		return paragraphs[index]
	end

	local function render(
		model: Content.Model,
		width: number,
		maximumHeight: number,
		shortcut: boolean?
	): Vector2
		painting = true
		local newTitle = title.Text ~= model.title
		title.Text = model.title

		local inner = math.max(1, width - style.padding * 2)
		local titleHeight, inset = 0, 4
		local widthLimit = inner

		if shortcut then
			-- Measure the current chord at the panel's scale. An old wrapped title
			-- must never determine the next button's width.
			local scale = Scale.scaleOf(title)
			local estimate = Text:GetTextSize(
				model.title,
				math.round(title.TextSize * scale),
				Enum.Font.GothamBold,
				Vector2.new(10000, 10000)
			) / scale
			local wrap = estimate.X > inner
			local fresh = newTitle or title.TextWrapped ~= wrap

			title.TextWrapped = wrap

			if fresh then
				-- Two different chords can have identical bounds and fire no change signal.
				changed()
			end

			if wrap and (fresh or title.TextBounds.X == 0) then
				titleHeight = height(title, model.title, inner, 1)
			else
				local bounds = if fresh or title.TextBounds.X == 0 then estimate else title.TextBounds / scale
				inner = math.min(inner, bounds.X)
				width = inner + style.padding * 2
				titleHeight = bounds.Y
			end

			inset = style.padding
		else
			title.TextWrapped = true
			titleHeight = height(title, model.title, inner, 14)
		end

		title.TextYAlignment = Enum.TextYAlignment.Center

		-- At 110%, a 41 px bound can round to a 40.999996 px label. Give the
		-- centered label room on both sides without enlarging the measured body.
		-- Never let that room change the line breaks at the wrapping limit.
		local xInset = if shortcut and inner + 2 <= widthLimit then style.padding - 1 else style.padding
		local yInset = if shortcut then inset - 1 else inset
		title.Position = UDim2.fromOffset(xInset, yInset)
		title.Size = if shortcut
			then UDim2.new(1, -2 * xInset, 1, -2 * yInset)
			else UDim2.fromOffset(inner, titleHeight)

		local y = 0

		for i, item in model.paragraphs do
			local object = paragraph(i)
			object.RichText = not item.literal
			object.Text = if item.literal then item.text else Content.rich(item.text)
			local h = height(object, item.text, inner, style.lineHeight)
			object.Position, object.Size, object.Visible =
				UDim2.fromOffset(0, y), UDim2.fromOffset(inner, h), true

			y += h + style.paragraphGap
		end

		local rowY = 0
		rows.Position = UDim2.fromOffset(0, y)
		for i, item in model.rows do
			if not rowViews[i] then
				local root =
					Gui.frame(rows, { Name = "Row" .. i, BackgroundTransparency = 1, ZIndex = base + 2 })

				rowViews[i] =
					{ root = root, combo = label(root, "Combo", true), result = label(root, "Result") }
			end

			local row = rowViews[i]
			row.combo.Text, row.result.Text = item.combo, item.result
			local first = math.max(1, math.floor(inner * 0.36))
			local second = math.max(1, inner - first - 6)
			local h = math.max(
				height(row.combo, item.combo, first, style.lineHeight),
				height(row.result, item.result, second, style.lineHeight)
			)

			row.root.Position, row.root.Size, row.root.Visible =
				UDim2.fromOffset(0, rowY), UDim2.fromOffset(inner, h), true
			row.combo.Position, row.combo.Size = UDim2.fromOffset(0, 0), UDim2.fromOffset(first, h)
			row.result.Position, row.result.Size = UDim2.fromOffset(first + 6, 0), UDim2.fromOffset(second, h)
			rowY += h
		end

		rows.Size = UDim2.fromOffset(inner, rowY)
		y += rowY
		local used = #model.paragraphs

		if model.footer then
			used += 1
			local object = paragraph(used)
			object.RichText, object.Text = false, model.footer
			local h = height(object, model.footer, inner, style.lineHeight)
			object.Position, object.Size, object.Visible =
				UDim2.fromOffset(0, y + 5), UDim2.fromOffset(inner, h), true

			y += h + 5
		end

		for i = used + 1, #paragraphs do
			paragraphs[i].Visible = false
		end

		for i = #model.rows + 1, #rowViews do
			rowViews[i].root.Visible = false
		end

		if #model.paragraphs > 0 and #model.rows == 0 and not model.footer then
			y -= style.paragraphGap
		end

		local top = titleHeight + (if y > 0 then 8 else 0)
		local fullHeight = top + y + (if y > 0 then 6 else 2 * inset)
		local totalHeight = math.max(22, math.min(maximumHeight, fullHeight))
		scroll.Position, scroll.Size =
			UDim2.fromOffset(style.padding, top), UDim2.fromOffset(inner, math.max(1, totalHeight - top - 6))
		scroll.CanvasSize = UDim2.fromOffset(0, y)
		scroll.ScrollingEnabled, scroll.Active = fullHeight > totalHeight, fullHeight > totalHeight
		scroll.Visible = y > 0

		painting = false
		return Vector2.new(width, totalHeight)
	end

	return { title = title, scroll = scroll, rows = rows, render = render }
end

return View
