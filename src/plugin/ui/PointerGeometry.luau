--!strict
-- Immutable widget-coordinate math, shared by native input and tests.
-- Tests call this math; they never move a pointer or inject GUI events.
local Pointer = {}
function Pointer.localPoint(widgetPoint: Vector2, surfaceOrigin: Vector2): Vector2
	return widgetPoint - surfaceOrigin
end

function Pointer.contains(point: Vector2, size: Vector2): boolean
	return point.X >= 0 and point.Y >= 0 and point.X <= size.X and point.Y <= size.Y
end

function Pointer.claim(
	current: Enum.UserInputType?,
	state: Enum.UserInputState?,
	kind: Enum.UserInputType
): boolean
	return current ~= kind or state == Enum.UserInputState.End or state == Enum.UserInputState.Cancel
end

function Pointer.release(
	state: Enum.UserInputState,
	_observedDownOutside: boolean,
	_polledDown: boolean?,
	_insideWidget: boolean?
): string
	if state == Enum.UserInputState.Cancel then
		return "Cancel"
	end

	if state == Enum.UserInputState.End then
		return "Commit"
	end

	return "Continue"
end

return Pointer
