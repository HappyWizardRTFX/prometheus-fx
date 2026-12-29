--!strict
-- Chooses rows with Shift and Ctrl, and opens a row.
local Input = require(script.Parent.Parent.InputAdapter)
local GroupFields = require(script.Parent.Parent.GroupEmitterFields)
local Context = require(script.Parent.Context)

local Picking = {}

-- Creates the functions that choose and open rows.
function Picking.create(card: Context.Context)
	local input = card.input
	local ports = card.ports
	local opened = card.opened
	local rows = card.rows
	local picked = card.picked

	-- Rows -------------------------------------------------------------------
	local function selectedMembers(): { any }
		local selected = {}

		if not next(picked) then
			return selected
		end

		local members: { any } = if ports.members then ports.members() else {}
		for _, emitter in members do
			if picked[emitter] then
				table.insert(selected, emitter)
			end
		end

		return selected
	end
	card.selectedMembers = selectedMembers

	local function pick(index: number, shift: boolean): boolean
		local row = rows[index]
		if not row then
			return false
		end

		local first: number? = nil

		if shift and card.anchor then
			for i, value in rows do
				if value.emitter == card.anchor then
					first = i
					break
				end
			end
		end

		if first then
			for i = math.min(first, index), math.max(first, index) do
				picked[rows[i].emitter] = true
			end
		else
			picked[row.emitter] = not picked[row.emitter]
			card.anchor = row.emitter
		end

		card.render()
		return true
	end

	local function rowPress(index: number, event: InputObject): boolean
		local view = card.views[index]
		local row = rows[index]
		if
			not view
			or not row
			or not card.root.Visible
			or not Input.isButton(event, "Left")
			or input:isBlocked(event, view.frame)
			or not input:claimPress(event)
		then
			card.lastPress = nil
			return false
		end

		input:captureModifiers(event)
		input:blockPress(event)
		local previous = card.lastPress

		card.lastPress = nil
		local keys = input.modifiers
		local shift = keys.LeftShift == true or keys.RightShift == true
		if
			ports.openEmitter
			and not (shift or keys.LeftControl or keys.RightControl or keys.LeftAlt or keys.RightAlt)
		then
			local emitter = row.emitter
			local now, point, generation = os.clock(), input:position(view.frame), ports.generation()
			if
				previous
				and previous.emitter == emitter
				and previous.generation == generation
				and now - previous.at <= 0.35
				and (point - previous.point).Magnitude <= 7
			then
				-- The first click picked a preview layer. Undo only that transient
				-- pick so a double-click cannot narrow the group's playback scope.
				if previous.picked then
					picked[emitter] = true
				else
					picked[emitter] = nil
				end

				card.anchor = previous.anchor

				if not ports.openEmitter(emitter) then
					card.render()
				end

				return true
			end

			card.lastPress = {
				emitter = emitter,
				generation = generation,
				at = now,
				point = point,
				anchor = card.anchor,
				picked = picked[emitter],
			}
		end

		return pick(index, shift)
	end
	card.rowPress = rowPress

	local function solo(index: number): boolean
		card.lastPress = nil
		local row = rows[index]
		if not row or not ports.solo then
			return false
		end

		local ok, failure = ports.solo(row.emitter, if picked[row.emitter] then selectedMembers() else nil)
		card.note = if ok then "" else failure
		card.render()

		return ok
	end
	card.solo = solo

	local function toggleOpen(index: number): boolean
		card.lastPress = nil
		local row = rows[index]
		if not row then
			return false
		end

		if opened[row.emitter] then
			card.closeEditor(row.emitter)
		else
			local emitter = row.emitter
			opened[emitter] = GroupFields.new(card.list, input, emitter, ports.hint, card.queue, function()
				if ports.committed then
					ports.committed(emitter)
				end
			end)

			card.lastOpen = emitter
		end

		card.render()
		return true
	end
	card.toggleOpen = toggleOpen
end

return Picking
