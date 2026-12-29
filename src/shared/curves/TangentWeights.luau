--!strict
local Weights = {}
Weights.maximum = 4 / 3

local function finite(x: number): boolean
	return x == x and math.abs(x) < math.huge
end

-- x'(u)/3 in Bernstein form. Intersecting controls can still give monotone x.
function Weights.minimum(a: number, b: number): number
	if not finite(a) or not finite(b) then
		return -math.huge
	end

	local low = math.min(a, b)
	local quadratic = 3 * (a + b) - 2
	local linear = 2 - 4 * a - 2 * b

	if quadratic > 0 then
		local u = -linear / (2 * quadratic)
		if u > 0 and u < 1 then
			low = math.min(low, a * (1 - u) ^ 2 + 2 * (1 - a - b) * u * (1 - u) + b * u * u)
		end
	end

	return low * 3
end

function Weights.valid(a: number, b: number): boolean
	if not finite(a) or not finite(b) or a < 0 or b < 0 or a > Weights.maximum or b > Weights.maximum then
		return false
	end

	-- Rounding at a double root is bounded relative to the derivative terms.
	return Weights.minimum(a, b) >= -32 * 2 ^ -52 * math.max(1, a + b)
end

function Weights.bounds(neighbor: number): (number?, number?)
	if not finite(neighbor) or neighbor < 0 or neighbor > Weights.maximum then
		return nil, nil
	end

	local root = math.sqrt(math.max(0, neighbor * (4 - 3 * neighbor)))
	return if neighbor <= 1 then 0 else (2 - neighbor - root) / 2,
		math.min(Weights.maximum, (2 - neighbor + root) / 2)
end

function Weights.limit(request: number, neighbor: number): number?
	local lower, upper = Weights.bounds(neighbor)
	if not lower or not upper or not finite(request) then
		return nil
	end

	local result = math.clamp(request, lower, upper)
	if Weights.valid(result, neighbor) then
		return result
	end

	-- A boundary rounded outward is brought into the feasible interval; it is
	-- never accepted solely because it came from the closed-form formula.
	for _ = 1, 8 do
		result = (result + (lower + upper) / 2) / 2
		if Weights.valid(result, neighbor) then
			return result
		end
	end

	return nil
end

return Weights
