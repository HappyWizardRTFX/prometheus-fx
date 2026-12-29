--!strict
-- Reads the emitters of the group.
local Gui = require(script.Parent.Parent.Gui)
local Scope = require(script.Parent.Parent.Scope)
local Context = require(script.Parent.Context)

local RowData = {}

-- Creates the function that reads the group.
function RowData.create(card: Context.Context)
	local ports = card.ports
	local detailRows = card.detailRows

	card.expanded = false
	card.detailsKey = nil
	card.timerStamp = nil
	card.actions = {}
	card.rows = {}
	card.views = {}
	card.memberKey = ""
	card.overflow = 0
	card.dirty = true
	card.picked = {}

	card.anchor = nil
	card.lastPress = nil

	local function rebuild(skipped: { Context.Skipped })
		local parts = {}

		for _, entry in skipped do
			table.insert(
				parts,
				string.format("%d:%s%d:%s", #entry.name, entry.name, #entry.reason, entry.reason)
			)
		end

		local key = table.concat(parts, "\1")
		if key == card.detailsKey then
			return
		end

		card.detailsKey = key
		card.detailScope:destroy()
		card.detailScope = Scope.new()

		for _, row in detailRows do
			row:Destroy()
		end

		table.clear(detailRows)

		if not card.expanded then
			return
		end

		for i, entry in skipped do
			local row = Gui.frame(card.viewport, { Name = "Reason" .. i, BackgroundTransparency = 1 })
			local name = Gui.label(row, {
				Name = "Emitter",
				Text = entry.name,
				TextSize = 10,
				RichText = false,
				Size = UDim2.new(1, 0, 0, 14),
			})

			local reason = Gui.label(row, {
				Name = "Reason",
				Text = entry.reason,
				TextSize = 10,
				TextColor3 = card.secondary,
				RichText = false,
				Position = UDim2.fromOffset(0, 14),
				Size = UDim2.new(1, 0, 0, 14),
			})
			Gui.textMinimum(reason, 3)

			ports.hint(name, entry.name, card.detailScope)
			ports.hint(reason, entry.reason, card.detailScope)
			table.insert(detailRows, row)
		end
	end
	card.rebuild = rebuild
end

return RowData
