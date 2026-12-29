--!strict
-- Follows Undo and Redo.
local History = game:GetService("ChangeHistoryService")
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local UndoHistory = {}

-- Connects Undo and Redo.
function UndoHistory.create(solo: Context.Context)
	local connections = solo.connections

	local function history(waypoint: string, redo: boolean)
		solo.insertion, solo.currentRecording = nil, nil
		local record = solo.records[waypoint]
		if record and not solo.closed then
			solo.state = Helpers.copy(if redo then record.after else record.before)
			solo.watchState()
			solo.message = ""

			if record.released then
				solo.notice = ""
			end

			solo.notify()
		end
	end

	table.insert(
		connections,
		History.OnUndo:Connect(function(name)
			history(name, false)
		end)
	)

	table.insert(
		connections,
		History.OnRedo:Connect(function(name)
			history(name, true)
		end)
	)
end

return UndoHistory
