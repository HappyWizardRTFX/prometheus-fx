--!strict
-- Local emission geometry measured by the native ParticlePathOptics experiment.
local Emission = {}

export type Geometry = {
	face: Vector3,
	spinX: Vector3,
	spinY: Vector3,
	side: Vector3,
	tangent: Vector3,
	size: Vector3?,
	partial: number,
	shape: string,
	surface: boolean,
	sense: string,
}

local tau = 2 * math.pi

function Emission.geometry(
	direction: Enum.NormalId,
	size: Vector3?,
	shape: string,
	style: string,
	sense: string,
	partial: number?
): Geometry
	local face = Vector3.FromNormalId(direction)
	local spinX = if face.X ~= 0 then Vector3.zAxis else Vector3.xAxis
	local spinY = if face.Y ~= 0 then Vector3.zAxis else Vector3.yAxis

	return {
		face = face,
		spinX = spinX,
		spinY = spinY,
		side = if direction == Enum.NormalId.Back or direction == Enum.NormalId.Left then -spinX else spinX,
		tangent = face:Cross(spinX),
		size = size,
		partial = math.clamp(partial or 1, 0, 1),
		shape = shape,
		surface = style == "Surface",
		sense = sense,
	}
end

local function unit(v: Vector3, fallback: Vector3): Vector3
	return if v.Magnitude > 1e-6 then v.Unit else fallback
end

-- A bounded, stable sample includes the boundaries even on a low-rate emitter.
local function coordinates(index: number): (number, number, number)
	if index == 1 then
		return 0, 0, 0
	end

	if index <= 5 then
		return (index - 2) * 0.25, 1, if index % 2 == 0 then 0 else 1
	end

	if index == 6 then
		return 0.125, 0, 1
	end

	return (index * 0.61803398875) % 1, (index * 0.75487766625) % 1, (index * 0.569840291) % 1
end

function Emission.sample(g: Geometry, index: number): (Vector3, Vector3)
	local inward = g.sense == "Inward" or (g.sense == "InAndOut" and index % 2 == 0)

	if g.sense == "InAndOut" then
		index = math.ceil(index / 2)
	end

	local u, v, depth = coordinates(index)
	local face, side, tangent = g.face, g.side, g.tangent
	local scale = if g.size then g.size * 0.5 else Vector3.one
	local offset, launch = Vector3.zero, face
	local h = if g.surface then 1 else 2 * depth - 1

	if g.shape == "Box" then
		if not g.surface and index == 3 then
			h = 0
		end

		local x, z = 0, 0

		if index >= 2 and index <= 5 then
			x = if index <= 3 then -1 else 1
			z = if index % 2 == 0 then -1 else 1
		elseif index > 6 then
			x, z = 2 * u - 1, 2 * v - 1
		end

		offset = face * h + side * x + tangent * z
	elseif g.shape == "Disc" then
		local angle = u * tau
		local inner = 1 - g.partial
		local radius = math.sqrt(inner * inner + v * (1 - inner * inner))
		offset = face * h + (side * math.cos(angle) + tangent * math.sin(angle)) * radius
	elseif g.shape == "Cylinder" then
		local angle = if index == 1 then math.pi * 0.25 else u * tau
		local ring = face * math.cos(angle) + tangent * math.sin(angle)

		-- A tapered cylinder favors its broad end. Native depth quantiles follow a blend of u² (surface) or u³ (volume) and uniform depth.
		local biased = depth ^ (if g.surface then 2 else 3)
		depth = biased + (depth - biased) * g.partial
		local edge = 1 - (1 - g.partial) * depth
		local r = if g.surface then edge else edge * (if index == 1 then 0.5 else math.sqrt(v))
		offset = side * (2 * depth - 1) + ring * r
		launch = unit(ring * scale, ring)
	else
		local lo = math.cos(math.pi * g.partial)
		local axial = if index == 1
			then 1
			elseif index == 6 then lo
			elseif index <= 5 then (1 + lo) * 0.5
			else 1 - v * (1 - lo)

		local ring = side * math.cos(tau * u) + tangent * math.sin(tau * u)
		local radial = face * axial + ring * math.sqrt(math.max(0, 1 - axial * axial))
		launch = unit(radial * scale, radial)

		local radius = if g.surface
			then 1
			elseif index <= 6 then 0.25 + 0.15 * (index - 1)
			else 1 - (1 - depth) ^ 3
		offset = radial * radius
	end

	if inward then
		launch = -launch
	end

	return if g.size then offset * scale else Vector3.zero, launch
