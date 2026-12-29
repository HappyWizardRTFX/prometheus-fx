--!strict
-- Work in pixels so locking is independent of time/value units.
local Axis = {}

export type Model = {
	locked: string?,
	waiting: boolean,
	resolve: (Vector2, boolean?) -> Vector2,
}

function Axis.new(enabled: boolean): Model
	local model: Model = {
		locked = nil,
		waiting = enabled,

		resolve = function(delta)
			return delta
		end,
	}

	local held = enabled
	local start, anchor, resolved = Vector2.zero, Vector2.zero, Vector2.zero

	model.resolve = function(delta: Vector2, modifier: boolean?): Vector2
		local wanted = if modifier ~= nil then modifier else held
		if wanted ~= held then
			-- Rebase at the current edit so pressing/releasing Shift cannot
			-- restore the orthogonal movement accumulated before the change.
			held, start, anchor = wanted, delta, resolved
			model.locked, model.waiting = nil, wanted
		end

		local movement = delta - start

		if held then
			if model.waiting then
				if math.max(math.abs(movement.X), math.abs(movement.Y)) < 6 then
					return resolved
				end

				model.locked = if math.abs(movement.X) >= math.abs(movement.Y)
					then "Horizontal"
					else "Vertical"
				model.waiting = false
			end

			movement = if model.locked == "Horizontal"
				then Vector2.new(movement.X, 0)
				else Vector2.new(0, movement.Y)
		end

		resolved = anchor + movement
		return resolved
	end

	return model
end

return Axis
