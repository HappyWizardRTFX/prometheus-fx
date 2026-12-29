--!strict
-- The open grid and edge rulers share the same scale. Only the length and
-- weight of their marks change. The graph owns all frames and the dash master.
local Gui = require(script.Parent.Gui)
local Scale = require(script.Parent.PanelScale)
local Style = require(script.Parent.GraphStyle)

local Grid = {}

function Grid.step(span: number, pixels: number, time: boolean, fixed: boolean): number
	if fixed then
		local width = pixels / math.max(span, 1e-12)

		-- Always divide a lifetime exactly, including both endpoints.
		if width >= 800 then
			return 0.1
		end

		if width >= 340 then
			return 0.2
		end

		if width >= 224 then
			return 0.25
		end

		return if width >= 96 then 0.5 else 1
	end

	-- Leave room for labels and keep the number of major marks below the pool limit.
	local intervals = math.clamp(pixels / (if time then 74 else 52), 1, 20)
	local raw = math.max(span, 1e-12) / intervals
	local power = 10 ^ math.floor(math.log10(raw))
	local n = raw / power

	return power
		* (if n <= 1 then 1 elseif n <= 2 then 2 elseif n <= 2.5 then 2.5 elseif n <= 5 then 5 else 10)
end

function Grid.label(value: number, step: number): string
	if math.abs(value) < step * 1e-8 then
		return "0"
	end

	-- Decimal precision follows the interval, even when zoomed into a tiny range.
	local places = if step >= 1 then 0 else math.clamp(math.ceil(-math.log10(step) - 1e-8), 1, 10)
	local units = step * 10 ^ places
	if math.abs(units - math.round(units)) > 1e-6 then
		places += 1
	end

	local text = string.format("%." .. places .. "f", value)

	if places > 0 then
		text = text:gsub("0+$", ""):gsub("%.$", "")
	end

	return text
end

function Grid.divisions(step: number, spacing: number): number
	local multiple = step / 10 ^ math.floor(math.log10(step))
	local count = if math.abs(multiple - 2) < 1e-6 then 4 else 5
	if spacing >= count * 14 then
		return count
	end

	return if spacing >= 28 then 2 else 1
end

type Dashes = { line: (Frame, boolean, number?) -> () }

function Grid.layout(
	root: Frame,
	canvas: Frame,
	style: Style.Style,
	dashes: Dashes?,
	inset: number,
	margin: number,
	gap: number
)
	local rulers = style.gridStyle == "Rulers"
	local pixel = Scale.pixelFraction(canvas, 1)
	local scale = Scale.scaleOf(canvas)
	local rootSize = Scale.logicalSize(root)
	local left, top = canvas.Position.X.Offset, canvas.Position.Y.Offset

	local ink = if style.classic
		then style.grid
		else style.grid:Lerp(if style.id == "Light" then Gui.colors.background else Gui.colors.text, 0.5)

	local function line(frame: Frame, vertical: boolean, point: Vector2, reference: boolean, minor: boolean)
		local short = rulers and (vertical or not reference)
		local length = if short then UDim.new(0, if minor then 5 else 11) else UDim.new(1, 0)

		-- Center a single native pixel on the projected coordinate at every panel scale.
		local unit = if vertical then pixel.X else pixel.Y
		local thickness = UDim.new(unit, 0)
		local position = ((inset + (if vertical then point.X else point.Y)) * scale - 0.5) * unit
		frame.Position = if vertical then UDim2.fromScale(position, 0) else UDim2.fromScale(0, position)
		frame.Size = if vertical then UDim2.new(thickness, length) else UDim2.new(length, thickness)
		frame.BackgroundColor3 = ink

		if dashes then
			dashes.line(frame, vertical, if minor then 0.45 elseif short or reference then 0 else 0.32)
		else
			local strength = if short
				then (if minor then 0.34 else 0.65)
				elseif reference then 0.32
				elseif vertical then 0.15
				else 0.2
			frame.BackgroundTransparency = 1 - strength
		end
	end

	local function major(
		frame: Frame,
		label: TextLabel,
		vertical: boolean,
		point: Vector2,
		value: number,
		step: number
	)
		local reference = math.abs(value) < step * 1e-8 or (vertical and math.abs(value - 1) < step * 1e-8)
		line(frame, vertical, point, reference, false)
		label.Text = Grid.label(value, step)
		label.TextColor3 = if vertical then Gui.colors.accent else style.axisValue

		if vertical then
			local center = left + inset + point.X
			label.AnchorPoint = Vector2.new(0.5, 0)
			label.TextXAlignment = Enum.TextXAlignment.Center
			label.Position = UDim2.new(center / math.max(1, rootSize.X), 0, 0, 3)
			label.Size =
				UDim2.fromOffset(math.max(1, math.min(72, 2 * math.min(center, rootSize.X - center))), 18)
		else
			local center = top + inset + point.Y
			label.Position = UDim2.new(0, margin, (center - 9) / math.max(1, rootSize.Y), 0)
			label.Size = UDim2.fromOffset(math.max(1, left - margin - gap), 18)
		end
	end

	return { major = major, line = line, rulers = rulers }
end

return Grid
