--!strict
-- What is muted now, and what the emitters looked like before.
local ActionHistory = require(script.Parent.Parent.ActionHistory)
local History = game:GetService("ChangeHistoryService")
local Context = require(script.Parent.Context)

local State = {}

local HISTORY_LIMIT = 256

-- Sets the starting state.
function State.create(solo: Context.Context)
	local options = solo.options

	solo.owner = if options and options.owner ~= nil
		then options.owner
		else game:GetService("StudioService"):GetUserId()

	solo.recoveryRoot = if options and options.recoveryRoot then options.recoveryRoot else solo.root
	solo.transaction = solo.transactions
		or {
			begin = function(name, display)
				return History:TryBeginRecording(name, display)
			end,

			finish = function(token, operation)
				ActionHistory.finishRecording(token, operation)
			end,
		}

	solo.state = {
		global = nil,
		groups = {},
		saved = {},
		excluded = setmetatable({}, { __mode = "k" }) :: any,
		explorerNames = options ~= nil and options.explorerNames == true,
	}

	local records: { [string]: Context.Replay } = {}
	solo.records = records
	local recordOrder: { Context.Replay } = {}
	solo.recordOrder = recordOrder
	local function keepRecord(record: Context.Replay)
		table.insert(recordOrder, record)

		if #recordOrder > HISTORY_LIMIT then
			local expired = table.remove(recordOrder, 1)

			for key, stored in records do
				if stored == expired then
					records[key] = nil
				end
			end
		end
	end
	solo.keepRecord = keepRecord

	solo.connections = {}
	solo.watchers = {}
	solo.issues = {}
	solo.earlier = false
	solo.journal = nil
	solo.pending = nil
	solo.closed, solo.queued, solo.mutating = false, false, false
	solo.additions = {}
	solo.additionRecordings = {}
	solo.currentRecording = nil

	solo.insertion = nil
	solo.message = ""
	solo.notice = ""
	solo.recoveryIssue = ""
	solo.summaryDirty, solo.cachedSummary, solo.statusQueued = true, "", false
	solo.cachedCount, solo.cachedNames = 0, ""
	solo.pendingReleases = {}
	solo.pendingMarkers = {}
	solo.releaseQueued = false
	solo.queueReleases = function() end
end

return State
