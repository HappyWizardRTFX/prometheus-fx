--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local ActionHistory = require(script.Parent.ActionHistory)
-- Editor preview mutates the DataModel. Portable markers survive reload/save/clone.
local History = game:GetService("ChangeHistoryService")
local Http = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Marker = require(script.Parent.IsolationMarker)
local SourceEnabled = require(script.Parent.SourceEnabled)
local SpawnMute = require(script.Parent.SpawnMute)
local EditorState = require(script.Parent.Parent.Runtime.EditorState)
local Temporary = require(script.Parent.TemporaryPreview)
local Targets = require(script.Parent.EffectTargets)
local Isolation = { noOtherEmitters = "No other emitters to mute" }
export type Transactions = {
	begin: (string, string) -> string?,
	finish: (string, Enum.FinishRecordingOperation) -> (),
}
type Mask = { [ParticleEmitter]: boolean }
type Saved = {
	enabled: boolean,
	name: string,
	expectedEnabled: boolean,
	expectedName: string,
	foreignName: boolean?,
}
type PendingRelease = { saved: Saved, marker: any, legacy: any }
type State = {
	global: Mask?,
	groups: { [Instance]: Mask },
	saved: { [ParticleEmitter]: Saved },
	excluded: Mask,
	explorerNames: boolean,
}
type Insertion = { name: string, display: string?, token: string? }
type Replay = { before: State, after: State, released: ParticleEmitter? }
type Written = { enabled: boolean, name: string, marker: any, legacyMarker: any, preview: any }
local HISTORY_LIMIT = 256
local function malformedMarker(wire: any): boolean
	if type(wire) ~= "string" then
		return true
	end
	local ok, record = pcall(Http.JSONDecode, Http, wire)
	-- Keep records that can still carry ownership or belong to an unsupported version.
	return not (ok and type(record) == "table" and (record.v ~= nil or record.owner ~= nil))
		and not wire:find("· user ", 1, true)
end
local function copy(state: State): State
	local groups, saved = {}, {}
	for parent, mask in state.groups do
		groups[parent] = table.clone(mask)
	end
	for emitter, value in state.saved do
		saved[emitter] = table.clone(value)
	end
	return {
		global = if state.global then table.clone(state.global) else nil,
		groups = groups,
		saved = saved,
		excluded = table.clone(state.excluded),
		explorerNames = state.explorerNames,
	}
end
local function same(a: Mask?, b: Mask): boolean
	if not a then
		return false
	end
	for emitter in a do
		if not b[emitter] then
			return false
		end
	end
	for emitter in b do
		if not a[emitter] then
			return false
		end
	end
	return true
