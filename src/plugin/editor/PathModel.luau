--!strict
local Emission = require(script.Parent.PathEmission)
local Lines = require(script.Parent.PathLines)

local Model = {}
Model.thickness = table.freeze({ 1, 3, 6, 10 })

export type Snapshot = {
	pose: CFrame,
	size: Vector3?,
	direction: Enum.NormalId,
	shape: string,
	style: string,
	inOut: string,
	partial: number?,
	speed: NumberRange,
	life: NumberRange,
	color: ColorSequence?,
	acceleration: Vector3,
	spread: Vector2,
	drag: number,
	inheritance: number,
	wind: boolean,
	globalWind: Vector3?,
	linear: Vector3?,
	angular: Vector3?,
	pivot: Vector3?,
	locked: boolean?,
	timeScale: number?,
}

export type Result = {
	paths: { { Vector3 } },
	hasMain: boolean,
	arrows: { Vector3 },
	tick: { Vector3 },
	tickTangent: Vector3?,
	outline: { Vector3 },
	flags: { string },
	segments: number,
	wanted: number,
	limited: boolean,
	color: ColorSequence?,
	tickPhase: number,
}

local epsilon = 1e-5

-- At this distance float32 still resolves less than 0.01 stud in the overlay.
local maxGrowingDistance = 65536

local function growthIntegral(rate: number, age: number): number
	local exponent = rate * age
	return if exponent < 700 then (math.exp(exponent) - 1) / rate else math.huge
end

local function growingDisplacement(
	relative: Vector3,
	terminal: Vector3,
	age: number,
	integral: number
): Vector3
	if relative == Vector3.zero then
		return terminal * age
	end

	if integral == math.huge then
		return Vector3.new(math.huge, math.huge, math.huge)
	end

	-- Multiply components before converting back to float32. A large integral can still
	-- produce a small displacement when the launch is close to terminal velocity.
	return Vector3.new(
		relative.X * integral + terminal.X * age,
		relative.Y * integral + terminal.Y * age,
		relative.Z * integral + terminal.Z * age
	)
end

local function drawableAge(relative: Vector3, terminal: Vector3, rate: number, life: number): number
	local function fits(age: number): boolean
		return growingDisplacement(relative, terminal, age, growthIntegral(rate, age)).Magnitude
			<= maxGrowingDistance
	end

	if fits(life) then
		return life
	end

	local low = 0
	local high = if relative == Vector3.zero then life else math.min(life, 700 / rate)

	for _ = 1, 44 do
		local middle = (low + high) * 0.5
		if fits(middle) then
			low = middle
		else
			high = middle
		end
	end

	return low
end

local function coefficients(drag: number, time: number): (number, number)
	local k = math.log(2) * drag
	local x = k * time
	if math.abs(x) < 0.001 then
		return time * (1 - x / 2), time * time * (0.5 - x / 6)
	end

	local integral = (1 - math.exp(-x)) / x
	return time * integral, time * time * (1 - integral) / x
end

local function perpendicular(v: Vector3): Vector3
	return v:Cross(if math.abs(v.Y) > 0.99 then Vector3.xAxis else Vector3.yAxis).Unit
end

local headDepth, headWidth = math.cos(math.rad(17)), math.sin(math.rad(17))

function Model.segmentBudget(lines: number): number
	-- Covers the primary flight, outline and shape witnesses, plus up to seven
	-- wire segments per sampled trajectory.
	return 256 + 7 * lines
end

