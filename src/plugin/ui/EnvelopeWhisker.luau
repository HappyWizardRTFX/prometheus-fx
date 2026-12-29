--!strict
local Gui = require(script.Parent.Gui)
local PanelScale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)

local Whisker = {}

type Stroke = { front: Frame, back: Frame }

local function layer(parent: GuiObject, name: string, z: number): Frame
	return Gui.frame(parent, {
		Name = name,
		AnchorPoint = Vector2.new(0.5, 0),
		Rotation = 0,
		Visible = false,
		Active = false,
		Interactable = false,
		InputSink = Enum.InputSink.None,
		ZIndex = z,
		BackgroundColor3 = Gui.colors.accent,
	})
end

local radius, minimum = 5, 18
local dashLength, dashStep = 2, 4
local clampedEdge = minimum - radius
local dashCapacity = math.ceil((clampedEdge - radius) / dashStep)
local lineLayer, filledLineLayer = 5, 6

-- The opaque band is on layer 4. Put the silhouette above it and the ink on the handle layer.
local silhouetteLayer = 5

-- The hit frame stays at 10 logical units. Only its drawn square follows native pixels.
-- Windows can scale the panel by 150% again and round half pixels up. Odd widths stay even-sided
-- there. Even widths do so only when they differ by a multiple of four.
local function metrics(scale: number)
	local stem = math.max(1, math.round(scale))
	local step = if stem % 2 == 1 then 2 else 4
	local function matched(size: number): number
		return stem + step * math.round((size * scale - stem) / step)
	end

	return stem, matched(2 * radius), matched(9), stem
end

