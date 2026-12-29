--!strict
-- A temporary working copy owns only the source's native Enabled value.
-- Solo owns the underlay; a newer copy or an external write always wins.
local Http = game:GetService("HttpService")
local History = game:GetService("ChangeHistoryService")
local State = require(script.Parent.Parent.Runtime.EditorState)
local Marker = require(script.Parent.IsolationMarker)
local Metadata = require(script.Parent.PreviewMetadata)

local Source = {}

export type Lease = {
	emitter: ParticleEmitter,
	id: string,
	closed: boolean,
	writing: boolean,
	destroyed: boolean,
	record: State.PreviewRecord?,
	storage: Configuration?,
	historyRevision: number,
	undoHead: string?,
	redoHead: string?,
	abort: () -> (),
	connections: { RBXScriptConnection },
}

local owners: { [ParticleEmitter]: Lease } = setmetatable({}, { __mode = "k" }) :: any

-- Lease writes are unrecorded, so Studio folds them into the next recording.
-- Native Undo/Redo can then land on a step captured during a finished lease;
-- that step also returns the lease's recovery record, which restores the
-- authored Enabled value below.
local leased: { [ParticleEmitter]: boolean } = setmetatable({}, { __mode = "k" }) :: any

-- A carrier the lease created is detached on release. Native Undo returns that
-- instance without its attributes, so the instance itself marks the step.
type Carrier = { emitter: ParticleEmitter, before: boolean, solo: string? }

local carriers: { [Configuration]: Carrier } = setmetatable({}, { __mode = "k" }) :: any
local historyConnections: { RBXScriptConnection } = {}
local historyCarriers: { [Configuration]: boolean } = {}
local pendingCarriers: { [Configuration]: number } = {}
local pendingCheck: thread? = nil
local historyOwners, historyEpoch, historyRevision = 0, 0, 0
local active, connections = 0, 0

local function retainCarrier(lease: Lease)
	local holder = lease.storage
	if historyOwners == 0 or lease.destroyed or not holder or historyCarriers[holder] then
		return
	end

	if
		historyRevision ~= lease.historyRevision
		or History:IsRecordingInProgress()
		or select(2, History:GetCanUndo()) ~= lease.undoHead
		or select(2, History:GetCanRedo()) ~= lease.redoHead
	then
		historyCarriers[holder] = true
		return
	end

	-- A deferred commit can reuse the same native history name. Keep the instance
	-- through signal delivery before deciding whether the lease entered history.
	pendingCarriers[holder] = pendingCarriers[holder] or lease.historyRevision

	if not pendingCheck then
		pendingCheck = task.delay(0, function()
			pendingCheck = nil

			for pending, revision in pendingCarriers do
				if historyRevision ~= revision then
					historyCarriers[pending] = true
				end
			end

			table.clear(pendingCarriers)
		end)
	end
end

local function current(lease: Lease): State.PreviewRecord?
	if lease.closed or owners[lease.emitter] ~= lease then
		return nil
	end

	local raw, holder, problem = State.previewWire(lease.emitter)
	if problem or holder ~= lease.storage or not holder then
		return nil
	end

	local record = State.decodePreview(raw)
	return if record and record.owner == lease.id then record else nil
end

local function encode(id: string, before: boolean, authored: boolean, solo: string?): string
	return Http:JSONEncode({
		v = 1,
		owner = id,
		user = game:GetService("StudioService"):GetUserId(),
		before = before,
		authored = authored,
		expected = false,
		solo = solo,
	})
end

local function restore(emitter: ParticleEmitter, record: State.PreviewRecord)
	-- The Solo fingerprint prevents stale cleanup from crossing a foreign layer.
	local solo, problem = State.rawSolo(emitter)
	if not problem and solo == record.solo and not emitter.Enabled then
		local marker = Marker.read(emitter)
		if marker and marker.v == 4 then
			Marker.set(
				emitter,
				Marker.encode(
					marker.owner,
					marker.enabled,
					marker.name,
					marker.expectedEnabled,
					marker.expectedName,
					record.before
				)
			)
		end

		emitter.Enabled = record.before
	end
end

function Source.owns(emitter: ParticleEmitter): boolean
	local lease = owners[emitter]
	return lease ~= nil and current(lease) ~= nil and not emitter.Enabled
end

function Source.baselineEnabled(emitter: ParticleEmitter): boolean
	local lease = owners[emitter]
	local record = if lease and not emitter.Enabled then current(lease) else nil
	return if record then record.before else emitter.Enabled
end

