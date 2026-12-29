--!strict
local ActionHistory = require(script.Parent.ActionHistory)
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local HttpService = game:GetService("HttpService")
local Session = require(script.Parent.Parent.editor.EditorSession)

local History = {}
function History.new(): Session.History
	local recordingNames: { [string]: string } = {}

	return {
		begin = function(label)
			local name = (label or "PrometheusFX.Edit") .. "." .. HttpService:GenerateGUID(false)
			local token = ChangeHistoryService:TryBeginRecording(name, label or "PFX: Edit curve")
			if token then
				recordingNames[token] = name
			end

			return token
		end,

		finish = function(token, commit)
			local operation = if commit == false
				then Enum.FinishRecordingOperation.Cancel
				else Enum.FinishRecordingOperation.Commit
			ActionHistory.finishRecording(token, operation, recordingNames[token])
			recordingNames[token] = nil
		end,
	}
end

return History
