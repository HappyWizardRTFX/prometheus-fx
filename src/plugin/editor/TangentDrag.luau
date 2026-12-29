--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Weights = require(script.Parent.Parent.Shared.curves.TangentWeights)
local Commands = require(script.Parent.Commands)

local Drag = {}

local function resolve(
	key: Types.Key,
	neighbor: Types.Key?,
	side: string,
	handleTime: number,
	dt: number,
	dy: number,
	lastSlope: number?,
	weightDelta: number?,
	maxSlope: number?
): (number, number?)
	local sideSign = if side == "in" then -1 else 1
	local weight: number? = nil

	if key.weighted and neighbor then
		local sign = if side == "in" then -1 else 1
		local span = math.abs(neighbor.t - key.t)

		local other = if neighbor.weighted
			then (if side == "in" then neighbor.outWeight or 1 / 3 else neighbor.inWeight or 1 / 3)
			else 1 / 3
		weight = Weights.limit((weightDelta or dt) * sign / span, other)
	end

	-- A handle keeps its side after crossing the key. Nearly vertical motion
	-- retains the last finite slope; length limiting never changes direction.
	local fallback = lastSlope or (if side == "in" then key.inSlope else key.outSlope)

	if maxSlope then
		if dt * sideSign <= 1e-9 then
			return if math.abs(dy) > 1e-12 then sideSign * math.sign(dy) * maxSlope else fallback, weight
		end

		return math.clamp(dy / dt, -maxSlope, maxSlope), weight
	end

	if math.abs(dt) <= 1e-9 * math.max(1, math.abs(handleTime - key.t)) then
		return fallback, weight
	end

	local slope = dy / dt
	return if slope == slope and math.abs(slope) < math.huge then slope else fallback, weight
end

function Drag.resolve(
	key: Types.Key,
	neighbor: Types.Key?,
	side: string,
	handleTime: number,
	actual: Vector2,
	lastSlope: number?,
	weightTime: number?,
	maxSlope: number?
): (number, number?)
	return resolve(
		key,
		neighbor,
		side,
		handleTime,
		actual.X - key.t,
		actual.Y - key.value,
		lastSlope,
		if weightTime then weightTime - key.t else nil,
		maxSlope
	)
end

local function commandFor(key: Types.Key, side: string, slope: number, weight: number?): Commands.Command
	return {
		kind = "Tangent",
		channel = "value",
		keyId = key.id,
		tangent = if key.tangent == "Broken" then "Broken" else "User",
		side = side,
		value = slope,
		weight = weight,
	}
end

function Drag.command(
	key: Types.Key,
	neighbor: Types.Key?,
	side: string,
	handleTime: number,
	actual: Vector2,
	lastSlope: number?,
	weightTime: number?,
	maxSlope: number?
): (Commands.Command, number)
	local slope, weight =
		Drag.resolve(key, neighbor, side, handleTime, actual, lastSlope, weightTime, maxSlope)

	return commandFor(key, side, slope, weight), slope
end

-- Screen geometry controls the requested length; the shared command still
-- enforces the neighbor-dependent admissible weights and Smooth semantics.
function Drag.pointer(
	key: Types.Key,
	neighbor: Types.Key?,
	side: string,
	handleTime: number,
	origin: Vector2,
	cursor: Vector2,
	unitX: number,
	unitY: number,
	lastSlope: number?,
	pull: { grab: number, actual: number }?,
	keepSlope: boolean?
): (Commands.Command, number, number, number?)
	assert(unitX > 0 and unitY > 0, "Invalid tangent viewport units")
	local delta = cursor - origin
	local sign = if side == "in" then -1 else 1
	local vertical = delta.X * sign <= 0 or math.abs(delta.X) < 0.5
	local dy = if vertical and math.abs(delta.Y) < 0.5 then 0 else delta.Y

	-- Vector2 stores float32. Keep the small model delta separate from a large
	-- key value so a tight zoom does not erase the cursor's direction.
	local dt, valueDelta = if vertical then 0 else delta.X * unitX, -dy * unitY
	local maximum = math.tan(math.rad(89.5)) * unitY / unitX
	local slope = if keepSlope and lastSlope
		then math.clamp(lastSlope, -maximum, maximum)
		else resolve(key, neighbor, side, handleTime, dt, valueDelta, lastSlope, nil, maximum)

	local length = math.max(12, if vertical then math.abs(delta.Y) else delta.Magnitude)
	local weightDelta: number? = nil
	local rawWeight: number? = nil

	if key.weighted and neighbor then
		local span = math.abs(neighbor.t - key.t)
		local dx, y = span / unitX, slope * span / unitY
		local perWeight = math.sqrt(dx * dx + y * y)
		local pointerWeight = length / math.max(1e-12, perWeight)
		local requestedWeight = pointerWeight

		if pull and pull.grab > 0 then
			-- A handle grabbed at the window edge stands for a longer tangent.
			-- Pulling inward shortens it in proportion; pulling outward extends it.
			requestedWeight = if pointerWeight <= pull.grab
				then pull.actual * pointerWeight / pull.grab
				else pull.actual + (pointerWeight - pull.grab)
		end

		rawWeight = pointerWeight
		weightDelta = sign * span * requestedWeight
	end

	local _, weight =
		resolve(key, neighbor, side, handleTime, dt, valueDelta, lastSlope, weightDelta, maximum)

	return commandFor(key, side, slope, weight), slope, length, rawWeight
end

return Drag
