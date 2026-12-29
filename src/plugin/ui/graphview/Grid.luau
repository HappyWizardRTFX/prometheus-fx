--!strict
-- Draws the grid and prepares the points.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Viewport = require(script.Parent.Parent.Viewport)
local ClassicGrid = require(script.Parent.Parent.ClassicGrid)
local CurveGrid = require(script.Parent.Parent.CurveGrid)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Grid = {}

function Grid.prepare(self: Contract.Graph, count: number)
	self.renderer:prepare(count)

	while #self.markers < count do
		local marker =
			Gui.frame(self.canvas, { Name = "Key", ZIndex = 7, AnchorPoint = Vector2.new(0.5, 0.5) })
		marker.Active = true
		marker.InputSink = Enum.InputSink.All
		self.scope:track(marker.InputBegan:Connect(function(event)
			self:press(event)
		end))

		marker.BackgroundTransparency = 1
		local visual = Gui.frame(marker, {
			Name = "Visual",
			Size = UDim2.fromScale(1, 1),
			Active = false,
			Interactable = false,
			InputSink = Enum.InputSink.None,
			ZIndex = 7,
		})
		Gui.corner(visual, 10)

		local outline = Gui.stroke(
			visual,
			Gui.tint(
				"selectedStroke",
				self.style.selected,
				{ { color = self.style.curve, minimum = 1.35 } },
				true
			),
			1.5
		)
		outline.Transparency = 1

		table.insert(self.markers, marker)
		table.insert(self.markerVisuals, visual)
		table.insert(self.markerStrokes, outline)
	end

	self.prepared = count
end

-- Whether the grid on the screen was drawn for another size.
function Grid.sizeChanged(self: Contract.Graph): boolean
	return self.gridRoot ~= PanelScale.logicalSize(self.root)
		or self.gridPlot ~= PanelScale.logicalSize(self.plot)
end

