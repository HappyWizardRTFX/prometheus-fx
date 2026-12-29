--!strict
-- Display geometry only. Times and document ordering belong to ColorGradient.
local Types = require(script.Parent.Parent.Shared.Types)

local Layout = {}
local STOP_WIDTH, GAP, INSET, NUDGE = 14, 2, 13, 16

-- Logical units. Stops join once their 14 px markers touch and keep full width;
-- a crowded capsule scrolls instead of squeezing the markers.
local PITCH, MIN_PITCH = 16, 16
local JOIN_PX, LEAVE_PX = STOP_WIDTH + GAP, STOP_WIDTH + GAP + 3

export type Member = { id: string, t: number, index: number, x: number, offset: number }
export type Caret = { first: number, last: number, x: number }

export type Group = {
	items: { Member },
	carets: { Caret },
	dividers: { number },
	capsule: boolean,
	left: number,
	desired: number,
	width: number,
	content: number,
	pitch: number,
	scroll: boolean,
}

type Run = { first: number, last: number, offsets: { number }, width: number, sum: number, left: number }
export type Held = { id: string, t: number, slot: number, first: number, last: number, detached: boolean }

function Layout.hold(groups: { Group }, id: string): Held?
	for _, group in groups do
		if group.capsule then
			local members = group.items
			for slot, member in members do
				if member.id == id then
					return {
						id = id,
						t = member.t,
						slot = slot,
						first = members[if slot == 1 then 2 else 1].t,
						last = members[if slot == #members then #members - 1 else #members].t,
						detached = false,
					}
				end
			end
		end
	end

	return nil
end

function Layout.updateHold(held: Held, time: number, width: number, _scale: number): boolean
	if held.detached then
		return false
	end

	local separation = math.max(held.first - time, time - held.last)
	held.detached = separation * width >= LEAVE_PX
	return held.detached
end

local function emptyGroup(): Group
	return {
		items = {},
		carets = {},
		dividers = {},
		capsule = false,
		left = 0,
		desired = 0,
		width = 0,
		content = 0,
		pitch = PITCH,
		scroll = false,
	}
end

local function shape(group: Group, pitch: number, _scale: number)
	local items = group.items
	local offset = GAP + STOP_WIDTH / 2
	local previousRun = 0

	table.clear(group.dividers)
	table.clear(group.carets)

	for i, member in items do
		if i > 1 then
			offset += pitch

			if
				member.t ~= items[i - 1].t
				and (previousRun > 1 or (items[i + 1] and items[i + 1].t == member.t))
			then
				table.insert(group.dividers, offset - pitch / 2 + 4)
				offset += 8
			end
		end

		member.offset = offset
		if i == 1 or member.t ~= items[i - 1].t then
			previousRun = 1
			local caret = group.carets[#group.carets]
			if caret and member.x - caret.last < 10 then
				caret.last, caret.x = member.x, (caret.first + member.x) / 2
			else
				table.insert(group.carets, { first = member.x, last = member.x, x = member.x })
			end
		else
			previousRun += 1
		end
	end

	group.pitch = pitch
	group.content = offset + STOP_WIDTH / 2 + GAP
end

local function shrink(group: Group, limit: number, scale: number)
	if group.content > limit and group.pitch > MIN_PITCH then
		shape(group, math.max(MIN_PITCH, group.pitch - (group.content - limit) / (#group.items - 1)), scale)
	end
end

local function center(group: Group): number
	return (group.carets[1].x + group.carets[#group.carets].x) / 2
end

local function size(group: Group, width: number, scale: number)
	group.capsule = #group.items > 1
	group.scroll = false
	if group.capsule then
		shape(group, PITCH, scale)
		shrink(group, width / 2, scale)
		group.width = group.content
		group.desired = center(group) - group.width / 2
	else
		group.width, group.content = STOP_WIDTH, STOP_WIDTH
		group.desired = group.items[1].x - STOP_WIDTH / 2
	end

	group.left = group.desired
end

-- Adjacent capsules first share a packed run. Collapse a boundary only if no
-- translation of that run can enclose both sides' carets.
local function pack(groups: { Group }, width: number, scale: number, frozen: boolean)
	while true do
		local runs: { Run } = {}

		for i, group in groups do
			local r = {
				first = i,
				last = i,
				offsets = { 0 },
				width = group.width,
				sum = group.desired,
				left = group.desired,
			}

			while #runs > 0 do
				local previous = runs[#runs]
				if
					not group.capsule
					or not groups[previous.last].capsule
					or previous.left + previous.width + GAP <= r.left
				then
					break
				end

				local base = previous.width + GAP

				for _, offset in r.offsets do
					table.insert(previous.offsets, base + offset)
				end

				previous.last = r.last
				previous.width = base + r.width
				previous.sum += r.sum - base * #r.offsets
				previous.left = previous.sum / #previous.offsets
				table.remove(runs)
				r = previous
			end

			table.insert(runs, r)
		end

		local mergeAt: number? = nil

		for _, run in runs do
			if run.first == run.last then
				continue
			end

			local minLeft, maxLeft = 0, width - run.width

			-- A strip narrower than two insets must not invert the clamp bounds.
			local inset = math.min(INSET, width / 2)

			for index = run.first, run.last do
				local g = groups[index]
				local offset = run.offsets[index - run.first + 1]
				local first = math.clamp(g.carets[1].x, inset, width - inset)
				local last = math.clamp(g.carets[#g.carets].x, inset, width - inset)
				minLeft = math.max(minLeft, last - offset - g.width + INSET)
				maxLeft = math.min(maxLeft, first - offset - INSET)
			end

			if minLeft > maxLeft + 1e-7 and not frozen then
				for index = run.first, run.last - 1 do
					local a, b = groups[index], groups[index + 1]
					local left = run.left + run.offsets[index - run.first + 1]
					local right = left + a.width + GAP
					if a.carets[#a.carets].x > left + a.width - INSET or b.carets[1].x < right + INSET then
						mergeAt = index
						break
					end
				end

				mergeAt = mergeAt or run.first
				break
			end

			local origin = math.clamp(run.left, math.min(minLeft, maxLeft), math.max(minLeft, maxLeft))

			for index = run.first, run.last do
				groups[index].left = origin + run.offsets[index - run.first + 1]
			end
		end

		if not mergeAt then
			break
		end

		local group = groups[mergeAt]
		local nextGroup = table.remove(groups, mergeAt + 1)
		for _, item in assert(nextGroup, "Missing adjacent stop group").items do
			table.insert(group.items, item)
		end

		size(group, width, scale)
	end
end

local function placement(groups: { Group }, width: number, scale: number)
	for index, group in groups do
		if not group.capsule then
			continue
		end

		local previous, nextGroup = groups[index - 1], groups[index + 1]
		local lo = math.max(0, if previous then previous.left + previous.width + GAP else 0)
		local hi = math.min(width, if nextGroup then nextGroup.left - GAP else width)

		local function moveLeft(distance: number): number
			if not previous or previous.capsule then
				return 0
			end

			local budget = NUDGE + previous.left - previous.desired
			local change = math.clamp(distance, 0, math.max(0, math.min(budget, previous.left)))
			previous.left -= change
			lo = math.max(0, previous.left + previous.width + GAP)

			return change
		end

		local function moveRight(distance: number): number
			if not nextGroup or nextGroup.capsule then
				return 0
			end

			local budget = NUDGE + nextGroup.desired - nextGroup.left
			local change = math.clamp(
				distance,
				0,
				math.max(0, math.min(budget, width - nextGroup.left - nextGroup.width))
			)
			nextGroup.left += change

			hi = math.min(width, nextGroup.left - GAP)
			return change
		end

		local inset = math.min(INSET, width / 2)
		local first = math.clamp(group.carets[1].x, inset, width - inset)
		local last = math.clamp(group.carets[#group.carets].x, inset, width - inset)

		moveLeft(lo - (first - inset))
		moveRight(last + inset - hi)
		shrink(group, hi - lo, scale)

		local need = group.content - (hi - lo)
		if need > 0 then
			local left = moveLeft(need / 2)
			local right = moveRight(need - left)

			-- An endpoint or a fixed neighboring capsule cannot take its share.
			moveLeft(need - left - right)
		end

		local available = math.max(1, hi - lo)
		group.width = math.min(group.content, available, width)
		group.scroll = group.width + 1e-7 < group.content
		local lower, upper =
			math.min(lo, width - group.width), math.min(hi - group.width, width - group.width)

		local wanted = if (previous and previous.capsule) or (nextGroup and nextGroup.capsule)
			then group.left
			else center(group) - group.width / 2

		local a = math.max(lower, last - group.width + inset)
		local b = math.min(upper, first - inset)
		group.left = if a <= b
			then math.clamp(wanted, a, b)
			else math.clamp(wanted, math.max(0, lower), math.max(0, lower, upper))
	end
end

function Layout.calculate(
	keys: { Types.Key },
	width: number,
	scale: number,
	previous: { [string]: string }?,
	locked: { [string]: string }?,
	held: Held?
): ({ Group }, { [string]: string }, { [string]: string })
	width = math.max(1, width)
	local groups: { Group } = {}
	local frozenGroups: { [string]: Group } = {}
	local pairs: { [string]: string } = {}
	local last: Member? = nil
	local group: Group? = nil
	local dragged: Member? = nil

	for index, key in keys do
		local member = { id = key.id, t = key.t, index = index, x = key.t * width, offset = 0 }

		if held and key.id == held.id then
			dragged = member
			continue
		end

		local owner = locked and (locked[key.id] or key.id)
		if owner then
			group = frozenGroups[owner]
		else
			local threshold = if last and previous and previous[last.id] == key.id then LEAVE_PX else JOIN_PX
			if not last or member.x - last.x >= threshold then
				group = nil
			else
				pairs[last.id] = member.id
			end
		end

		if not group then
			local fresh = emptyGroup()
			group = fresh
			table.insert(groups, fresh)

			if owner then
				frozenGroups[owner] = fresh
			end
		end

		table.insert(assert(group, "Missing stop group").items, member)
		last = member
	end

	if held and dragged and not held.detached and locked then
		local owner = frozenGroups[locked[held.id]]
		if owner then
			-- Until it leaves, keep the pressed slot independent of the authored Time.
			dragged.t, dragged.x = held.t, held.t * width
			table.insert(owner.items, math.min(held.slot, #owner.items + 1), dragged)
			dragged = nil
		end
	end

	for _, item in groups do
		size(item, width, scale)
	end

	if width >= 2 * INSET then
		pack(groups, width, scale, locked ~= nil)
	end

	placement(groups, width, scale)

	if dragged then
		-- A held stop passes above neighboring capsules without joining or pushing them.
		local single = emptyGroup()
		single.items[1] = dragged
		size(single, width, scale)
		table.insert(groups, single)
	end

	local membership: { [string]: string } = {}

	for _, result in groups do
		for _, member in result.items do
			membership[member.id] = result.items[1].id
		end
	end

	return groups, pairs, membership
end

return Layout
