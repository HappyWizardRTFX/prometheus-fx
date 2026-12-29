--!strict
local Types = require(script.Parent.Parent.Shared.Types)

local Movement = {}
local GAP = 0.001

function Movement.gap(a: Types.Key, b: Types.Key): number
	return math.min(GAP, math.abs(a.t - b.t))
end

function Movement.resolve(
	curve: Types.ScalarCurve,
	ids: { [string]: boolean },
	requested: number,
	crossing: boolean,
	snapStep: number?,
	anchorId: string?
): number?
	local low, high, anchor = -math.huge, math.huge, nil :: Types.Key?
	local selected: { Types.Key } = {}
	local fixed: { Types.Key } = {}

	for i, key in curve.keys do
		if not ids[key.id] then
			table.insert(fixed, key)
			continue
		end

		table.insert(selected, key)

		if not anchor or key.id == anchorId then
			anchor = key
		end

		local before, after = curve.keys[i - 1], curve.keys[i + 1]
		low = math.max(low, curve.domain.min - key.t)
		high = math.min(high, curve.domain.max - key.t)

		if not crossing then
			if before and not ids[before.id] then
				low = math.max(low, before.t + Movement.gap(key, before) - key.t)
			end

			if after and not ids[after.id] then
				high = math.min(high, after.t - Movement.gap(key, after) - key.t)
			end
		end
	end

	if not anchor or low > high then
		return nil
	end

	local function collision(key: Types.Key, t: number): (Types.Key?, number)
		local left, right = 1, #fixed
		while left < right do
			local mid = math.floor((left + right) / 2)
			if fixed[mid].t < t - GAP then
				left = mid + 1
			else
				right = mid
			end
		end

		for i = left, #fixed do
			local other = fixed[i]
			if other.t > t + GAP then
				break
			end

			local gap = Movement.gap(key, other)
			if math.abs(t - other.t) < gap - 1e-12 then
				return other, gap
			end
		end

		return nil, 0
	end

	local function free(delta: number): boolean
		if delta < low - 1e-12 or delta > high + 1e-12 then
			return false
		end

		for _, key in selected do
			if collision(key, key.t + delta) then
				return false
			end
		end

		return true
	end

	local dt = math.clamp(requested, low, high)
	local direction = if requested < 0 then -1 else 1

	if snapStep and snapStep > 0 then
		local minTick, maxTick =
			math.ceil((anchor.t + low - 1e-12) / snapStep), math.floor((anchor.t + high + 1e-12) / snapStep)
		if minTick > maxTick then
			return nil
		end

		local tick = math.clamp(math.round((anchor.t + dt) / snapStep), minTick, maxTick)

		for distance = 0, maxTick - minTick do
			for _, sign in { direction, -direction } do
				local candidate = tick + distance * sign
				if candidate < minTick or candidate > maxTick then
					continue
				end

				local delta = candidate * snapStep - anchor.t
				if free(delta) then
					return delta
				end
			end
		end

		return nil
	end

	if free(dt) then
		return dt
	end

	local function seek(sign: number): number?
		local current = dt

		if #selected == 1 then
			local t = selected[1].t
			local first, last = if sign > 0 then 1 else #fixed, if sign > 0 then #fixed else 1
			for i = first, last, sign do
				local other = fixed[i]
				local gap, center = Movement.gap(selected[1], other), other.t - t
				if math.abs(current - center) < gap - 1e-12 then
					current = center + sign * gap
				end
			end

			return if free(current) then current else nil
		end

		for _ = 1, #fixed * #selected + 1 do
			local nextDelta = current

			for _, key in selected do
				local other, gap = collision(key, key.t + current)
				if other then
					local edge = other.t - key.t + sign * gap
					nextDelta = if sign > 0 then math.max(nextDelta, edge) else math.min(nextDelta, edge)
				end
			end

			if nextDelta < low - 1e-12 or nextDelta > high + 1e-12 then
				return nil
			end

			if nextDelta == current then
				return if free(current) then current else nil
			end

			current = nextDelta
		end

		return nil
	end

	return seek(direction) or seek(-direction)
end

return Movement