end
function Isolation.new(
	root: Instance,
	changed: ((boolean) -> ())?,
	transactions: Transactions?,
	options: { owner: number?, recoveryRoot: Instance?, explorerNames: boolean? }?
)
	local owner = if options and options.owner ~= nil
		then options.owner
		else game:GetService("StudioService"):GetUserId()
	local recoveryRoot = if options and options.recoveryRoot then options.recoveryRoot else root
	local transaction: Transactions = transactions
		or {
			begin = function(name, display)
				return History:TryBeginRecording(name, display)
			end,
			finish = function(token, operation)
				ActionHistory.finishRecording(token, operation)
			end,
		}
	local state: State = {
		global = nil,
		groups = {},
		saved = {},
		excluded = setmetatable({}, { __mode = "k" }) :: any,
		explorerNames = options ~= nil and options.explorerNames == true,
	}
	local records: { [string]: Replay } = {}
	local recordOrder: { Replay } = {}
	local function keepRecord(record: Replay)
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
	local connections: { RBXScriptConnection } = {}
	local watchers: { [ParticleEmitter]: { RBXScriptConnection } } = {}
	local issues: { ParticleEmitter } = {}
	local earlier = false
	local journal: { [ParticleEmitter]: Written }? = nil
	local pending: { token: string, operation: Enum.FinishRecordingOperation }? = nil
	local closed, queued, mutating = false, false, false
	local additions: Mask = {}
	local additionRecordings: { [ParticleEmitter]: string? } = {}
	local currentRecording: string? = nil
	local insertion: Insertion? = nil
	local message = ""
	local notice = ""
	local recoveryIssue = ""
	local summaryDirty, cachedSummary, statusQueued = true, "", false
	local cachedCount, cachedNames = 0, ""
	local pendingReleases: { [ParticleEmitter]: PendingRelease } = {}
	local pendingMarkers: { [ParticleEmitter]: () -> () } = {}
	local releaseQueued = false
	local queueReleases: () -> () = function() end
	local function endMutation()
		mutating = false
		if next(pendingMarkers) then
			local observed = pendingMarkers
			pendingMarkers = {}
			for _, refresh in observed do
				refresh()
			end
		end
		queueReleases()
	end
	local function releaseCurrent(emitter: ParticleEmitter, release: PendingRelease): boolean
		return state.saved[emitter] == release.saved
			and emitter:IsDescendantOf(root)
			and emitter:GetAttribute(Marker.attribute) == release.marker
			and emitter:GetAttribute(Marker.legacy) == release.legacy
	end
	local function notify()
		summaryDirty = true
		if changed and not closed then
			changed(
				state.global ~= nil
					or next(state.groups) ~= nil
					or next(state.saved) ~= nil
					or recoveryIssue ~= ""
			)
		end
	end
	local function active(): boolean
		return state.global ~= nil
			or next(state.groups) ~= nil
			or next(state.saved) ~= nil
			or recoveryIssue ~= ""
	end
	local function statusChanged()
		summaryDirty = true
		if statusQueued then
			return
		end
		statusQueued = true
		task.defer(function()
			statusQueued = false
			if not closed then
				notify()
			end
		end)
	end
	local function watchState()
		for emitter, link in watchers do
			if not state.saved[emitter] then
				for _, sub in link do
					sub:Disconnect()
				end
				watchers[emitter] = nil
			end
		end
		for emitter in state.saved do
			if watchers[emitter] then
				continue
			end
			local function observed()
				local saved = state.saved[emitter]
				if
					not saved
					or closed
					or mutating
					or (
						emitter.Enabled == saved.expectedEnabled
						and emitter.Name == saved.expectedName
						and emitter:IsDescendantOf(root)
					)
				then
					return
				end
				if emitter.Name ~= saved.expectedName or not emitter:IsDescendantOf(root) then
					notice = "Solo preserved an external change to " .. emitter.Name .. "."
				end
				statusChanged()
			end
			local function tagChanged()
				if closed or not state.saved[emitter] then
					return
				end
				if mutating then
					pendingMarkers[emitter] = tagChanged
					return
				end
				local record = Marker.read(emitter)
				if record then
					pendingReleases[emitter] = nil
					if record.owner ~= owner then
						recoveryIssue = "Solo belongs to another Studio user."
						statusChanged()
					else
						state.saved[emitter].enabled = record.enabled
					end
					return
				end
				local primary = emitter:GetAttribute(Marker.attribute)
				local legacy = emitter:GetAttribute(Marker.legacy)
				local raw = if primary ~= nil then primary else legacy
				if (primary ~= nil and legacy ~= nil) or not malformedMarker(raw) then
					pendingReleases[emitter] = nil
					return
				end
				pendingReleases[emitter] = { saved = state.saved[emitter], marker = primary, legacy = legacy }
				queueReleases()
			end
			watchers[emitter] = {
				emitter.Changed:Connect(function(property)
					if property == "Enabled" or property == "Name" or property == "Parent" then
						observed()
					end
				end),
				emitter:GetAttributeChangedSignal(Marker.attribute):Connect(tagChanged),
				emitter:GetAttributeChangedSignal(Marker.legacy):Connect(tagChanged),
			}
		end
	end
	local function write(
		emitter: ParticleEmitter,
		enabled: boolean,
		name: string,
		marker: string?,
		release: PendingRelease?
	)
		local originalName = emitter.Name
		if marker == nil then
			local stored = Marker.read(emitter)
			assert(
				not stored or stored.owner == owner,
				"Solo ownership changed; recovery data was preserved."
			)
		end
		if
			emitter.Enabled == enabled
			and emitter.Name == name
			and emitter:GetAttribute(Marker.attribute) == marker
			and emitter:GetAttribute(Marker.legacy) == nil
		then
			return
		end
		if journal and not journal[emitter] then
			journal[emitter] = {
				enabled = emitter.Enabled,
				name = emitter.Name,
				marker = emitter:GetAttribute(Marker.attribute) :: string?,
				legacyMarker = emitter:GetAttribute(Marker.legacy),
				preview = (EditorState.previewWire(emitter)),
			}
		end
		if SourceEnabled.owns(emitter) then
			local saved = state.saved[emitter]
			SourceEnabled.context(emitter, enabled, if saved then saved.enabled else enabled, marker)
			enabled = false
		end
		-- Persist the baseline before either temporary property. Clear it only after restoration.
		if marker ~= nil then
			Marker.set(emitter, marker)
		end
		if release then
			assert(releaseCurrent(emitter, release), "Solo marker changed during release.")
		end
		if emitter.Enabled ~= enabled then
			emitter.Enabled = enabled
		end
		if release then
			assert(releaseCurrent(emitter, release), "Solo marker changed during release.")
		end
		if emitter.Name ~= name and (not release or emitter.Name == originalName) then
			emitter.Name = name
		end
		if marker == nil then
			if release then
				assert(releaseCurrent(emitter, release), "Solo marker changed during release.")
				if release.marker ~= nil then
					emitter:SetAttribute(Marker.attribute, nil)
				elseif release.legacy ~= nil then
					emitter:SetAttribute(Marker.legacy, nil)
				end
				assert(
					state.saved[emitter] == release.saved
						and emitter:IsDescendantOf(root)
						and not Marker.exists(emitter),
					"Solo marker changed during release."
				)
			else
				Marker.set(emitter, nil)
			end
		end
	end
	local function selected(objects: { Instance }): Mask
		return Targets.collect("Selection", objects, root).membership
	end
	local function desired(emitter: ParticleEmitter): boolean?
		if state.global == nil and next(state.groups) == nil then
			return nil
		end
		if state.excluded[emitter] or Temporary.marked(emitter) then
			return nil
		end
		if state.global then
			return state.global[emitter] == true
		end
		local effect = Targets.effectRoot(emitter, root)
		local mask = if effect then state.groups[effect] else nil
		return if mask then mask[emitter] == true else nil
	end
	local function finishPending(): boolean
		if not pending then
			return true
		end
		local value = pending
		local ok, err = pcall(function()
			transaction.finish(value.token, value.operation)
		end)
		if ok then
			pending = nil
		else
			message = "Finishing emitter isolation history: " .. ErrorText.clean(err)
		end
		return ok
	end
	local function releaseTag(emitter: ParticleEmitter, release: PendingRelease): boolean
		local name = "PrometheusFX.ReleaseSoloMarker." .. Http:GenerateGUID(false)
		local began, token = pcall(transaction.begin, name, "PFX: Restore released emitter")
		if not began or not token then
			notice = "Finish the current Studio edit to restore the released emitter."
			statusChanged()
			return false
		end
		local previous = release.saved
		local before = copy(state)
		local restoredName = if emitter.Name == previous.expectedName then previous.name else emitter.Name
		local restoredEnabled = previous.enabled and not SourceEnabled.owns(emitter)
		local rollback: { [ParticleEmitter]: Written } = {}
		mutating = true
		journal = rollback
		local ok, problem = pcall(function()
			assert(releaseCurrent(emitter, release), "Solo ownership changed before release.")
			write(emitter, previous.enabled, restoredName, nil, release)
		end)
		journal = nil
		if ok then
			state.saved[emitter], state.excluded[emitter] = nil, true
			if state.global then
				state.global[emitter] = nil
			end
			for _, members in state.groups do
				members[emitter] = nil
			end
			if not next(state.saved) then
				state.global = nil
				table.clear(state.groups)
				earlier = false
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
			notice = "Could not restore the released emitter: " .. ErrorText.clean(problem)
		end
		local replay = { before = before, after = copy(state), released = emitter }
		keepRecord(replay)
		records[name] = replay
		endMutation()
		-- Cancel can revert independent writes made by synchronous Studio listeners.
		-- A failed release restores its own changes before finishing this recording.
		pending = { token = token, operation = Enum.FinishRecordingOperation.Commit }
		if finishPending() and ok and not state.saved[emitter] then
			notice = emitter.Name
				.. (if previous.enabled then " turned back on: " else " left Solo: ")
				.. "its PFX_Muted tag was removed."
			local text = notice
			task.delay(3, function()
				if not closed and notice == text then
					notice = ""
					statusChanged()
				end
			end)
		end
		watchState()
		statusChanged()
		return true
	end
	queueReleases = function()
		if closed or releaseQueued or next(pendingReleases) == nil then
			return
		end
		releaseQueued = true
		task.defer(function()
			releaseQueued = false
			if closed or mutating or not finishPending() or History:IsRecordingInProgress() then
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
	local function nativeEnabled(emitter: ParticleEmitter, baseline: boolean, visible: boolean): boolean
		local schema = require(script.Parent.Parent.Runtime.Schema)
		if schema.hasV2(emitter) then
			local config = schema.readV2(emitter)
			if config and not config.stream then
				return baseline
			end
		end
		return visible
	end
	local function expectedNative(emitter: ParticleEmitter, saved: Saved): boolean
		local marker = Marker.read(emitter)
		if marker and marker.owner == owner then
			return if marker.expectedNative ~= nil
				then marker.expectedNative
				else nativeEnabled(emitter, saved.enabled, marker.expectedEnabled)
		end
		return saved.expectedEnabled
	end
	-- A working copy's false is temporary, not an authored edit. After it closes,
	-- compare against the current Solo underlay rather than the old stored false.
	local function captureExternal()
		for emitter, saved in state.saved do
			-- An editor write to the marker can still be waiting for its signal.
			local marker = Marker.read(emitter)
			if marker and marker.owner == owner then
				saved.enabled = marker.enabled
			end
			local expected = expectedNative(emitter, saved)
			if not SourceEnabled.owns(emitter) and emitter.Enabled ~= expected then
				saved.enabled = emitter.Enabled
			end
			if emitter.Name ~= saved.expectedName then
				notice = "Solo preserved an external change to " .. emitter.Name .. "."
				saved.name = emitter.Name
				saved.foreignName = true
			end
		end
	end
	local function applyEmitter(emitter: ParticleEmitter)
		local enabled = desired(emitter)
		if enabled == nil then
			return
		end
		if not enabled then
			SourceEnabled.finish(emitter)
		end
		local saved = state.saved[emitter]
		local marker = Marker.read(emitter)
		assert(
			not marker or marker.owner == owner,
			"Solo belongs to another Studio user; ask them to Restore first."
		)
		if not saved then
			local originalEnabled, originalName = EditorState.authoredEnabled(emitter), emitter.Name
			if marker then
				originalEnabled, originalName = Marker.original(emitter, marker)
			end
			saved = {
				enabled = originalEnabled,
				name = originalName,
				expectedEnabled = emitter.Enabled,
				expectedName = emitter.Name,
			}
			state.saved[emitter] = saved
		end
		local underlay = nativeEnabled(emitter, saved.enabled, enabled)
		saved.expectedEnabled = if SourceEnabled.owns(emitter) then false else underlay
		saved.expectedName = if saved.foreignName then emitter.Name else saved.name
		if
			state.explorerNames
			and not enabled
			and not saved.foreignName
			and saved.expectedName:sub(-#Marker.suffix) ~= Marker.suffix
		then
			saved.expectedName ..= Marker.suffix
		end
		write(
			emitter,
			underlay,
			saved.expectedName,
			Marker.encode(
				owner,
				saved.enabled,
				saved.name,
				enabled,
				if state.explorerNames then saved.expectedName else nil,
				saved.expectedEnabled
			)
		)
		assert(
			emitter.Enabled == saved.expectedEnabled and emitter.Name == saved.expectedName,
			"Emitter isolation write did not match readback"
		)
	end
	local function synchronize()
		local candidates: Mask = {}
		if state.global then
			for _, object in root:QueryDescendants("ParticleEmitter") do
				candidates[object :: ParticleEmitter] = true
			end
		else
			for parent in state.groups do
				if parent:IsDescendantOf(root) or parent == root then
					for _, object in parent:QueryDescendants("ParticleEmitter") do
						if object:IsA("ParticleEmitter") then
							candidates[object] = true
						end
					end
				end
			end
		end
		for emitter, saved in state.saved do
			if not candidates[emitter] then
				if emitter.Parent then
					write(
						emitter,
						if SourceEnabled.owns(emitter)
								or emitter.Enabled == expectedNative(emitter, saved)
							then saved.enabled
							else emitter.Enabled,
						if emitter.Name == saved.expectedName then saved.name else emitter.Name,
						nil
					)
				end
				state.saved[emitter] = nil
			end
		end
		for emitter in candidates do
			applyEmitter(emitter)
		end
	end
	local function transact(label: string, change: () -> (), appendTo: Insertion?): (boolean, string)
		if closed then
			return false, "Emitter isolation is closed."
		end
		if RunService:IsRunning() then
			return false, "Emitter isolation is available in Edit mode."
		end
		if mutating or not finishPending() then
			return false, message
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
			return transaction.begin(name, display)
		end)
		if not began or not token then
			return false, "Finish the current Studio edit before changing emitter isolation."
		end
		captureExternal()
		local before = copy(state)
		local rollback: {
			[ParticleEmitter]: { enabled: boolean, name: string, marker: any, legacyMarker: any, preview: any },
		} =
			{}
		journal = rollback
		mutating = true
		local ok, err = xpcall(function()
			change()
			synchronize()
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
			state = before
		end
		journal = nil
		endMutation()
		watchState()
		local record = { before = before, after = copy(state) }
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
			keepRecord(record)
			records[name], records[display], records[token :: string] = record, record, record
		end
		pending = {
			token = token :: string,
			operation = if ok
				then (if appendTo
					then Enum.FinishRecordingOperation.Append
					else Enum.FinishRecordingOperation.Commit)
				else Enum.FinishRecordingOperation.Cancel,
		}
		local finished = finishPending()
		if ok and finished then
			message = ""
			if label ~= "Update emitter isolation" then
				notice = ""
			elseif not appendTo and notice == "" then
				notice =
					"Inserted emitters use a separate Undo step (insertion history could not be identified)."
			end
		elseif not ok then
			message = "Emitter isolation failed: " .. ErrorText.clean(err)
		end
		notify()
		return ok and finished, message
	end
	local function toggle(objects: { Instance }, localOnly: boolean, skipEmpty: boolean?): (boolean, string)
		if recoveryIssue ~= "" then
			return false, recoveryIssue
		end
		local mask = selected(objects)
		if not next(mask) then
			return false, "Select emitters or a world object containing emitters."
		end
		if skipEmpty and not active() then
			local areas: { [Instance]: boolean } = {}
			if localOnly then
				for emitter in mask do
					local area = Targets.effectRoot(emitter, root)
					if area then
						areas[area] = true
					end
				end
			else
				areas[root] = true
			end
			local other = false
			for area in areas do
				for _, object in area:QueryDescendants("ParticleEmitter") do
					if object:IsA("ParticleEmitter") and not mask[object] and not Temporary.is(object) then
						other = true
						break
					end
				end
				if other then
					break
				end
			end
			if not other then
				return false, Isolation.noOtherEmitters
			end
		end
		return transact(if localOnly then "Solo local emitters" else "Solo emitters", function()
			if not localOnly then
				state.global = if same(state.global, mask) then nil else mask
				state.groups = {}
				return
			end
			local groups: { [Instance]: Mask } = {}
			for emitter in mask do
				local parent = Targets.effectRoot(emitter, root)
				if parent then
					groups[parent] = groups[parent] or {}
					groups[parent][emitter] = true
				end
			end
			local identical = state.global == nil
			for parent, group in groups do
				identical = identical and same(state.groups[parent], group)
			end
			for parent in state.groups do
				identical = identical and groups[parent] ~= nil
			end
			state.global, state.groups = nil, if identical then {} else groups
		end)
	end
	local function pruneMask(mask: Mask?): Mask?
		if not mask then
			return nil
		end
		local live: Mask = {}
		for emitter in mask do
			if emitter.Parent ~= nil and emitter:IsDescendantOf(root) then
				live[emitter] = true
			end
		end
		return if next(live) then live else nil
	end
	-- Add or remove one emitter from the global Solo set (Selection card eye).
	-- Removing the last one shows every emitter again.
	local function soloOne(emitter: Instance): (boolean, string)
		if recoveryIssue ~= "" then
			return false, recoveryIssue
		end
		local mask = selected({ emitter })
		if not mask[emitter :: any] then
			return false, "Solo works only for emitters in Workspace."
		end
		return transact("Solo emitter", function()
			state.groups = {}
			local updated: Mask = pruneMask(state.global) or {}
			if updated[emitter :: any] then
				updated[emitter :: any] = nil
			else
				updated[emitter :: any] = true
			end
			state.global = if next(updated) then updated else nil
		end)
	end
	local function soloAll(emitters: { Instance }, on: boolean): (boolean, string)
		if recoveryIssue ~= "" then
			return false, recoveryIssue
		end
		local mask = selected(emitters)
		if not next(mask) then
			return false, "Solo works only for emitters in Workspace."
		end
		return transact(if on then "Solo all" else "Unsolo all", function()
			local updated: Mask = pruneMask(state.global) or {}
			for emitter in mask do
				if on then
					updated[emitter] = true
				else
					updated[emitter] = nil
				end
			end
			state.groups = {}
			state.global = if next(updated) then updated else nil
		end)
	end
	local function collectRecovery()
		recoveryIssue = ""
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
			local invalid = not state.saved[object] and problem ~= nil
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
			local ready = mutating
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
					pending = { token = token, operation = Enum.FinishRecordingOperation.Commit }
					restored = finishPending() and restored
				end
				if not restored then
					recoveryIssue = "Could not finish emitter recovery."
				end
			else
				recoveryIssue = "Finish the current Studio edit to recover emitter state."
			end
		end
		for _, object in emitters do
			if not object:IsA("ParticleEmitter") then
				continue
			end
			if state.saved[object] then
				continue
			end
			local marker, problem = Marker.read(object)
			if marker and marker.owner ~= owner then
				recoveryIssue = "Solo belongs to another Studio user."
				continue
			end
			if not problem and marker then
				local enabled, name = Marker.original(object, marker)
				if
					marker.v == 3
					and object.Enabled == nativeEnabled(object, marker.enabled, marker.expectedEnabled)
				then
					enabled = marker.enabled
				end
				state.saved[object] = {
					enabled = enabled,
					name = name,
					expectedEnabled = object.Enabled,
					expectedName = object.Name,
					foreignName = object.Name ~= marker.expectedName,
				}
				local restored = if not state.explorerNames and object.Name == marker.expectedName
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
				mutating = true
				local repaired = pcall(function()
					for object, repair in repairs do
						local saved = state.saved[object]
						if not saved or object.Name ~= saved.expectedName then
							continue
						end
						old[object] = {
							name = object.Name,
							marker = object:GetAttribute(Marker.attribute),
							legacy = object:GetAttribute(Marker.legacy),
						}
						write(
							object,
							object.Enabled,
							repair.name,
							Marker.encode(
								owner,
								saved.enabled,
								saved.name,
								repair.record.expectedEnabled,
								if state.explorerNames then repair.name else nil,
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
							state.saved[object].expectedName = previous.name
						end)
					end
				end
				endMutation()
				local finished = pcall(
					transaction.finish,
					token,
					if repaired
						then Enum.FinishRecordingOperation.Commit
						else Enum.FinishRecordingOperation.Cancel
				)
				if not repaired or not finished then
					recoveryIssue = "Could not finish fixing Solo names. Check the affected emitters."
				end
			else
				recoveryIssue = "Finish the current Studio edit to fix Solo names."
			end
		end
		if broken > 0 then
			recoveryIssue = ErrorText.clean(broken)
				.. (if broken == 1 then " emitter had a broken Solo tag" else " emitters had broken Solo tags")
				.. " — check Enabled"
		end
	end
	local function restore(): (boolean, string)
		if not finishPending() then
			return false, message
		end
		collectRecovery()
		if not state.global and not next(state.groups) and not next(state.saved) then
			message = ""
			notify()
			return recoveryIssue == "", recoveryIssue
		end
		local ok, err = transact("Restore emitters", function()
			earlier = false
			table.clear(state.excluded)
			state.global = nil
			table.clear(state.groups)
		end)
		if ok and recoveryIssue ~= "" then
			return false, recoveryIssue
		end
		return ok, err
	end
	local function canAppendInsertion(target: Insertion?): boolean
		if not target then
			return false
		end
		local canUndo, waypoint = History:GetCanUndo()
		return canUndo and (waypoint == target.name or waypoint == target.display or waypoint == target.token)
	end
	local function recoverAdded(appendTo: Insertion?)
		if earlier then
			collectRecovery()
			watchState()
			statusChanged()
			return true, ""
		end
		if not state.global and not next(state.groups) then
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
	local function recoverStartup()
		collectRecovery()
		earlier = next(state.saved) ~= nil
		watchState()
		notify()
	end
	local function enroll(emitter: ParticleEmitter, recordingName: string, show: boolean?): () -> ()
		if not active() or desired(emitter) == nil then
			return function() end
		end
		assert(
			not closed and not mutating and History:IsRecordingInProgress(),
			"New emitter isolation requires its creation recording"
		)
		captureExternal()
		local before = copy(state)
		mutating = true
		local ok, err = pcall(function()
			-- An effect the user creates with New stays visible under Solo.
			if show then
				if state.global then
					state.global[emitter] = true
				else
					local effect = Targets.effectRoot(emitter, root)
					local mask = if effect then state.groups[effect] else nil
					if mask then
						mask[emitter] = true
					end
				end
			end
			applyEmitter(emitter)
			return true
		end)
		if not ok then
			state = before
			endMutation()
			error(err)
		end
		endMutation()
		watchState()
		local replay = { before = before, after = copy(state) }
		keepRecord(replay)
		records[recordingName] = replay
		notify()
		return function()
			state = before
			records[recordingName] = nil
			watchState()
			notify()
		end
	end
	local function history(waypoint: string, redo: boolean)
		insertion, currentRecording = nil, nil
		local record = records[waypoint]
		if record and not closed then
			state = copy(if redo then record.after else record.before)
			watchState()
			message = ""
			if record.released then
				notice = ""
			end
			notify()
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
	local function queueAdditions()
		if queued or closed then
			return
		end
		queued = true
		task.defer(function()
			queued = false
			local pendingAdditions = additions
			additions = {}
			local owners = additionRecordings
			additionRecordings = {}
			if closed then
				return
			end
			local needed = false
			local appendTo = insertion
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
					not state.saved[emitter]
					and emitter:IsDescendantOf(root)
					and desired(emitter) == false
				then
					local shown = Marker.read(emitter)
					if shown and shown.owner == owner and shown.expectedEnabled == true then
						if state.global then
							state.global[emitter] = true
						else
							local effect = Targets.effectRoot(emitter, root)
							local mask = if effect then state.groups[effect] else nil
							if mask then
								mask[emitter] = true
							end
						end
					end
				end
				-- Redo restores native properties and tags together. Reattach observers
				-- without opening a recording that would erase the remaining redo chain.
				if not state.saved[emitter] and emitter:IsDescendantOf(root) then
					local record = Marker.read(emitter)
					local visible = desired(emitter)
					if
						record
						and record.v == 3
						and record.owner == owner
						and visible ~= nil
						and record.expectedEnabled == visible
						and emitter.Enabled == nativeEnabled(emitter, record.enabled, visible)
					then
						state.saved[emitter] = {
							enabled = record.enabled,
							name = emitter.Name,
							expectedEnabled = emitter.Enabled,
							expectedName = emitter.Name,
						}
						rehydrated = true
					end
				end
				if Marker.exists(emitter) and not state.saved[emitter] then
					needed = true
					if not appendTo or owners[emitter] ~= appendTo.name then
						appendTo = nil
					end
				end
				local saved = state.saved[emitter]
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
			local ok, err = recoverAdded(appendTo)
			if not ok then
				for emitter in pendingAdditions do
					additions[emitter] = true
					additionRecordings[emitter] = owners[emitter]
				end
				message = err
				notify()
			end
		end)
	end
	local function schedule(object: Instance)
		if not object:IsA("ParticleEmitter") or Temporary.is(object) or closed then
			return
		end
		local emitter = object :: ParticleEmitter
		if
			not active()
			and not Marker.exists(emitter)
			and not SourceEnabled.recoverable(emitter)
			and not SpawnMute.recoverable(emitter)
		then
			return
		end
		additions[object] = true
		additionRecordings[object] = currentRecording
		queueAdditions()
	end
	table.insert(connections, recoveryRoot.DescendantAdded:Connect(schedule))
	table.insert(
		connections,
		History.OnRecordingStarted:Connect(function(name)
			currentRecording = name
		end)
	)
	table.insert(
		connections,
		History.OnRecordingFinished:Connect(function(name, display, token, operation)
			if currentRecording == name then
				currentRecording = nil
			end
			insertion = nil
			if operation == Enum.FinishRecordingOperation.Commit then
				for emitter in additions do
					if additionRecordings[emitter] == name then
						insertion = { name = name, display = display, token = token }
						break
					end
				end
			end
			if next(additions) then
				queueAdditions()
			end
			queueReleases()
		end)
	)
	table.insert(
		connections,
		root.DescendantRemoving:Connect(function(object)
			if
				object:IsA("ParticleEmitter")
				and (state.saved[object] or state.excluded[object])
				and not mutating
			then
				task.defer(function()
					if closed or object:IsDescendantOf(root) then
						return
					end
					-- Keep the live lease across a reparent so normal Off/unload can
					-- restore its exact owned name. Deleted/cut objects have no place state.
					if object.Parent == nil then
						state.saved[object] = nil
						state.excluded[object], pendingReleases[object] = nil, nil
					end
					watchState()
					statusChanged()
				end)
				statusChanged()
			end
		end)
	)
	recoverStartup()
	return {
		explorerNames = function(): boolean
			return state.explorerNames
		end,
		setExplorerNames = function(enabled: boolean): (boolean, string)
			if closed then
				return false, "Emitter isolation is closed."
			end
			if state.explorerNames == enabled then
				return true, ""
			end
			if not active() then
				state.explorerNames = enabled
				return true, ""
			end
			return transact("Show Solo in Explorer", function()
				state.explorerNames = enabled
			end)
		end,
		enroll = enroll,
		includeCreated = function(emitter: ParticleEmitter, recordingName: string): () -> ()
			return enroll(emitter, recordingName, true)
		end,
		toggle = toggle,
		soloOne = soloOne,
		soloAll = soloAll,
		soloed = function(emitter: Instance): boolean
			return state.global ~= nil
				and state.global[emitter :: any] == true
				and emitter.Parent ~= nil
				and emitter:IsDescendantOf(root)
		end,
		restore = restore,
		active = active,
		allows = function(emitter: ParticleEmitter): boolean
			if earlier and state.saved[emitter] then
				local rec = Marker.read(emitter)
				if rec then
					return rec.expectedEnabled
				end
			end
			local value = desired(emitter)
			return value == nil or value
		end,
		issueInfo = function()
			return recoveryIssue, issues, earlier
		end,
		playingCount = function(): number
			local count = 0
			if state.global then
				for emitter in state.global do
					if emitter:IsDescendantOf(root) then
						count += 1
					end
				end
			else
				for _, mask in state.groups do
					for emitter in mask do
						if emitter:IsDescendantOf(root) then
							count += 1
						end
					end
				end
			end
			return count
		end,
		mutedInfo = function()
			return if active() then cachedCount else 0, cachedNames
		end,
		feedback = function(): string
			return notice
		end,
		summary = function(): string
			if not active() then
				return if notice ~= "" then notice else message
			end
			if not summaryDirty then
				return cachedSummary
			end
			local names: { string } = {}
			for emitter in state.saved do
				local rec = Marker.read(emitter)
				if rec and not rec.expectedEnabled and emitter:IsDescendantOf(root) then
					table.insert(names, emitter.Name)
				end
			end
			table.sort(names)
			cachedCount = #names
			cachedNames = table.concat(names, ", ", 1, math.min(5, #names))
				.. (if #names > 5 then " and " .. (#names - 5) .. " more" else "")
			cachedSummary = "Solo: "
				.. cachedCount
				.. (if cachedCount == 1 then " emitter muted" else " emitters muted")
				.. " · Restore before saving or Play"
			if notice ~= "" and not earlier then
				cachedSummary = notice
			end
			if earlier then
				cachedSummary = "Solo from an earlier session: " .. cachedCount .. " emitter(s) muted"
			end
			if recoveryIssue ~= "" then
				cachedSummary = recoveryIssue
			end
			if message ~= "" then
				cachedSummary ..= " " .. message
			end
			if notice ~= "" and (earlier or recoveryIssue ~= "") then
				cachedSummary ..= " " .. notice
			end
			summaryDirty = false
			return cachedSummary
		end,
		state = function()
			return copy(state)
		end,
		connectedCount = function(): number
			local count = 0
			for _, link in connections do
				if link.Connected then
					count += 1
				end
			end
			for _, links in watchers do
				for _, link in links do
					if link.Connected then
						count += 1
					end
				end
			end
			return count
		end,
		close = function(unloading: boolean?): (boolean, string)
			if closed then
				return true, ""
			end
			local protected, ok, err = pcall(restore)
			if not protected then
				err, ok = ErrorText.clean(ok), false
			end
			if
				not unloading
				and not ok
				and (
					state.global ~= nil
					or next(state.groups) ~= nil
					or next(state.saved) ~= nil
					or pending ~= nil
				)
			then
				return false, err
			end
			closed = true
			table.clear(additions)
			table.clear(additionRecordings)
			table.clear(pendingReleases)
			table.clear(pendingMarkers)
			for _, connection in connections do
				connection:Disconnect()
			end
			for _, links in watchers do
				for _, link in links do
					link:Disconnect()
				end
			end
			table.clear(watchers)
			table.clear(records)
			table.clear(recordOrder)
			return true, ""
		end,
	}
end
return Isolation
