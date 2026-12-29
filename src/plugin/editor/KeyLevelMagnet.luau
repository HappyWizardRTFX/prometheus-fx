--!strict
local Magnet = {}

export type Source = { value: number, time: number, index: number }

function Magnet.new(sources: { Source })
	local held: Source? = nil
	local offset, remaining = 0, 0

	return function(
		raw: number,
		unitsPerPixel: number,
		low: number,
		high: number,
		enabled: boolean,
		seconds: number
	): (number, Source?, boolean)
		local previous = held

		if held and enabled and math.abs(raw - held.value) <= 12 * unitsPerPixel then
			return held.value, held, true
		end

		held = nil

		if enabled then
			local distance = math.huge

			for _, level in sources do
				local gap = math.abs(raw - level.value)
				if
					level.value >= low
					and level.value <= high
					and gap <= 6 * unitsPerPixel
					and gap < distance
				then
					held, distance = level, gap
				end
			end
		end

		if held then
			offset, remaining = 0, 0
			return held.value, held, true
		end

		if previous then
			offset, remaining = previous.value - raw, 0.08
		elseif remaining > 0 then
			remaining = math.max(0, remaining - math.max(0, seconds))
		end

		return raw + offset * remaining / 0.08, nil, remaining > 0
	end
end

export type Pair = { key: Source, target: Source, delta: number, gap: number }

function Magnet.group(sources: { Source }, keys: { Source }, primaryIndex: number)
	local sorted = table.clone(sources)
	table.sort(sorted, function(a, b)
		return if a.value == b.value then a.index < b.index else a.value < b.value
	end)

	local held: Pair? = nil
	local offset, remaining = 0, 0

	local function gap(p: Pair, raw: number, units: number): number
		return math.abs(p.delta - raw) / units
	end

	return function(
		raw: number,
		units: number,
		low: number,
		high: number,
		enabled: boolean,
		seconds: number
	): (number, Pair?, boolean, { Pair }?)
		if low > high then
			held, offset, remaining = nil, 0, 0
			return 0, nil, false, nil
		end

		local previous = held
		units = math.max(units, 1e-12)
		local keep = previous
			and enabled
			and previous.delta >= low
			and previous.delta <= high
			and gap(previous, raw, units) <= 12

		local best: Pair? = nil

		if enabled then
			for _, key in keys do
				local first = 1
				while first <= #sorted do
					local last = first
					while last < #sorted and sorted[last + 1].value - sorted[last].value < 8 * units do
						last += 1
					end

					local target: Source? = nil

					for i = first, last do
						local s = sorted[i]
						local dv = s.value - key.value
						if
							dv >= low
							and dv <= high
							and math.abs(dv - raw) <= 6 * units
							and (not target or math.abs(s.time - key.time) < math.abs(target.time - key.time))
						then
							target = s
						end
					end

					if target then
						local delta = target.value - key.value
						local g = math.abs(delta - raw) / units
						local tie = best and math.abs(g - best.gap) < 0.5
						local wins = not best
							or (
								if tie and best
									then if (key.index == primaryIndex)
											~= (best.key.index == primaryIndex)
										then key.index == primaryIndex
										else math.abs(target.time - key.time) < math.abs(
											best.target.time - best.key.time
										)
									else g < (if best then best.gap else math.huge)
							)

						if wins then
							best = { key = key, target = target, delta = delta, gap = g }
						end
					end

					first = last + 1
				end
			end
		end

		held = if keep
				and previous
				and (not best or gap(previous, raw, units) - best.gap < 3)
			then previous
			else best
		local chosen = held
		if chosen then
			offset, remaining = 0, 0
			local guides = { chosen }

			for _, key in keys do
				if key.index == chosen.key.index then
					continue
				end

				local near: Source? = nil

				for _, target in sorted do
					if
						math.abs(key.value + chosen.delta - target.value) <= 0.5 * units
						and (not near or math.abs(target.time - key.time) < math.abs(near.time - key.time))
					then
						near = target
					end
				end

				if near then
					table.insert(guides, { key = key, target = near, delta = chosen.delta, gap = 0 })
				end
			end

			return chosen.delta, chosen, true, guides
		end

		if previous then
			offset, remaining = previous.delta - raw, 0.08
		elseif remaining > 0 then
			remaining = math.max(0, remaining - math.max(0, seconds))
		end

		return math.clamp(raw + offset * remaining / 0.08, low, high), nil, remaining > 0, nil
	end
end

return Magnet
