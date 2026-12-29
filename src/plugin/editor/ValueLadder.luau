--!strict
local Ladder = {}
Ladder.steps = { 10, 1, 0.1, 0.01, 0.001 }
Ladder.width, Ladder.rowHeight, Ladder.pixelsPerTick = 76, 34, 16
Ladder.height = #Ladder.steps * Ladder.rowHeight

export type Model = {
	position: Vector2,
	selected: number,
	rowHeight: number,
	width: number,
	axis: string?,
	update: (Vector2) -> number,
}

function Ladder.new(
	pointer: Vector2,
	bounds: Vector2,
	_step: number?,
	choices: { number }?,
	initialStep: number?
): Model
	local steps = choices or Ladder.steps
	assert(#steps > 0, "A numeric ladder needs at least one step")
	local selected = (if initialStep then table.find(steps, initialStep) else nil) or math.min(3, #steps)
	local width = math.min(Ladder.width, math.max(1, bounds.X))
	local rowHeight = math.min(Ladder.rowHeight, math.max(1, math.floor((bounds.Y - 2) / #steps)))
	local position = Vector2.new(
		math.clamp(pointer.X - width / 2, 0, math.max(0, bounds.X - width)),
		math.clamp(
			pointer.Y - (selected - 0.5) * rowHeight,
			1,
			math.max(1, bounds.Y - 1 - rowHeight * #steps)
		)
	)
	selected = math.clamp(math.floor((pointer.Y - position.Y) / rowHeight) + 1, 1, #steps)
	local model: Model = {
		position = position,
		width = width,
		rowHeight = rowHeight,
		selected = selected,
		axis = nil,

		update = function()
			return 0
		end,
	}

	local previous, intent = pointer, pointer
	local remainder = 0
	model.update = function(p: Vector2): number
		local delta, travel = p - previous, p - intent
		previous = p
		local inColumn = p.X >= position.X and p.X <= position.X + width

		if not model.axis and math.max(math.abs(travel.X), math.abs(travel.Y)) >= 4 then
			model.axis = if math.abs(travel.Y) >= math.abs(travel.X) * 0.8 then "Vertical" else "Horizontal"
		end

		if model.axis == "Horizontal" then
			if inColumn and math.abs(travel.Y) >= 8 and math.abs(travel.Y) > math.abs(travel.X) * 1.5 then
				model.axis = "Vertical"
			elseif math.abs(travel.X) >= 4 then
				intent = p
			end
		elseif
			model.axis == "Vertical"
			and math.abs(travel.X) >= 6
			and math.abs(travel.X) > math.abs(travel.Y) * 1.5
		then
			model.axis = "Horizontal"
			intent = p
		end

		if model.axis == "Vertical" then
			local y = p.Y - position.Y
			local row = math.clamp(math.floor(y / rowHeight) + 1, 1, #steps)

			local low, high =
				(model.selected - 1) * rowHeight - math.min(6, rowHeight / 4),
				model.selected * rowHeight + math.min(6, rowHeight / 4)
			if inColumn and row ~= model.selected and (y < low or y > high) then
				model.selected = row
				remainder = 0
				intent = p
			end

			return 0
		end

		remainder += delta.X

		-- Mapping a point between scaled GuiObjects uses float32 Vector2s.
		-- One ULP on each conversion can leave a complete 16px tick just short.
		local tolerance = math.min(0.01, math.max(1, math.abs(pointer.X), math.abs(p.X)) * 2 ^ -22)
		local ticks = math.sign(remainder)
			* math.floor((math.abs(remainder) + tolerance) / Ladder.pixelsPerTick)
		remainder -= ticks * Ladder.pixelsPerTick

		return ticks * steps[model.selected]
	end

	return model
end

return Ladder
