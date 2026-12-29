--!strict
-- Reads what every row must show.
local Scope = require(script.Parent.Parent.Scope)
local Amount = require(script.Parent.Parent.Parent.studio.GroupAmount)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Context = require(script.Parent.Context)

local RowState = {}

-- Creates readRows.
function RowState.create(card: Context.Context)
	local ports = card.ports
	local queue = card.queue
	local actions = card.actions
	local rows = card.rows
	local picked = card.picked

	local function readRows()
		local members: { any } = if ports.members then ports.members() else {}
		local ids = {}

		for i, e in members do
			if i > Context.MAX_ROWS then
				break
			end

			ids[i] = e:GetDebugId()
		end

		card.overflow = math.max(0, #members - Context.MAX_ROWS)
		local joined = table.concat(ids, "|")
		if joined ~= card.memberKey then
			card.lastPress = nil
			card.memberKey = joined

			if card.anchor or next(picked) then
				local present = {}

				for _, emitter in members do
					present[emitter] = true
				end

				for emitter in picked do
					if not present[emitter] then
						picked[emitter] = nil
					end
				end

				if card.anchor and not present[card.anchor] then
					card.anchor = nil
				end
			end

			card.rowScope:destroy()

			if card.preparedRows and #card.preparedRows.views ~= math.min(#members, Context.MAX_ROWS) then
				card.preparedRows.dispose()
			end

			if card.preparedRows then
				card.rowScope, card.views = card.preparedRows.scope, card.preparedRows.views
				card.preparedRows = nil
			else
				card.rowScope = Scope.new()

				for _, view in card.views do
					view.frame:Destroy()
				end

				table.clear(card.views)

				for action in actions do
					if string.match(action, "^row%d") or string.match(action, "^eye%d") then
						actions[action] = nil
					end
				end
			end

			for i, e in members do
				if i > Context.MAX_ROWS then
					break
				end

				card.rowScope:track(e.AttributeChanged:Connect(function(attribute)
					if
						Schema.isRuntimeKey(attribute)
						or attribute == "EmitCount"
						or attribute == "EmitDelay"
					then
						card.dirty = true
						queue()
					end
				end))

				card.rowScope:track(e:GetPropertyChangedSignal("Rate"):Connect(function()
					card.dirty = true
					queue()
				end))

				card.rowScope:track(e:GetPropertyChangedSignal("Name"):Connect(function()
					card.dirty = true
					queue()
				end))
			end

			card.dirty = true
		end

		if not card.dirty then
			return
		end

		card.dirty = false
		table.clear(rows)
		local seen: { [string]: number } = {}

		for i, e in members do
			if i > Context.MAX_ROWS then
				break
			end

			seen[e.Name] = (seen[e.Name] or 0) + 1
			table.insert(rows, {
				emitter = e,
				config = Amount.read(e),
				name = e.Name,
				controlled = Amount.controlled(e),
			})
		end

		local index: { [string]: number } = {}

		for _, row in rows do
			if (seen[row.name] or 0) > 1 then
				index[row.name] = (index[row.name] or 0) + 1
				local path = if ports.parentLabel then ports.parentLabel(row.emitter) else nil
				if path then
					row.parentLabel = path
				else
					row.name ..= "  #" .. index[row.name]
				end
			end
		end

		local present = {}

		for _, row in rows do
			present[row.emitter] = true
		end

		for emitter in card.opened do
			if not present[emitter] then
				card.closeEditor(emitter)
			end
		end
	end
	card.readRows = readRows
end

return RowState
