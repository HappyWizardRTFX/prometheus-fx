--!strict
-- Gives an emitter back when nothing mutes it any more.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local History = game:GetService("ChangeHistoryService")
local Http = game:GetService("HttpService")
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Releasing = {}

-- Creates the functions that give an emitter back.
function Releasing.create(solo: Context.Context)
	local transaction = solo.transaction
	local records = solo.records
	local pendingReleases = solo.pendingReleases
	local releaseCurrent = solo.releaseCurrent
	local statusChanged = solo.statusChanged

	-- An emitter released by hand sits out only the Solo it was released from.
	-- Choosing it again, or ending that Solo, makes it an ordinary emitter.
	local function forgetReleased(chosen: Context.Mask)
		for emitter in chosen do
			solo.state.excluded[emitter] = nil
		end

		if solo.state.global == nil and next(solo.state.groups) == nil then
			table.clear(solo.state.excluded)
		end
	end
	solo.forgetReleased = forgetReleased

	local function finishPending(): boolean
		if not solo.pending then
			return true
		end

		local value = solo.pending
		local ok, err = pcall(function()
			transaction.finish(value.token, value.operation)
		end)
		if ok then
			solo.pending = nil
		else
			solo.message = "Finishing emitter isolation history: " .. ErrorText.clean(err)
		end

		return ok
	end
	solo.finishPending = finishPending

	local function releaseTag(emitter: ParticleEmitter, release: Context.PendingRelease): boolean
		local name = "PrometheusFX.ReleaseSoloMarker." .. Http:GenerateGUID(false)
		local began, token = pcall(transaction.begin, name, "PFX: Restore released emitter")
		if not began or not token then
			solo.notice = "Finish the current Studio edit to restore the released emitter."
			statusChanged()
			return false
		end

		local previous = release.saved
		local before = Helpers.copy(solo.state)
		local restoredName = if emitter.Name == previous.expectedName then previous.name else emitter.Name
		local restoredEnabled = previous.enabled and not SourceEnabled.owns(emitter)
		local rollback: { [ParticleEmitter]: Context.Written } = {}

		solo.mutating = true
		solo.journal = rollback

		local ok, problem = pcall(function()
			assert(releaseCurrent(emitter, release), "Solo ownership changed before release.")
			solo.write(emitter, previous.enabled, restoredName, nil, release)
		end)

		solo.journal = nil

		if ok then
			solo.state.saved[emitter], solo.state.excluded[emitter] = nil, true

			if solo.state.global then
				solo.state.global[emitter] = nil
			end

			for _, members in solo.state.groups do
				members[emitter] = nil
			end

			if not next(solo.state.saved) then
				solo.state.global = nil
				table.clear(solo.state.groups)
				table.clear(solo.state.excluded)
				solo.earlier = false
			end
		else
			local original = rollback[emitter]
			if original then
				local leaseRestored, leaseFailure = pcall(function()
					SourceEnabled.rollback(emitter, original.preview)
					return true
				end)

				local restored, failure = pcall(function()
					if emitter.Enabled == restoredEnabled then
						emitter.Enabled = original.enabled
					end

					if emitter.Name == restoredName then
						emitter.Name = original.name
					end

					return true
				end)

				if not restored then
					problem = ErrorText.clean(problem) .. " " .. ErrorText.clean(failure)
				end

				if not leaseRestored then
					problem = ErrorText.clean(problem) .. " " .. ErrorText.clean(leaseFailure)
				end
			end

			solo.notice = "Could not restore the released emitter: " .. ErrorText.clean(problem)
		end

		local replay = { before = before, after = Helpers.copy(solo.state), released = emitter }
		solo.keepRecord(replay)
		records[name] = replay
		solo.endMutation()

		-- Cancel can revert independent writes made by synchronous Studio listeners.
		-- A failed release restores its own changes before finishing this recording.
		solo.pending = { token = token, operation = Enum.FinishRecordingOperation.Commit }

		if finishPending() and ok and not solo.state.saved[emitter] then
			solo.notice = emitter.Name
				.. (if previous.enabled then " turned back on: " else " left Solo: ")
				.. "its PFX_Muted tag was removed."
			local text = solo.notice
			task.delay(3, function()
				if not solo.closed and solo.notice == text then
					solo.notice = ""
					statusChanged()
				end
			end)
		end

		solo.watchState()
		statusChanged()
		return true
	end

	solo.queueReleases = function()
		if solo.closed or solo.releaseQueued or next(pendingReleases) == nil then
			return
		end

		solo.releaseQueued = true
		task.defer(function()
			solo.releaseQueued = false

			if solo.closed or solo.mutating or not finishPending() or History:IsRecordingInProgress() then
				return
			end

			for emitter, release in table.clone(pendingReleases) do
				if pendingReleases[emitter] ~= release then
					continue
				end

				local canRedo, redoName = History:GetCanRedo()
				local replay = if canRedo and redoName then records[redoName] else nil
				local obsolete = not releaseCurrent(emitter, release)
					or (replay and replay.released == emitter)
				if not obsolete and not releaseTag(emitter, release) then
					break
				end

				if pendingReleases[emitter] == release then
					pendingReleases[emitter] = nil
				end

				if History:IsRecordingInProgress() then
					break
				end
			end
		end)
	end
end

return Releasing