function Source.context(emitter: ParticleEmitter, before: boolean, authored: boolean, solo: string?)
	local lease = owners[emitter]
	assert(lease and current(lease) and not emitter.Enabled, "The working copy lost its source.")
	lease.writing = true
	local ok, problem = pcall(function()
		Metadata.write(
			emitter,
			State.previewRecovery,
			encode(lease.id, before, authored, solo),
			(State.previewWire(emitter))
		)

		lease.record = State.preview(emitter)
	end)

	lease.writing = false
	assert(ok, tostring(problem))
end

function Source.release(lease: Lease)
	if lease.closed then
		return
	end

	local record = current(lease)
	local emitter = lease.emitter
	local raw, holder, problem = State.previewWire(emitter)
	if not record and not problem and raw == nil and (holder == lease.storage or holder == nil) then
		local _, ambiguous = State.previewHolder(emitter)
		if not ambiguous then
			record = lease.record
		end
	end

	lease.closed = true
	active -= 1

	for _, link in lease.connections do
		link:Disconnect()
		connections -= 1
	end

	table.clear(lease.connections)

	if owners[lease.emitter] ~= lease then
		return
	end

	owners[lease.emitter] = nil

	if not record or lease.destroyed then
		return
	end

	retainCarrier(lease)
	pcall(function()
		restore(emitter, record)
		local observed, storage = State.previewWire(emitter)
		if raw ~= nil and observed == raw and storage == holder and holder == lease.storage then
			Metadata.write(emitter, State.previewRecovery, nil, raw)
		end
	end)
end

function Source.finish(emitter: ParticleEmitter)
	local lease = owners[emitter]
	if lease then
		lease.abort()
		Source.release(lease)
	end
end

function Source.available(emitter: ParticleEmitter): (boolean, string?)
	local lease = owners[emitter]
	local raw, _, invalid = State.previewWire(emitter)
	if invalid or (raw ~= nil and (not lease or not current(lease))) then
		return false, "The source has recovery data from another working copy. Restore it first."
	end

	local solo, problem = Marker.read(emitter)
	if problem or (solo and solo.owner ~= game:GetService("StudioService"):GetUserId()) then
		return false, "The source has foreign Solo recovery data."
	end

	if not Metadata.available(emitter) then
		return false, "The emitter has an unrelated authoring container."
	end

	return true, nil
end

function Source.rollback(emitter: ParticleEmitter, wire: any)
	local lease = owners[emitter]
	if lease and current(lease) and type(wire) == "string" then
		lease.writing = true
		local ok, problem = pcall(function()
			Metadata.write(emitter, State.previewRecovery, wire, (State.previewWire(emitter)))
			lease.record = State.preview(emitter)
		end)

		lease.writing = false
		assert(ok, tostring(problem))
	end
end

local function returned(emitter: ParticleEmitter)
	local holder, ambiguous = State.previewHolder(emitter)
	local carrier = if holder and not ambiguous then carriers[holder] else nil
	if
		not holder
		or not carrier
		or carrier.emitter ~= emitter
		or not Metadata.retired(holder)
		or holder:GetAttribute(State.previewRecovery) ~= nil
	then
		return
	end

	restore(emitter, carrier :: any)

	if #holder:GetChildren() == 0 and #holder:GetTags() == 0 then
		for name in holder:GetAttributes() do
			if name ~= "Format" then
				return
			end
		end

		holder.Parent = nil
	end
end

local function reconcile()
	if game:GetService("RunService"):IsRunning() then
		return
	end

	for emitter in leased do
		if owners[emitter] ~= nil or not emitter:IsDescendantOf(workspace) then
			continue
		end

		if State.preview(emitter) ~= nil then
			pcall(Source.recover, emitter)
		else
			pcall(returned, emitter)
		end
	end
end

local function replayed()
	historyRevision += 1
	local epoch = historyEpoch
	reconcile()

	-- Deferred signals can release a live lease after this handler runs.
	task.defer(function()
		if epoch == historyEpoch then
			reconcile()
		end
	end)
end

local function watchHistory()
	if #historyConnections ~= 0 then
		return
	end

	table.insert(historyConnections, History.OnUndo:Connect(replayed))
	table.insert(historyConnections, History.OnRedo:Connect(replayed))

	table.insert(
		historyConnections,
		History.OnRecordingFinished:Connect(function(_, _, _, operation)
			if
				operation == Enum.FinishRecordingOperation.Commit
				or operation == Enum.FinishRecordingOperation.Append
			then
				historyRevision += 1
			end
		end)
	)
end

function Source.retainHistory(): () -> ()
	historyOwners += 1
	watchHistory()
	local retained = true

	return function()
		if not retained then
			return
		end

		retained = false
		historyOwners -= 1
		if historyOwners == 0 then
			historyEpoch += 1

			if pendingCheck then
				task.cancel(pendingCheck)
				pendingCheck = nil
			end

			table.clear(pendingCarriers)
			table.clear(historyCarriers)

			for _, connection in historyConnections do
				connection:Disconnect()
			end

			table.clear(historyConnections)
		end
	end