function Whisker.new(plot: Frame, solid: Frame, visual: Frame, canvas: GuiObject, scope: Scope.Scope)
	solid.Name, solid.AnchorPoint = "EnvelopeWhisker", Vector2.new(0.5, 0)
	solid.Interactable, solid.InputSink = false, Enum.InputSink.None

	local function stroke(front: Frame?): Stroke
		return {
			front = front or layer(plot, "EnvelopeWhiskerDash", lineLayer),
			back = layer(plot, "EnvelopeWhiskerSilhouette", silhouetteLayer),
		}
	end

	local main = stroke(solid)
	local dashes: { Stroke } = table.create(dashCapacity)

	for i = 1, dashCapacity do
		dashes[i] = stroke(nil)
	end

	local lastOrigin: Vector2? = nil
	local lastHandle, lastDistance, lastColor, lastFill = Vector2.zero, 0, Gui.colors.accent, false
	local lastScale, lastUnit, lastCenter = 0, Vector2.zero, Vector2.zero
	local tick = layer(plot, "EnvelopeValueTick", lineLayer)

	local back = layer(plot, "EnvelopeHandleSilhouette", silhouetteLayer)
	back.AnchorPoint = Vector2.new(0.5, 0.5)
	visual.AnchorPoint = Vector2.new(0.5, 0.5)
	Gui.corner(back, 3)

	-- The canvas owns its contrast guards and the Studio palette, so copy what it draws.
	local function matchCanvas()
		local color = canvas.BackgroundColor3
		back.BackgroundColor3, main.back.BackgroundColor3 = color, color

		for _, pair in dashes do
			pair.back.BackgroundColor3 = color
		end
	end

	matchCanvas()
	scope:track(canvas:GetPropertyChangedSignal("BackgroundColor3"):Connect(matchCanvas))

	local function hide(pair: Stroke)
		pair.front.Visible, pair.back.Visible = false, false
	end

	return {
		hide = function()
			lastOrigin = nil
			hide(main)
			tick.Visible, back.Visible = false, false

			for _, pair in dashes do
				hide(pair)
			end
		end,

		render = function(
			frame: PanelScale.PixelFrame,
			origin: Vector2,
			handle: Vector2,
			realPx: number,
			color: Color3,
			filled: boolean
		)
			local scale = frame.scale
			local unit = Vector2.new(1 / math.max(1, frame.size.X), 1 / math.max(1, frame.size.Y))
			local stem, square, tickWidth, rim = metrics(scale)
			local center = PanelScale.pixelCenter(frame, origin, stem)
			if
				scale == lastScale
				and unit == lastUnit
				and center == lastCenter
				and origin == lastOrigin
				and handle == lastHandle
				and realPx == lastDistance
				and color == lastColor
				and filled == lastFill
			then
				return
			end

			if filled ~= lastFill then
				local foregroundLayer = if filled then filledLineLayer else lineLayer
				main.front.ZIndex, tick.ZIndex = foregroundLayer, foregroundLayer

				for _, pair in dashes do
					pair.front.ZIndex = foregroundLayer
				end
			end

			lastScale, lastUnit, lastCenter = scale, unit, center
			lastOrigin, lastHandle, lastDistance, lastColor, lastFill = origin, handle, realPx, color, filled
			local side = math.sign(handle.Y - origin.Y)
			local function rowEdge(offset: number): number
				return PanelScale.pixelCenter(frame, Vector2.new(origin.X, origin.Y + side * offset), 0).Y
			end

			local clamped = realPx < minimum
			local edge = if clamped then clampedEdge else math.abs(handle.Y - origin.Y) - radius

			local function paint(pair: Stroke, first: number, last: number)
				if first >= last then
					hide(pair)
					return
				end

				local a, b = rowEdge(first), rowEdge(last)
				local position = UDim2.fromScale(center.X * unit.X, math.min(a, b) * unit.Y)
				local height = math.max(1, math.abs(b - a)) * unit.Y
				pair.front.Position, pair.front.Size = position, UDim2.fromScale(stem * unit.X, height)
				pair.front.BackgroundColor3, pair.front.Visible = color, true
				pair.back.Visible = filled

				if filled then
					pair.back.Position = position
					pair.back.Size = UDim2.fromScale((stem + 2 * rim) * unit.X, height)
				end
			end

			paint(main, radius, if clamped then math.min(edge, realPx) else edge)
			local used = 0

			if clamped then
				for first = math.max(radius, realPx), edge, dashStep do
					if first >= edge then
						break
					end

					used += 1
					paint(dashes[used], first, math.min(first + dashLength, edge))
				end
			end

			for i = used + 1, #dashes do
				hide(dashes[i])
			end

			tick.Visible = clamped and realPx > radius
			if tick.Visible then
				local row = PanelScale.pixelCenter(frame, origin + Vector2.new(0, side * realPx), stem)
				tick.Position = UDim2.fromScale(center.X * unit.X, (row.Y - stem / 2) * unit.Y)
				tick.Size = UDim2.fromScale(tickWidth * unit.X, stem * unit.Y)
				tick.BackgroundColor3 = color
			end

			-- Offsets truncate, so read the hit frame's stored position before centering inside it.
			local hit = visual.Parent :: Frame
			local hitCenter = Vector2.new(hit.Position.X.Offset, hit.Position.Y.Offset) * scale

			local middle = Vector2.new(
				center.X,
				PanelScale.pixelCenter(frame, Vector2.new(origin.X, handle.Y), square).Y
			)

			local extent = 2 * radius * scale
			local shift = (middle - hitCenter) / extent
			visual.Position = UDim2.fromScale(0.5 + shift.X, 0.5 + shift.Y)
			visual.Size = UDim2.fromScale(square / extent, square / extent)
			back.Visible = filled

			if filled then
				local outer = square + 2 * rim
				back.Position = UDim2.fromScale(middle.X * unit.X, middle.Y * unit.Y)
				back.Size = UDim2.fromScale(outer * unit.X, outer * unit.Y)
			end
		end,
	}
end

export type Controller = typeof(Whisker.new(nil :: any, nil :: any, nil :: any, nil :: any, nil :: any))

return Whisker
