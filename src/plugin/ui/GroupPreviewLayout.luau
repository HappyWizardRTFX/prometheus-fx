--!strict
-- Selection card geometry: title row, player row (Emit all, Stop, Loop, time),
-- then the emitter list with independently expanded fields when it fits.
local Layout = {}
Layout.mixerMinimum = 200
Layout.rowPitch = 34

function Layout.calculate(
	width: number,
	height: number,
	timer: boolean,
	problem: boolean,
	details: number,
	rows: number?,
	playingWidth: number?
)
	width, height = math.max(0, width), math.max(0, height)
	local w = math.max(0, math.min(560, width - 32))
	local pad = if w < 88 then 8 else 12
	local inner = math.max(0, w - pad * 2)
	local y = pad + 20 + 8
	local controls: { [string]: { x: number, y: number, w: number, h: number } } = {}
	local x, row = 0, 0

	local items = {
		{ id = "emit", width = 96 },
		{ id = "stop", width = 30 },
		{ id = "replay", width = 30 },
		{ id = "soloAll", width = 30 },
	}

	if playingWidth and playingWidth > 0 then
		table.insert(items, { id = "playing", width = playingWidth })
	end

	for _, item in items do
		local name, requested = item.id, item.width
		local size = math.min(requested, inner)
		if x > 0 and x + size > inner then
			x = 0
			row += 36
		end

		controls[name] = { x = pad + x, y = y + row, w = size, h = 30 }
		x += size + 6
	end

	local inline = row == 0 and inner >= x - 6 + 86
	y += row + 30
	local timerY = if inline then controls.emit.y + 8 else y + 8

	if timer and not inline then
		y = timerY + 14
	end

	local mixer: { x: number, y: number, w: number, h: number }? = nil

	-- rows is the complete emitter list height, including every open editor.
	if (rows or 0) > 0 and inner >= Layout.mixerMinimum then
		local top = y + 10
		local h = rows :: number
		mixer = { x = pad, y = top, w = inner, h = h }
		y = top + h
	end

	local problemY = y + 12

	if problem then
		y = problemY + 20
	end

	local detailsY = y + 8

	if details > 0 then
		y = detailsY + details
	end

	local canvas = y + pad
	local h = math.min(canvas, math.max(0, height - 32))

	return {
		usable = inner >= 24 and h >= 28,
		x = math.max(0, (width - w) / 2),
		y = math.max(0, (height - h) / 2),
		w = w,
		h = h,
		canvas = canvas,
		pad = pad,
		inner = inner,
		controls = controls,
		timerInline = inline,
		timerY = timerY,
		mixer = mixer,
		problemY = problemY,
		detailsY = detailsY,
	}
end

return Layout