function Model.solve(s: Snapshot, lines: number?): Result
	local g = Emission.geometry(s.direction, s.size, s.shape, s.style, s.inOut, s.partial)
	local outline = Emission.outline(g, s.pose)
	local out: Result = {
		paths = {},
		hasMain = false,
		arrows = {},
		tick = {},
		outline = outline,
		flags = {},
		segments = #outline / 2,
		wanted = 0,
		limited = false,
		color = s.color,
		tickPhase = 0,
	}

	local life = math.max(0, s.life.Max)
	if life <= 0 or s.timeScale == 0 then
		return out
	end

	if s.drag ~= 0 then
		table.insert(out.flags, "Drag")
	end

	if s.inheritance ~= 0 then
		table.insert(out.flags, "Velocity inheritance")
	end

	if s.wind and s.drag ~= 0 then
		table.insert(out.flags, "Wind")
	end

	local wind = if s.wind and s.drag > 0 then s.globalWind or Vector3.zero else Vector3.zero
	local linear, angular, pivot =
		s.linear or Vector3.zero, s.angular or Vector3.zero, s.pivot or s.pose.Position
	local rotating = s.locked == true and angular.Magnitude > epsilon
	local moving = s.locked == true and (rotating or linear.Magnitude > epsilon)
	local accel = s.acceleration
	local curved = accel.Magnitude > epsilon or s.drag ~= 0 or rotating
	local fullSteps = if curved then 12 else 1
	local hasShape = s.size ~= nil or s.shape == "Cylinder" or (s.shape == "Sphere" and g.partial > epsilon)
	local xMax = math.rad(math.min(math.abs(s.spread.X), 180))

	local yMax = math.rad(math.min(math.abs(s.spread.Y), 180))
	local hasSpread = xMax + yMax > epsilon
		and math.max(math.abs(s.speed.Max), math.abs(s.speed.Min)) > epsilon
	local fanSteps = if fullSteps > 1 and (hasShape or hasSpread) then 6 else fullSteps
	local growth = -math.log(2) * s.drag
	local terminal = if growth * life > 1 then accel / -growth else nil
	local function atTime(age: number)
		local vt, drift

		if terminal then
			vt, drift = growthIntegral(growth, age), Vector3.zero
		else
			local speedTime, accelTime = coefficients(s.drag, age)
			vt, drift = speedTime, wind * (age - speedTime) + accel * accelTime
		end

		local real = age / (s.timeScale or 1)

		return {
			age = age,
			vt = vt,
			drift = drift,
			shift = if moving then linear * real else Vector3.zero,
			rotation = if rotating
				then CFrame.fromAxisAngle(angular.Unit, angular.Magnitude * real)
				else CFrame.identity,
		}
	end

	local function times(steps: number, duration: number)
		local result = {}

		for j = 1, steps do
			table.insert(result, atTime(duration * j / steps))
		end

		return result
	end

	local function position(start: Vector3, velocity: Vector3, sample: typeof(atTime(0))): Vector3
		local point = if terminal
			then start + growingDisplacement(velocity, terminal, sample.age, sample.vt)
			else start + velocity * sample.vt + sample.drift

		return if moving
			then pivot + sample.rotation:VectorToWorldSpace(point - pivot) + sample.shift
			else point
	end

	local requested = math.clamp(lines or Lines.auto, 0, Lines.maximum)
	local segmentBudget = Model.segmentBudget(requested)
	local full = times(fullSteps, life)
	local fan = if fanSteps == fullSteps then full else times(fanSteps, life)
	local extra = if fanSteps > 5 then times(5, life) else fan

	type Timing = typeof(full)

	local function trace(
		index: number,
		x: number,
		y: number,
		speed: number,
		timing: Timing
	): (Vector3?, Vector3?, number?)
		if out.segments + #timing + 2 > segmentBudget then
			return nil, nil, nil
		end

		local offset, ray = Emission.sample(g, index)
		local start = s.pose:PointToWorldSpace(offset)
		local inherited = if s.inheritance ~= 0
			then (linear + angular:Cross(start - pivot)) * s.inheritance
			else Vector3.zero
		local velocity = s.pose:VectorToWorldSpace(Emission.spread(g, ray, x, y)) * speed + inherited
		local duration = life

		if terminal then
			velocity -= terminal
			duration = drawableAge(velocity, terminal, growth, life)
			if duration < life then
				timing = times(#timing, duration)
			end
		end

		local p = { start }
		local length = 0

		for _, sample in timing do
			local point = position(start, velocity, sample)
			local step = (point - p[#p]).Magnitude
			if step > epsilon and step < math.huge then
				table.insert(p, point)
				length += step
			end
		end

		if #p < 2 then
			return nil, nil, nil
		end

		table.insert(out.paths, p)
		local tip = p[#p]
		local direction = (tip - p[#p - 1]).Unit
		local arrow = 0.75 * math.min(0.18 * length, math.clamp(0.065 * length, 0.12, 0.85))
		local base = tip - direction * (headDepth * arrow)
		local wing = perpendicular(direction) * (headWidth * arrow)

		table.insert(out.arrows, tip)
		table.insert(out.arrows, base + wing)
		table.insert(out.arrows, tip)
		table.insert(out.arrows, base - wing)
		out.segments += #p + 1

		return start, velocity, duration
	end

	local speed = if s.speed.Max == 0 and s.speed.Min ~= 0 then s.speed.Min else s.speed.Max
	local start, velocity, duration = trace(1, 0, 0, speed, full)
	out.hasMain = start ~= nil

	if start and velocity and duration and s.life.Min > 0 and s.life.Min < duration then
		local at = position(start, velocity, atTime(s.life.Min))
		local tangent = position(start, velocity, atTime(math.min(duration, s.life.Min + 0.001))) - at
		if tangent.Magnitude > epsilon and (at - start).Magnitude > epsilon then
			local p = out.paths[1]
			local halfTick = perpendicular(tangent.Unit)
				* (0.5 * math.clamp((p[#p] - start).Magnitude * 0.12, 0.3, 1.5))
			out.tick = { at - halfTick, at + halfTick }
			out.tickTangent = tangent
			out.tickPhase = s.life.Min / life
			out.segments += 1
		end
	end

	local core = #out.paths

	if hasSpread then
		-- At 180 degrees both edges meet at the rear. Keep the two transverse
		-- witnesses and the back ray, including when only one axis is open.
		for _, n in { -1, 1 } do
			if xMax > 0 then
				trace(1, n * (if xMax >= math.pi then math.pi * 0.5 else xMax), 0, speed, fan)
			end

			if yMax > 0 then
				trace(1, 0, n * (if yMax >= math.pi then math.pi * 0.5 else yMax), speed, fan)
			end
		end

		if xMax >= math.pi then
			trace(1, math.pi, 0, speed, fan)
		elseif yMax >= math.pi then
			trace(1, 0, math.pi, speed, fan)
		end

		core = #out.paths
	end

	if math.abs(s.speed.Min - speed) > epsilon then
		trace(1, 0, 0, s.speed.Min, full)
	end

	if hasSpread and xMax > 0 and yMax > 0 then
		for _, x in { -1, 1 } do
			for _, y in { -1, 1 } do
				trace(
					1,
					x * (if xMax >= math.pi then 0.75 * xMax else xMax),
					y * (if yMax >= math.pi / 2 then 0.75 * yMax else yMax),
					speed,
					fan
				)
			end
		end
	end

	local geometricCount = if hasShape then (if s.shape == "Box" then 5 else 10) else 1

	if s.inOut == "InAndOut" then
		geometricCount = math.max(2, geometricCount * 2)
	end

	for i = 2, geometricCount do
		trace(i, 0, 0, speed, fan)
	end

	if s.shape == "Cylinder" or (s.shape == "Sphere" and g.partial > 0) or s.inOut == "InAndOut" then
		core = math.max(core, math.min(if s.inOut == "InAndOut" then 2 else 6, #out.paths))
	end

	local fixed = #out.paths
	local fill = hasShape or hasSpread
	out.wanted = math.max(core, requested)
	if not fill or not out.hasMain then
		out.wanted = math.min(out.wanted, fixed)
	end

	for i = fixed, out.wanted + 1, -1 do
		out.segments -= #out.paths[i] + 1
		out.paths[i] = nil

		for j = 4 * i, 4 * i - 3, -1 do
			out.arrows[j] = nil
		end
	end

	if out.hasMain and fill then
		for i = 1, out.wanted - #out.paths do
			if out.segments + #extra + 2 > segmentBudget then
				break
			end

			local u = ((i * 0.61803398875) % 1) * 2 - 1
			local v = ((i * 0.41421356237) % 1) * 2 - 1
			local latitude = yMax * v

			if xMax > 0 and yMax > 0 then
				-- With both components open the measured latitude sampling is uniform in sine within each hemisphere.
				local magnitude = math.abs(latitude)
				if magnitude <= math.pi / 2 then
					local reach = math.min(yMax, math.pi / 2)
					latitude = math.sign(v)
						* math.asin(math.clamp(math.sin(reach) * magnitude / reach, -1, 1))
				else
					local phase = (magnitude - math.pi / 2) / (yMax - math.pi / 2)
					latitude = math.sign(v)
						* (math.pi - math.asin(math.clamp(1 - phase * (1 - math.sin(yMax)), -1, 1)))
				end
			end

			local sampledSpeed = if s.speed.Min ~= s.speed.Max
				then s.speed.Min + (s.speed.Max - s.speed.Min) * ((i * 0.36787944) % 1)
				else speed
			trace(i + geometricCount, xMax * u, latitude, sampledSpeed, extra)
		end
	end

	out.limited = #out.paths < out.wanted
	return out
end

return Model
