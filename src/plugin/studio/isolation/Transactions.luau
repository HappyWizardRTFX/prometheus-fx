--!strict
-- Makes one Undo step of a change.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local History = game:GetService("ChangeHistoryService")
local Http = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Marker = require(script.Parent.Parent.IsolationMarker)
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Transactions = {}

-- Creates transact.
function Transactions.create(solo: Context.Context)
	local records = solo.records
	local finishPending = solo.finishPending

	local function transact(label: string, change: () -> (), appendTo: Context.Insertion?): (boolean, string)
		if solo.closed then
			return false, "Emitter isolation is closed."
		end

		if RunService:IsRunning() then
			return false, "Emitter isolation is available in Edit mode."
		end

		if solo.mutating or not finishPending() then
			return false, solo.message
		end

		local previousRecord = nil

		if appendTo then
			local canUndo, waypoint = History:GetCanUndo()
			if
				not canUndo
				or (waypoint ~= appendTo.name and waypoint ~= appendTo.display and waypoint ~= appendTo.token)
			then
				appendTo = nil
			else
				previousRecord = records[appendTo.name]
			end
		end

		local name = if appendTo then appendTo.name else "PrometheusFX.Isolation." .. Http:GenerateGUID(false)
		local display = if appendTo
			then appendTo.display or appendTo.name
			else "PFX: " .. label .. " [" .. name:sub(-6) .. "]"

		local began, token = pcall(function()
			return solo.transaction.begin(name, display)
		end)
		if not began or not token then
			return false, "Finish the current Studio edit before changing emitter isolation."
		end

		solo.captureExternal()
		local before = Helpers.copy(solo.state)

		local rollback: {
			[ParticleEmitter]: { enabled: boolean, name: string, marker: any, legacyMarker: any, preview: any },
		} =
			{}
		solo.journal = rollback
		solo.mutating = true

		local ok, err = xpcall(function()
			change()
			solo.synchronize()
		end, debug.traceback)
		if not ok then
			for emitter, value in rollback do
				pcall(function()
					SourceEnabled.rollback(emitter, value.preview)
					emitter.Enabled, emitter.Name = value.enabled, value.name
					emitter:SetAttribute(Marker.attribute, value.marker)
					emitter:SetAttribute(Marker.legacy, value.legacyMarker)
				end)
			end

			solo.state = before
		end

		solo.journal = nil
		solo.endMutation()
		solo.watchState()

		local record = { before = before, after = Helpers.copy(solo.state) }

		if ok and appendTo and previousRecord then
			record.before = previousRecord.before

			for alias, value in records do
				if value == previousRecord then
					records[alias] = record
				end
			end

			records[appendTo.name] = record

			if appendTo.display then
				records[appendTo.display] = record
			end

			if appendTo.token then
				records[appendTo.token] = record
			end
		end

		-- Foreign insertion does not change masks; native Undo/Redo owns its objects.
		-- Do not alias its reusable action name to one occurrence's cached Saved map.
		if not appendTo or previousRecord then
			solo.keepRecord(record)
			records[name], records[display], records[token :: string] = record, record, record
		end

		solo.pending = {
			token = token :: string,
			operation = if ok
				then (if appendTo
					then Enum.FinishRecordingOperation.Append
					else Enum.FinishRecordingOperation.Commit)
				else Enum.FinishRecordingOperation.Cancel,
		}

		local finished = finishPending()
		if ok and finished then
			solo.message = ""

			if label ~= "Update emitter isolation" then
				solo.notice = ""
			elseif not appendTo and solo.notice == "" then
				solo.notice =
					"Inserted emitters use a separate Undo step (insertion history could not be identified)."
			end
		elseif not ok then
			solo.message = "Emitter isolation failed: " .. ErrorText.clean(err)
		end

		solo.notify()
		return ok and finished, solo.message
	end
	solo.transact = transact
end

return Transactions
