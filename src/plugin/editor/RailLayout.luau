--!strict
local Rail = { minimum = 32, maximum = 44 }
Rail.defaultOrder = table.freeze({ "Curves", "Emitter", "Texture", "Solo", "Select", "Paths", "New" })
Rail.primary = table.freeze({ "Curves", "Emitter", "Texture" })

-- P499: how many order slots sit in the upper bank (0..7); the rest stack at the bottom.
Rail.defaultTop = 3

function Rail.topCount(x: any): number
	return if type(x) == "number" and x == x
		then math.clamp(math.round(x), 0, #Rail.defaultOrder)
		else Rail.defaultTop
end

export type State = { order: { string }, hidden: { string } }

local function permutation(order: any, size: number): boolean
	if type(order) ~= "table" or #order ~= size then
		return false
	end

	local seen = {}

	for index, name in order do
		if
			type(index) ~= "number"
			or index % 1 ~= 0
			or index < 1
			or index > size
			or not table.find(Rail.defaultOrder, name)
			or (size == 6 and name == "Paths")
			or seen[name]
		then
			return false
		end

		seen[name] = true
	end

	return true
end

function Rail.valid(order: any): boolean
	return permutation(order, #Rail.defaultOrder)
end

function Rail.project(order: any, hidden: any): State
	local names = if Rail.valid(order) or permutation(order, 6)
		then table.clone(order)
		else table.clone(Rail.defaultOrder)
	if #names == 6 then
		-- Keep the original Paths insertion for custom six-slot layouts.
		local before = if table.concat(names, ",") == "Curves,Emitter,Texture,Solo,Select,New"
			then "New"
			else "Solo"
		local index = assert(table.find(names, before), "Legacy rail slot missing")
		table.insert(names, index, "Paths")
	end

	local requested: { [string]: boolean } = {}

	if type(hidden) == "table" then
		for _, name in hidden do
			if type(name) == "string" and table.find(Rail.defaultOrder, name) then
				requested[name] = true
			end
		end
	end

	if requested.Curves and requested.Emitter and requested.Texture then
		-- Recover a readable editor from a malformed legacy record.
		requested.Curves = false
	end

	local hiddenOrder: { string } = {}

	for _, name in Rail.defaultOrder do
		if requested[name] then
			table.insert(hiddenOrder, name)
		end
	end

	return { order = names, hidden = hiddenOrder }
end

function Rail.withVisibility(state: State, name: string, visible: boolean): (State?, string?)
	if not table.find(Rail.defaultOrder, name) then
		return nil, "Unknown left-column icon."
	end

	local hidden = table.clone(state.hidden)
	local index = table.find(hidden, name)
	if visible == (index == nil) then
		return nil, nil
	end

	if visible and index then
		table.remove(hidden, index)
	else
		table.insert(hidden, name)
	end

	local nextState = Rail.project(state.order, hidden)
	if not visible and not table.find(nextState.hidden, name) then
		return nil, "Keep at least one of Curves, Emitter, Texture."
	end

	-- The recovery rule may have surfaced a different module.
	if not visible and #nextState.hidden ~= #hidden then
		return nil, "Keep at least one of Curves, Emitter, Texture."
	end

	return nextState, nil
end

function Rail.width(x: any): number
	return if type(x) == "number" and x == x
		then math.clamp(math.round(x), Rail.minimum, Rail.maximum)
		else Rail.maximum
end

function Rail.measure(raw: number)
	local w = Rail.width(raw)
	local b = math.max(22, math.round(28 * w / Rail.maximum))

	return {
		w = w,
		b = b,
		x = math.floor((w - b) / 2),
		labels = w >= 40,
		pixels = if w >= 40 then 18 elseif w >= 36 then 16 else 14,
		step = b + (if w >= 40 then 24 else 12),
	}
end

return Rail