end

function Emission.spread(g: Geometry, ray: Vector3, x: number, y: number): Vector3
	if x == 0 then
		return if y == 0 then ray else CFrame.fromAxisAngle(g.spinY, y):VectorToWorldSpace(ray)
	end

	if y == 0 then
		return CFrame.fromAxisAngle(g.spinX, x):VectorToWorldSpace(ray)
	end

	local aim = (CFrame.fromAxisAngle(g.spinX, x) * CFrame.fromAxisAngle(g.spinY, y)):VectorToWorldSpace(
		g.face
	)

	if ray == g.face then
		return aim
	elseif ray == -g.face then
		return -aim
	end

	-- The native shape rotates its radial direction through the shortest arc from
	-- the emission face to the spread direction. Composing both rotations on the
	-- radial vector itself introduces a roll absent from the measured plumes.
	local axis = g.face:Cross(aim)
	local cosine = math.clamp(g.face:Dot(aim), -1, 1)

	if axis.Magnitude < 1e-6 then
		return if cosine > 0 then ray else CFrame.fromAxisAngle(g.spinX, math.pi):VectorToWorldSpace(ray)
	end

	return CFrame.fromAxisAngle(axis.Unit, math.atan2(axis.Magnitude, cosine)):VectorToWorldSpace(ray)
end

function Emission.outline(g: Geometry, pose: CFrame): { Vector3 }
	local lines: { Vector3 } = {}

	if not g.size then
		return lines
	end

	local scale = (g.size :: Vector3) * 0.5
	local f, s, t = g.face, g.side, g.tangent

	local function line(a: Vector3, b: Vector3)
		if (b - a).Magnitude < 1e-5 then
			return
		end

		table.insert(lines, pose:PointToWorldSpace(a * scale))
		table.insert(lines, pose:PointToWorldSpace(b * scale))
	end

	local function ring(center: Vector3, a: Vector3, b: Vector3, radius: number)
		if radius < 1e-5 then
			return
		end

		local prev = center + a * radius

		for j = 1, 12 do
			local angle = j * tau / 12
			local p = center + (a * math.cos(angle) + b * math.sin(angle)) * radius
			line(prev, p)
			prev = p
		end
	end

	local layers: { number } = if g.surface then { 1 } else { -1, 1 }

	if g.shape == "Box" then
		for _, k in layers do
			for _, n in { -1, 1 } do
				line(f * k + s * n - t, f * k + s * n + t)
				line(f * k + t * n - s, f * k + t * n + s)
			end
		end

		if not g.surface then
			for _, i in { -1, 1 } do
				for _, j in { -1, 1 } do
					line(s * i + t * j - f, s * i + t * j + f)
				end
			end
		end
	elseif g.shape == "Disc" then
		for _, k in layers do
			ring(f * k, s, t, 1)

			if g.partial > 0 and g.partial < 1 then
				ring(f * k, s, t, 1 - g.partial)
			end
		end

		if not g.surface then
			for _, axis in { s, -s, t, -t } do
				line(axis - f, axis + f)
			end
		end
	elseif g.shape == "Cylinder" then
		ring(-s, f, t, 1)
		ring(s, f, t, g.partial)

		for _, axis in { f, -f, t, -t } do
			line(axis - s, axis * g.partial + s)
		end
	else
		local extent = math.pi * g.partial

		for _, axis in { s, -s, t, -t } do
			local prev = f

			for j = 1, 8 do
				local a = extent * j / 8
				local p = f * math.cos(a) + axis * math.sin(a)
				line(prev, p)
				prev = p
			end
		end

		if g.partial >= 0.5 then
			ring(Vector3.zero, s, t, 1)
		end

		if g.partial ~= 0.5 then
			ring(f * math.cos(extent), s, t, math.sin(extent))
		end
	end

	return lines
end

return Emission
