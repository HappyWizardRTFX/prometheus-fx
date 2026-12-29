--!strict
local Types = require(script.Parent.Parent.Types)
local Curve = require(script.Parent.ScalarCurve)

local Chords = {}

export type Direction = { incoming: number, outgoing: number }

function Chords.linked(a: number, b: number): boolean
	return math.abs(a - b) <= 1e-9 * math.max(1, math.abs(a), math.abs(b))
end

function Chords.visible(curve: Types.ScalarCurve): { Direction }
	local result = {}

	for i, key in curve.keys do
		local previous, following = curve.keys[i - 1], curve.keys[i + 1]
		local incoming = if not previous
			then nil
			else if previous.interpolation == "Constant"
				then 0
				else if previous.interpolation == "Linear"
					then (key.value - previous.value) / (key.t - previous.t)
					else Curve.slope(curve, i, false)

		local outgoing = if not following
			then nil
			else if key.interpolation == "Constant"
				then 0
				else if key.interpolation == "Linear"
					then (following.value - key.value) / (following.t - key.t)
					else Curve.slope(curve, i, true)
		table.insert(result, { incoming = incoming or outgoing or 0, outgoing = outgoing or incoming or 0 })
	end

	return result
end

function Chords.freeze(key: Types.Key, direction: Direction)
	key.inSlope, key.outSlope = direction.incoming, direction.outgoing
	key.tangent = if Chords.linked(direction.incoming, direction.outgoing) then "User" else "Broken"
end

function Chords.cubic(curve: Types.ScalarCurve, owners: { [number]: boolean })
	local directions = Chords.visible(curve)

	for i in owners do
		local left, right = curve.keys[i], curve.keys[i + 1]
		if left and left.interpolation ~= "Cubic" then
			Chords.freeze(left, directions[i])
			left.interpolation = "Cubic"
			left.outWeight = 1 / 3

			if right then
				Chords.freeze(right, directions[i + 1])
				right.inWeight = 1 / 3
			end
		end
	end
end

return Chords
