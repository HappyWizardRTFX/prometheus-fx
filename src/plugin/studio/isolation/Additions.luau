--!strict
-- Mutes emitters that appear while Solo is on.
local History = game:GetService("ChangeHistoryService")
local Marker = require(script.Parent.Parent.IsolationMarker)
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local SpawnMute = require(script.Parent.Parent.SpawnMute)
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local Targets = require(script.Parent.Parent.EffectTargets)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Additions = {}

-- Adds one emitter to the current Solo.
function Additions.createEnroll(solo: Context.Context)
	local records = solo.records
	local endMutation = solo.endMutation
	local notify = solo.notify
	local watchState = solo.watchState

	local function enroll(emitter: ParticleEmitter, recordingName: string, show: boolean?): () -> ()
		if not solo.active() or solo.desired(emitter) == nil then
			return function() end
		end

		assert(
			not solo.closed and not solo.mutating and History:IsRecordingInProgress(),
			"New emitter isolation requires its creation recording"
		)

		solo.captureExternal()
		local before = Helpers.copy(solo.state)
		solo.mutating = true

		local ok, err = pcall(function()
			-- An effect the user creates with New stays visible under Solo.
			if show then
				if solo.state.global then
					solo.state.global[emitter] = true
				else
					local effect = Targets.effectRoot(emitter, solo.root)
					local mask = if effect then solo.state.groups[effect] else nil
					if mask then
						mask[emitter] = true
					end
				end
			end

			solo.applyEmitter(emitter)
			return true
		end)

		if not ok then
			solo.state = before
			endMutation()
			error(err)
		end

		endMutation()
		watchState()
		local replay = { before = before, after = Helpers.copy(solo.state) }
		solo.keepRecord(replay)
		records[recordingName] = replay
		notify()

		return function()
			solo.state = before
			records[recordingName] = nil
			watchState()
			notify()
		end
	end
	solo.enroll = enroll
end

-- Connects emitters that appear or disappear.
function Additions.create(solo: Context.Context)
	local root = solo.root
	local owner = solo.owner
	local recoveryRoot = solo.recoveryRoot
	local connections = solo.connections
	local statusChanged = solo.statusChanged
	local watchState = solo.watchState
	local desired = solo.desired

	local function queueAdditions()
		if solo.queued or solo.closed then
			return
		end

		solo.queued = true
		task.defer(function()
			solo.queued = false
			local pendingAdditions = solo.additions
			solo.additions = {}

			local owners = solo.additionRecordings
			solo.additionRecordings = {}

			if solo.closed then
				return
			end

			local needed = false
			local appendTo = solo.insertion
			local rehydrated = false

			for emitter in pendingAdditions do
				-- Ctrl+D copies preview leases and mute labels that no editor owns on
				-- the new instance. Clear them even while Solo is off.
				if
					emitter:IsDescendantOf(recoveryRoot)
					and (SourceEnabled.recoverable(emitter) or SpawnMute.recoverable(emitter))
				then
					needed = true

					if not appendTo or owners[emitter] ~= appendTo.name then
						appendTo = nil
					end
				end

				-- A copy of an emitter that Solo shows carries the shown marker.
				-- It joins the same Solo set instead of being muted as an outsider.
				if
					not solo.state.saved[emitter]
					and emitter:IsDescendantOf(root)
					and desired(emitter) == false
				then
					local shown = Marker.read(emitter)
					if shown and shown.owner == owner and shown.expectedEnabled == true then
						if solo.state.global then
							solo.state.global[emitter] = true
						else
							local effect = Targets.effectRoot(emitter, root)
							local mask = if effect then solo.state.groups[effect] else nil
							if mask then
								mask[emitter] = true
							end
						end
					end
				end

				-- Redo restores native properties and tags together. Reattach observers
				-- without opening a recording that would erase the remaining redo chain.
				if not solo.state.saved[emitter] and emitter:IsDescendantOf(root) then
					local record = Marker.read(emitter)
					local visible = desired(emitter)
					if
						record
						and record.v == 3
						and record.owner == owner
						and visible ~= nil
						and record.expectedEnabled == visible
						and emitter.Enabled == solo.nativeEnabled(emitter, record.enabled, visible)
					then
						solo.state.saved[emitter] = {
							enabled = record.enabled,
							name = emitter.Name,
							expectedEnabled = emitter.Enabled,
							expectedName = emitter.Name,
						}

						rehydrated = true
					end
				end

				if Marker.exists(emitter) and not solo.state.saved[emitter] then
					needed = true

					if not appendTo or owners[emitter] ~= appendTo.name then
						appendTo = nil
					end
				end

				local saved = solo.state.saved[emitter]
				if
					emitter:IsDescendantOf(root)
					and desired(emitter) ~= nil
					and (
						not saved
						or emitter.Enabled ~= saved.expectedEnabled
						or emitter.Name ~= saved.expectedName
					)
				then
					needed = true

					if not appendTo or owners[emitter] ~= appendTo.name then
						appendTo = nil
					end
				end
			end

			if rehydrated then
				watchState()
				statusChanged()
			end

			if not needed then
				return
			end

			local ok, err = solo.recoverAdded(appendTo)
			if not ok then
				for emitter in pendingAdditions do
					solo.additions[emitter] = true
					solo.additionRecordings[emitter] = owners[emitter]
				end

				solo.message = err
				solo.notify()
			end
		end)
	end

	local function schedule(object: Instance)
		if not object:IsA("ParticleEmitter") or Temporary.is(object) or solo.closed then
			return
		end

		local emitter = object :: ParticleEmitter
		if
			not solo.active()
			and not Marker.exists(emitter)
			and not SourceEnabled.recoverable(emitter)
			and not SpawnMute.recoverable(emitter)
		then
			return
		end

		solo.additions[object] = true
		solo.additionRecordings[object] = solo.currentRecording
		queueAdditions()
	end

	table.insert(connections, recoveryRoot.DescendantAdded:Connect(schedule))
	table.insert(
		connections,
		History.OnRecordingStarted:Connect(function(name)
			solo.currentRecording = name
		end)
	)

	table.insert(
		connections,
		History.OnRecordingFinished:Connect(function(name, display, token, operation)
			if solo.currentRecording == name then
				solo.currentRecording = nil
			end

			solo.insertion = nil

			if operation == Enum.FinishRecordingOperation.Commit then
				for emitter in solo.additions do
					if solo.additionRecordings[emitter] == name then
						solo.insertion = { name = name, display = display, token = token }
						break
					end
				end
			end

			if next(solo.additions) then
				queueAdditions()
			end

			solo.queueReleases()
		end)
	)

	table.insert(
		connections,
		root.DescendantRemoving:Connect(function(object)
			if
				object:IsA("ParticleEmitter")
				and (solo.state.saved[object] or solo.state.excluded[object])
				and not solo.mutating
			then
				task.defer(function()
					if solo.closed or object:IsDescendantOf(root) then
						return
					end

					-- Keep the live lease across a reparent so normal Off/unload can
					-- restore its exact owned name. Deleted/cut objects have no place state.
					if object.Parent == nil then
						solo.state.saved[object] = nil
						solo.state.excluded[object], solo.pendingReleases[object] = nil, nil
					end

					watchState()
					statusChanged()
				end)

				statusChanged()
			end
		end)
	)

	solo.recoverStartup()
end

return Additions