end

function Source.new(emitter: ParticleEmitter, abort: () -> ()): Lease
	local allowed, message = Source.available(emitter)
	assert(allowed, message)
	leased[emitter] = true
	watchHistory()

	local previous = owners[emitter]
	local prior = if previous then current(previous) else nil

	local user = game:GetService("StudioService"):GetUserId()

	local before = if prior and not emitter.Enabled then prior.before else emitter.Enabled
	local authored = State.authoredEnabled(emitter)
	local rawSolo = State.rawSolo(emitter)

	local lease: Lease = {
		emitter = emitter,
		id = Http:GenerateGUID(false),
		closed = false,
		writing = true,
		destroyed = false,
		historyRevision = historyRevision,
		undoHead = select(2, History:GetCanUndo()),
		redoHead = select(2, History:GetCanRedo()),
		abort = abort,
		connections = {},
	}

	local priorWire = State.previewWire(emitter)
	local raw = encode(lease.id, before, authored, rawSolo)
	owners[emitter] = lease
	active += 1

	-- Retire the old native producer before the new carrier enters Workspace.
	if previous then
		previous.abort()
		Source.release(previous)
	end

	local function link(connection: RBXScriptConnection)
		table.insert(lease.connections, connection)
		connections += 1
	end

	link(emitter:GetPropertyChangedSignal("Enabled"):Connect(function()
		if lease.closed or lease.writing or not emitter.Enabled then
			return
		end

		-- An external On is an authored edit, including while Solo shows an
		-- originally-Off source. Do not later restore the stale Solo baseline.
		local marker = Marker.read(emitter)
		if current(lease) and marker and marker.owner == user then
			Marker.set(
				emitter,
				Marker.encode(
					user,
					true,
					marker.name,
					marker.expectedEnabled,
					if marker.v == 4 then marker.expectedName else nil,
					true
				)
			)
		end

		abort()
		Source.release(lease)
	end))

	local function changed()
		if not lease.closed and not lease.writing and not current(lease) then
			abort()
			Source.release(lease)
		end
	end

	link(emitter:GetAttributeChangedSignal(State.previewAttribute):Connect(changed))
	link(emitter.Destroying:Connect(function()
		lease.destroyed = true
		abort()
		Source.release(lease)
	end))

	link(emitter.AncestryChanged:Connect(function()
		if not lease.closed and not emitter:IsDescendantOf(workspace) then
			abort()
			Source.release(lease)
		end
	end))

	local ok, err = pcall(function()
		local holder =
			assert(Metadata.write(emitter, State.previewRecovery, raw, priorWire), "Missing preview recovery")
		lease.storage = holder
		carriers[holder] = { emitter = emitter, before = before, solo = rawSolo }
		link(holder:GetAttributeChangedSignal(State.previewRecovery):Connect(changed))
		link(holder.AncestryChanged:Connect(changed))

		local published = current(lease)
		assert(published, "Source recovery ownership changed before suppression.")
		lease.record = published
		emitter.Enabled = false
	end)

	lease.writing = false

	if not ok then
		Source.release(lease)
		error(err)
	end

	if not current(lease) or emitter.Enabled then
		Source.release(lease)
		error("Could not suppress the working copy source.")
	end

	return lease
end

local function recoveryRecord(emitter: ParticleEmitter): State.PreviewRecord?
	if owners[emitter] or game:GetService("RunService"):IsRunning() then
		return nil
	end

	local record = State.preview(emitter)
	local marker, problem = Marker.read(emitter)

	local user = game:GetService("StudioService"):GetUserId()

	if not record or record.user ~= user or problem or (marker and marker.owner ~= user) then
		return nil
	end

	return record
end

function Source.recoverable(emitter: ParticleEmitter): boolean
	return recoveryRecord(emitter) ~= nil
end

function Source.recover(emitter: ParticleEmitter): boolean
	local record = recoveryRecord(emitter)
	if not record then
		return false
	end

	-- The first edit after opening a saved place can fold this cleanup into its
	-- Undo step, even though this Studio session never acquired the lease.
	leased[emitter] = true
	watchHistory()
	local raw, holder = State.previewWire(emitter)

	restore(emitter, record)
	local actual, storage = State.previewWire(emitter)
	if actual == raw and storage == holder then
		if holder then
			Metadata.write(emitter, State.previewRecovery, nil, raw)
		else
			emitter:SetAttribute(State.previewAttribute, nil)
		end
	end

	return true
end

function Source.stats(): { active: number, connections: number, historyCarriers: number }
	local retained = 0

	for _ in historyCarriers do
		retained += 1
	end

	return { active = active, connections = connections, historyCarriers = retained }
end

return Source
