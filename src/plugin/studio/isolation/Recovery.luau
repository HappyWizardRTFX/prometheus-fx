--!strict
-- Restores emitters after Studio closed while some were muted.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local History = game:GetService("ChangeHistoryService")
local Http = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Marker = require(script.Parent.Parent.IsolationMarker)
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local SpawnMute = require(script.Parent.Parent.SpawnMute)
local Context = require(script.Parent.Context)

local Recovery = {}

-- Creates collectRecovery.
function Recovery.create(solo: Context.Context)
	local owner = solo.owner
	local recoveryRoot = solo.recoveryRoot
	local transaction = solo.transaction
	local issues = solo.issues
	local finishPending = solo.finishPending

	local function collectRecovery()
		solo.recoveryIssue = ""
		local broken = 0
		table.clear(issues)

		local repairs: { [ParticleEmitter]: { name: string, record: Marker.Record } } = {}
		local emitters = recoveryRoot:QueryDescendants("ParticleEmitter")
		local cleanup: { [ParticleEmitter]: boolean } = {}

		for _, object in emitters do
			if not object:IsA("ParticleEmitter") then
				continue
			end

			local _, problem = Marker.read(object)
			local invalid = not solo.state.saved[object] and problem ~= nil
			if invalid or SourceEnabled.recoverable(object) or SpawnMute.recoverable(object) then
				cleanup[object] = invalid
			end

			if invalid then
				broken += 1
				table.insert(issues, object)
			end
		end

		if next(cleanup) then
			local token: string? = nil
			local ready = solo.mutating
			if not ready and not RunService:IsRunning() and finishPending() then
				local started, receipt = pcall(
					transaction.begin,
					"PrometheusFX.RecoverEmitter." .. Http:GenerateGUID(false),
					"PFX: Recover emitter state"
				)
				if started and receipt then
					token, ready = receipt, true
				end
			end

			if ready then
				local restored = pcall(function()
					for emitter, invalid in cleanup do
						if emitter:IsDescendantOf(recoveryRoot) then
							SourceEnabled.recover(emitter)
							SpawnMute.recover(emitter)

							if invalid then
								local _, problem = Marker.read(emitter)
								if problem then
									Marker.set(emitter, nil)
								end
							end
						end
					end
				end)

				if token then
					solo.pending = { token = token, operation = Enum.FinishRecordingOperation.Commit }
					restored = finishPending() and restored
				end

				if not restored then
					solo.recoveryIssue = "Could not finish emitter recovery."
				end
			else
				solo.recoveryIssue = "Finish the current Studio edit to recover emitter state."
			end
		end

		for _, object in emitters do
			if not object:IsA("ParticleEmitter") then
				continue
			end

			if solo.state.saved[object] then
				continue
			end

			local marker, problem = Marker.read(object)
			if marker and marker.owner ~= owner then
				solo.recoveryIssue = "Solo belongs to another Studio user."
				continue
			end

			if not problem and marker then
				local enabled, name = Marker.original(object, marker)
				if
					marker.v == 3
					and object.Enabled
						== solo.nativeEnabled(object, marker.enabled, marker.expectedEnabled)
				then
					enabled = marker.enabled
				end

				solo.state.saved[object] = {
					enabled = enabled,
					name = name,
					expectedEnabled = object.Enabled,
					expectedName = object.Name,
					foreignName = object.Name ~= marker.expectedName,
				}

				local restored = if not solo.state.explorerNames
						and object.Name == marker.expectedName
					then name
					else object.Name
				if restored ~= object.Name or marker.v < 3 then
					repairs[object] = { name = restored, record = marker }
				end
			end
		end

		-- A suffix is never evidence. Repair names only from a validated exact
		-- last-owned write, and migrate legacy markers in the same recording.
		if next(repairs) then
			local started, token = pcall(transaction.begin, "PrometheusFX.FixSoloNames", "Fix Solo names")
			if started and token then
				local old: { [ParticleEmitter]: { name: string, marker: any, legacy: any } } = {}
				solo.mutating = true

				local repaired = pcall(function()
					for object, repair in repairs do
						local saved = solo.state.saved[object]
						if not saved or object.Name ~= saved.expectedName then
							continue
						end

						old[object] = {
							name = object.Name,
							marker = object:GetAttribute(Marker.attribute),
							legacy = object:GetAttribute(Marker.legacy),
						}

						solo.write(
							object,
							object.Enabled,
							repair.name,
							Marker.encode(
								owner,
								saved.enabled,
								saved.name,
								repair.record.expectedEnabled,
								if solo.state.explorerNames then repair.name else nil,
								saved.expectedEnabled
							)
						)

						saved.expectedName = object.Name
					end
				end)

				if not repaired then
					for object, previous in old do
						pcall(function()
							object.Name = previous.name
							object:SetAttribute(Marker.attribute, previous.marker)
							object:SetAttribute(Marker.legacy, previous.legacy)
							solo.state.saved[object].expectedName = previous.name
						end)
					end
				end

				solo.endMutation()

				local finished = pcall(
					transaction.finish,
					token,
					if repaired
						then Enum.FinishRecordingOperation.Commit
						else Enum.FinishRecordingOperation.Cancel
				)

				if not repaired or not finished then
					solo.recoveryIssue = "Could not finish fixing Solo names. Check the affected emitters."
				end
			else
				solo.recoveryIssue = "Finish the current Studio edit to fix Solo names."
			end
		end

		if broken > 0 then
			solo.recoveryIssue = ErrorText.clean(broken)
				.. (if broken == 1 then " emitter had a broken Solo tag" else " emitters had broken Solo tags")
				.. " — check Enabled"
		end
	end
	solo.collectRecovery = collectRecovery
end

-- Creates the functions that restore everything.
function Recovery.createRestore(solo: Context.Context)
	local notify = solo.notify
	local watchState = solo.watchState
	local transact = solo.transact
	local collectRecovery = solo.collectRecovery

	local function restore(): (boolean, string)
		if not solo.finishPending() then
			return false, solo.message
		end

		collectRecovery()

		if not solo.state.global and not next(solo.state.groups) and not next(solo.state.saved) then
			solo.message = ""
			notify()
			return solo.recoveryIssue == "", solo.recoveryIssue
		end

		local ok, err = transact("Restore emitters", function()
			solo.earlier = false
			table.clear(solo.state.excluded)
			solo.state.global = nil
			table.clear(solo.state.groups)
		end)
		if ok and solo.recoveryIssue ~= "" then
			return false, solo.recoveryIssue
		end

		return ok, err
	end
	solo.restore = restore

	local function canAppendInsertion(target: Context.Insertion?): boolean
		if not target then
			return false
		end

		local canUndo, waypoint = History:GetCanUndo()
		return canUndo and (waypoint == target.name or waypoint == target.display or waypoint == target.token)
	end

	local function recoverAdded(appendTo: Context.Insertion?)
		if solo.earlier then
			collectRecovery()
			watchState()
			solo.statusChanged()

			return true, ""
		end

		if not solo.state.global and not next(solo.state.groups) then
			if canAppendInsertion(appendTo) then
				return transact("Update emitter isolation", function()
					collectRecovery()
				end, appendTo)
			end

			return restore()
		end

		return transact("Update emitter isolation", function()
			collectRecovery()
		end, appendTo)
	end
	solo.recoverAdded = recoverAdded

	local function recoverStartup()
		collectRecovery()
		solo.earlier = next(solo.state.saved) ~= nil
		watchState()
		notify()
	end
	solo.recoverStartup = recoverStartup
end

return Recovery
