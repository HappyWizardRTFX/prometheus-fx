--!strict
local Types = require(script.Parent.Parent.Shared.Types)

local Identity = {}

local function pair(
	points: { Types.ColorPoint },
	t: number,
	index: number
): (Types.ColorPoint, Types.ColorPoint, number)
	while index < #points and points[index + 1].t < t do
		index += 1
	end

	local first = if points[index].t == t
		then index
		else if index < #points and points[index + 1].t == t then index + 1 else nil
	if first then
		local last = first
		while last < #points and points[last + 1].t == t do
			last += 1
		end

		return points[first], points[last], last
	end

	local a, b = points[index], points[math.min(index + 1, #points)]
	local u = if b.t == a.t then 0 else math.clamp((t - a.t) / (b.t - a.t), 0, 1)
	local value = { t = t, r = a.r + (b.r - a.r) * u, g = a.g + (b.g - a.g) * u, b = a.b + (b.b - a.b) * u }

	return value, value, index
end

local function color(a: Types.ColorPoint, b: Types.ColorPoint): boolean
	return math.abs(a.r - b.r) <= 1e-7 and math.abs(a.g - b.g) <= 1e-7 and math.abs(a.b - b.b) <= 1e-7
end

function Identity.same(a: { Types.ColorPoint }, b: { Types.ColorPoint }): boolean
	if #a == 0 or #b == 0 then
		return false
	end

	local seen: { [number]: boolean } = { [0] = true, [1] = true }

	for _, points in { a, b } do
		for _, p in points do
			seen[p.t] = true
		end
	end

	local times: { number } = {}

	for t in seen do
		table.insert(times, t)
	end

	table.sort(times)
	local ai, bi = 1, 1

	for _, t in times do
		local al, ar, an = pair(a, t, ai)
		local bl, br, bn = pair(b, t, bi)
		if not color(al, bl) or not color(ar, br) then
			return false
		end

		ai, bi = an, bn
	end

	return true
end

return Identity