function Grid.grid(self: Contract.Graph)
	if not self.gridDirty and not self:sizeChanged() then
		return
	end

	self.gridDirty = false
	self.gridRoot, self.gridPlot = PanelScale.logicalSize(self.root), PanelScale.logicalSize(self.plot)
	local b, size, style = self.bounds, self.gridPlot :: Vector2, self.style

	-- Read once: a size read between two drawn labels makes Studio lay out the panel again.
	local rootWidth = (self.gridRoot :: Vector2).X
	if style.classic and not self.classicGrid and not self.classicGridUnavailable then
		self.classicGrid = ClassicGrid.new()
		self.classicGridUnavailable = self.classicGrid == nil
	elseif not style.classic and self.classicGrid then
		self.classicGrid.close()
		self.classicGrid = nil
	end

	Gui.paint(
		self.canvas,
		"BackgroundColor3",
		if style.classic
			then style.canvas
			else Gui.tint("canvas", style.canvas, {
				{ color = style.axisTime, minimum = 4.5 },
				{ color = style.axisValue, minimum = 4.5 },
			})
	)

	local layout = if style.gridStyle == "Open" or style.gridStyle == "Rulers"
		then CurveGrid.layout(
			self.root,
			self.canvas,
			style,
			self.classicGrid,
			Helpers.plotInset,
			Helpers.canvasRight,
			Helpers.axisGap
		)
		else nil

	local minorCount = 0

	for axis, pool in { self.xGrid, self.yGrid } do
		local low, high = if axis == 1 then b.left else b.bottom, if axis == 1 then b.right else b.top
		local pixels = if axis == 1 then size.X else size.Y
		local fixedTime = axis == 1 and self:fixedTime()
		local stride = if fixedTime and not layout then Viewport.timeLabelStride(pixels / (high - low)) else 1

		-- The Studio reference uses a sparse grid. Use readable decimal ticks
		-- and cap the value tick density as the editor grows.
		local step = if layout
			then CurveGrid.step(high - low, pixels, axis == 1, fixedTime)
			elseif fixedTime then (if style.classic then math.max(0.2, stride / 10) else 0.1)
			else Viewport.step(high - low, if style.classic then math.min(pixels, 280) else pixels)

		local tolerance = if layout then 1e-8 else 0
		local tickLow, tickHigh = low, high

		if layout and fixedTime and self.session then
			-- Leave the framing margins beyond the lifetime endpoints empty.
			local domain = self.session.definition.domain
			tickLow, tickHigh = math.max(low, domain.min), math.min(high, domain.max)
		end

		local first = math.ceil(tickLow / step - tolerance) * step

		for i, item in pool do
			local value = first + (i - 1) * step
			item.line.Visible = value <= tickHigh + tolerance * step and pixels > 0
			item.label.Visible = item.line.Visible and (stride == 1 or math.round(value * 10) % stride == 0)
			if not item.line.Visible then
				continue
			end

			local p = Viewport.project(
				b,
				size,
				if axis == 1 then value else b.left,
				if axis == 1 then b.bottom else value
			)

			if layout then
				layout.major(item.line, item.label, axis == 1, p, value, step)
				continue
			end

			if not self.classicGrid then
				item.line.BackgroundTransparency = 0
			end

			item.line.BackgroundColor3 = if style.classic
				then style.grid
				else if math.abs(value) < step * 1e-8
						or (axis == 1 and math.abs(value - 1) < step * 1e-8)
					then style.grid:Lerp(Gui.colors.muted, 0.2)
					else style.grid
			item.label.TextColor3 = if axis == 1 then Gui.colors.accent else style.axisValue

			if axis == 1 then
				item.line.Position = UDim2.fromOffset(p.X + 8, 0)
				item.line.Size = UDim2.new(0, 1, 1, 0)
				item.label.AnchorPoint = Vector2.new(0.5, 0)
				item.label.TextXAlignment = Enum.TextXAlignment.Center

				-- Anchor to the live root while a deferred grid repaint is pending.
				local fraction = (value - b.left) / (b.right - b.left)
				local start = self.canvas.Position.X.Offset + Helpers.plotInset
				local endInset = Helpers.canvasRight + Helpers.plotInset
				local offset = start - (start + endInset) * fraction
				item.label.Position = UDim2.new(fraction, offset, 0, 3)

				local center = fraction * rootWidth + offset

				-- Tighten only the transparent box; centered glyphs keep the same position.
				item.label.Size =
					UDim2.fromOffset(math.max(1, math.min(62, 2 * math.min(center, rootWidth - center))), 18)
			else
				item.line.Position = UDim2.fromOffset(0, p.Y + 8)
				item.line.Size = UDim2.new(1, 0, 0, 1)
				local fraction = (b.top - value) / (b.top - b.bottom)
				item.label.Position = UDim2.new(0, Helpers.canvasRight, fraction, 26 - 50 * fraction)
				item.label.Size = UDim2.fromOffset(
					self.canvas.Position.X.Offset - Helpers.canvasRight - Helpers.axisGap,
					18
				)
			end

			item.label.Text = Gui.number(if math.abs(value) < step * 1e-8 then 0 else value)

			if self.classicGrid then
				self.classicGrid.line(item.line, axis == 1)
			end
		end

		if layout and not layout.rulers then
			continue
		end

		local subdivisions = if layout
			then CurveGrid.divisions(step, step / (high - low) * pixels)
			elseif not style.classic then 5
			elseif axis == 1 then 1
			else 2
		local small = step / subdivisions
		local minimumGap = if layout then 14 elseif style.classic then 36 elseif axis == 1 then 6 else 8

		if subdivisions > 1 and small / (high - low) * pixels >= minimumGap then
			for index = math.ceil(tickLow / small), math.floor(tickHigh / small) do
				if index % subdivisions == 0 then
					continue
				end

				minorCount += 1
				local line = self.minor[minorCount]
				if not line then
					break
				end

				local value = index * small
				local p = Viewport.project(
					b,
					size,
					if axis == 1 then value else b.left,
					if axis == 1 then b.bottom else value
				)

				line.Visible = true

				if layout then
					layout.line(line, axis == 1, p, false, true)
					continue
				end

				if not self.classicGrid then
					line.BackgroundTransparency = 0
				end

				line.BackgroundColor3 = if style.classic
					then style.grid
					else style.grid:Lerp(style.canvas, 0.55)

				if self.classicGrid then
					self.classicGrid.line(line, axis == 1)
				end

				line.Position =
					UDim2.fromOffset(if axis == 1 then p.X + 8 else 0, if axis == 1 then 0 else p.Y + 8)
				line.Size = if axis == 1 then UDim2.new(0, 1, 1, 0) else UDim2.new(1, 0, 0, 1)
			end
		end
	end

	for i = minorCount + 1, #self.minor do
		self.minor[i].Visible = false
	end
end

return Grid
