--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Types = require(script.Parent.Parent.Shared.Types)
local Sources = require(script.Parent.Parent.Shared.curves.ValueSource)
local Compiler = require(script.Parent.Parent.Shared.compile.BackendCompiler)
local Store = require(script.Parent.Parent.studio.DocumentStore)
local Commands = require(script.Parent.Commands)
local EnvelopeConstraint = require(script.Parent.EnvelopeConstraint)
local Session = {}
Session.__index = Session
export type Exposure = {
	color: ColorSequence,
	brightness: number,
	influence: number,
	emission: number,
	gradient: string?,
	curve: string?,
	brightnessPayload: string?,
	projection: string?,
	colorMode: string?,
}
export type Snapshot = {
	native: Types.NativeSnapshot,
	metadata: string?,
	invalidMetadata: boolean?,
	exposure: Exposure?,
}
export type PropertyBinding = {
	read: () -> Snapshot,
	alive: () -> boolean,
	importNative: (Types.NativeSnapshot) -> Types.Document,
	writeArtifact: (Types.CompiledArtifact, Types.Document?) -> (),
	writeSnapshot: (Types.NativeSnapshot) -> (),
	writeMetadata: (string?) -> (),
	observe: (() -> ()) -> () -> (),
	compileDocument: ((Types.Document, number, Snapshot, (() -> ())?) -> Types.CompiledArtifact)?,
	validateEdit: ((Types.Document) -> string?)?,
	-- A projection or fit-quality change never writes these targets; only edits do.
	preferenceOnly: boolean?,
	keepAuthored: ((Snapshot) -> boolean?)?,
	writable: (() -> boolean)?,
	repeatEdit: (() -> boolean)?,
	afterHistory: (() -> (boolean, string?))?,
	writeCompoundMetadata: ((string, Snapshot, Snapshot, Types.CompiledArtifact?, boolean) -> ())?,
	rollback: ((Snapshot, Snapshot) -> ())?,
}
export type History = { begin: (string?, boolean?) -> string?, finish: (string, boolean?) -> () }
export type Phase = "Ready" | "Editing" | "Finishing" | "ReadOnly" | "Unavailable" | "Closed"
type Operation = {
	doc: Types.Document,
	gestureBase: Types.Document?,
	snapshot: Snapshot,
	token: string,
	changed: boolean,
	wasDirty: boolean,
	editError: string?,
	envelopeBaseline: EnvelopeConstraint.Certificate?,
}
type ConstraintWork = {
	operation: Operation,
	base: Types.Document,
	requested: Types.Document,
	serial: number,
	precision: number,
	epoch: number,
	revision: number,
	requestedAt: number,
	baseline: EnvelopeConstraint.Certificate?,
	worker: thread?,
}
export type Session = typeof(setmetatable(
	{} :: {
		definition: Types.PropertyDefinition,
		binding: PropertyBinding,
		history: History,
		document: Types.Document,
		expected: Snapshot,
		initial: { snapshot: Snapshot, doc: Types.Document }?,
		revision: number,
		epoch: number,
		selection: { [string]: boolean },
		activeId: string?,
		compiled: Types.CompiledArtifact?,
		compileThread: thread?,
		finishThread: thread?,
		compileRevision: number,
		compileEpoch: number,
		constraintWork: ConstraintWork?,
		constraintError: string?,
		constraintResult: EnvelopeConstraint.Result?,
		presetChain: { source: Types.ValueSource, revision: number, epoch: number }?,
		constraintMetrics: {
			requests: number,
			applied: number,
			slices: number,
			maxSliceMs: number,
			lastLatencyMs: number,
		},
		lastResult: { token: string, status: string, authorApplied: boolean }?,
		historyError: string?,
		appliedArtifact: Types.CompiledArtifact?,
		previewWorkspace: Compiler.PreviewWorkspace?,
		operation: Operation?,
		ending: boolean,
		readonly: boolean,
		closed: boolean,
		deleted: boolean,
		message: string,
		dirty: boolean,
		onChanged: (() -> ())?,
		disconnect: (() -> ())?,
	},
	Session
))

local function sameExposure(a: Exposure?, b: Exposure?): boolean
	if not a or not b then
		return a == b
	end
	return a.color == b.color
		and a.brightness == b.brightness
		and a.influence == b.influence
		and a.emission == b.emission
		and a.gradient == b.gradient
		and a.curve == b.curve
		and a.brightnessPayload == b.brightnessPayload
		and a.projection == b.projection
		and a.colorMode == b.colorMode
end

local function same(a: Snapshot, b: Snapshot): boolean
	return a.metadata == b.metadata
		and a.invalidMetadata == b.invalidMetadata
		and sameExposure(a.exposure, b.exposure)
		and Store.sameNative(a.native, b.native)
end

function Session.emit(self: Session)
	local editError = self.constraintError or (self.operation and self.operation.editError)
	if
		editError
		and (
			self.message == ""
			or self.message == "Preparing native approximation..."
			or self.message == "Verifying curve bounds..."
		)
	then
		self.message = editError
	end
	if self.onChanged then
		self.onChanged()
	end
end

function Session.phase(self: Session): Phase
	if self.closed then
		return "Closed"
	end
	if self.deleted then
		return "Unavailable"
	end
	if self.readonly then
		return "ReadOnly"
	end
	if self.operation then
		return if self.ending then "Finishing" else "Editing"
	end
	return "Ready"
end

function Session.isEditable(self: Session): boolean
	local phase = self:phase()
	return (phase == "Ready" or phase == "Editing") and (not self.binding.writable or self.binding.writable())
end

function Session.setTolerance(self: Session, value: number, relativeTolerance: number?): boolean
	local relative = relativeTolerance or 0
	if
		value ~= value
		or value <= 0
		or value == math.huge
		or relative ~= relative
		or relative < 0
		or relative == math.huge
	then
		return false
	end
	if value == self.definition.absoluteTolerance and relative == self.definition.relativeTolerance then
		return true
	end
	if self.ending then
		self:settle()
	end
	if self.operation then
		self.message = "Finish the current edit before changing quality."
		self:emit()
		return false
	end
	if self.binding.preferenceOnly then
		self.definition.absoluteTolerance = value
		self.definition.relativeTolerance = relative
		self.epoch += 1
		self.revision += 1
		self.compiled = nil
		self.compileThread = nil
		self:emit()
		return true
	end
	if not self:begin() then
		return false
	end
	self.definition.absoluteTolerance = value
	self.definition.relativeTolerance = relative
	self.epoch += 1
	self.revision += 1
	self.compiled = nil
	self.compileThread = nil
	if self.operation then
		self.operation.changed = true
	end
	self:commit()
	self:emit()
	return true
end

function Session.projectKeepInRange(self: Session, enabled: boolean?)
	if self.definition.keepInRange == enabled then
		return
	end
	self.definition.keepInRange = enabled
	self.epoch += 1
	self.revision += 1
	self.compiled, self.compileThread = nil, nil
	self.appliedArtifact = nil
	self:emit()
end

-- Recompile the raw source under a new projection in one recording.
function Session.setKeepInRange(self: Session, enabled: boolean, moved: Types.Document?): boolean
	if self.definition.valueType ~= "Scalar" then
		return false
	end
	if self.ending then
		self:settle()
	end
	if self.operation then
		return false
	end
	if not moved and self.definition.keepInRange == enabled then
		return true
	end
	local function preferenceOnly(): boolean
		self:projectKeepInRange(enabled)
		return true
	end
	if not moved and (self.binding.preferenceOnly or not self:isEditable()) then
		return preferenceOnly()
	end
	local previousMessage = self.message
	if not self:begin(if moved then "Move keys into range" else "Keep in range") then
		if not moved then
			self.message = previousMessage
			return preferenceOnly()
		end
		return false
	end
	if moved and not self:command({ kind = "Replace", preset = moved }) then
		self:cancel()
		return false
	end
	self.definition.keepInRange = enabled
	self.epoch += 1
	self.revision += 1
	self.compiled, self.compileThread = nil, nil
	if self.operation then
		self.operation.changed = true
	end
	self:commit()
	self:emit()
	return true
end

function Session.new(
	definition: Types.PropertyDefinition,
	binding: PropertyBinding,
	history: History
): Session
	local snapshot = binding.read()
	local doc = binding.importNative(snapshot.native)
	local self: Session = setmetatable({
		definition = definition,
		binding = binding,
		history = history,
		document = doc,
		expected = snapshot,
		initial = nil,
		revision = 0,
		epoch = 1,
		selection = {},
		activeId = nil,
		compiled = nil,
		compileThread = nil,
		finishThread = nil,
		compileRevision = -1,
		compileEpoch = -1,
		constraintWork = nil,
		constraintError = nil,
		constraintResult = nil,
		presetChain = nil,
		constraintMetrics = { requests = 0, applied = 0, slices = 0, maxSliceMs = 0, lastLatencyMs = 0 },
		lastResult = nil,
		historyError = nil,
		appliedArtifact = nil,
		previewWorkspace = nil,
		operation = nil,
		ending = false,
		readonly = false,
		closed = false,
		deleted = false,
		message = "",
		dirty = false,
		onChanged = nil,
		disconnect = nil,
	}, Session)
	self:reload()
	self.initial = { snapshot = self.expected, doc = Sources.copyDocument(self.document) }
	self.disconnect = binding.observe(function()
		self:observe()
	end)
	return self
end

function Session.reload(self: Session)
	if self.closed then
		return
	end
	if self.operation then
		self:cancel()
		if self.operation then
			return
		end
	end
	self.epoch += 1
	self.constraintWork, self.constraintError, self.constraintResult = nil, nil, nil
	self.revision += 1
	self.compiled = nil
	self.compileThread = nil
	self.appliedArtifact = nil
	local previous, selection, active = self.document, self.selection, self.activeId
	self.expected = self.binding.read()
	self.dirty = false
	self.deleted = not self.binding.alive()
	self.readonly = self.expected.invalidMetadata == true
	self.message = if self.readonly then "Invalid authoring storage; original preserved" else ""
	self.document = self.binding.importNative(self.expected.native)
	local nativeImport = true
	local text = self.expected.metadata
	if text then
		local judge = self.binding.keepAuthored
		local saved, problem = Store.effectiveAuthoring(
			text,
			self.definition,
			self.expected.native,
			if judge
				then function()
					return judge(self.expected)
				end
				else nil
		)
		if saved then
			nativeImport = false
			self.document = Sources.copyDocument(saved)
			self.dirty = saved.pendingNative == true
		elseif problem then
			self.readonly = true
			self.message = problem
		else
			self.message = "Native curve updated."
		end
	end
	-- Native edits have no author GUIDs. Reuse unique matching native times so
	-- the active endpoint remains editable, without merging neighboring keys.
	if nativeImport then
		local color = self.document.source.kind == "ColorGradient"
		local channel = if color then "r" else "value"
		local old = previous.source.channels[channel]
		local current = self.document.source.channels[channel]
		if old and current then
			for i, key in current.keys do
				local candidate: Types.Key? = nil
				local oldCount, newCount = 0, 0
				for _, oldKey in old.keys do
					if Store.float32(oldKey.t) == key.t then
						oldCount += 1
					end
				end
				for _, other in current.keys do
					if other.t == key.t then
						newCount += 1
					end
				end
				if oldCount == 1 and newCount == 1 then
					for _, other in old.keys do
						if Store.float32(other.t) == key.t then
							candidate = other
						end
					end
				end
				if candidate and selection[candidate.id] then
					local linked: { string } = if color then { "r", "g", "b" } else { "value", "envelope" }
					for _, name in linked do
						local c = self.document.source.channels[name]
						if c and c.keys[i] and c.keys[i].t == key.t then
							c.keys[i].id = candidate.id
						end
					end
				end
			end
		end
	end
	local surviving = {}
	for _, curve in self.document.source.channels do
		for _, key in curve.keys do
			if selection[key.id] then
				surviving[key.id] = true
			end
		end
	end
	self.selection = surviving
	self.activeId = if active and surviving[active] then active else nil
	local checked, err = Store.validate(self.document, self.definition)
	if
		checked
		and (
			self.document.source.kind == "Channels"
			or (self.document.source.kind == "Constant" and not self.document.source.channels.value)
		)
	then
		self.readonly = true
		self.message = "Unsupported authoring source; native data is shown read-only."
	end
	if not checked then
		self.readonly = true
		self.message = err or "Invalid document"
		if self.document.source.kind == "NativeEnvelope" then
			local value = self.document.source.channels.value
			for i = 2, #value.keys do
				if value.keys[i].t == value.keys[i - 1].t then
					self.message =
						"Native scalar keys at the same time are not supported; original preserved."
					break
				end
			end
		end
	end
	self:emit()
end

function Session.observe(self: Session)
	if self.closed then
		return
	end
	if not self.binding.alive() then
		self.deleted = true
		self:cancel()
		self.message = "Target was removed. Refresh after restoring it."
		self:emit()
		return
	end
	local current = self.binding.read()
	if same(current, self.expected) then
		return
	end
	self:cancel()
	self:reload()
end

function Session.select(self: Session, ids: { [string]: boolean }, active: string?)
	self.selection = table.clone(ids)
	self.activeId = active
	self:emit()
end

function Session.view(self: Session): Types.Document
	return self.document
end

function Session.presetSource(self: Session, preserve: boolean?): Types.ValueSource
	local chain = self.presetChain
	if preserve and chain and chain.revision == self.revision and chain.epoch == self.epoch then
		return chain.source
	end
	return self.document.source
end

function Session.rememberPreset(self: Session, source: Types.ValueSource, preserve: boolean?)
	self.presetChain = if preserve
		then { source = Sources.copy(source), revision = self.revision, epoch = self.epoch }
		else nil
end

function Session.begin(self: Session, label: string?, distinguishEmpty: boolean?): boolean
	if self.ending then
		self:settle()
	end
	if not self:isEditable() then
		if self.ending then
			self.message = "Finishing previous edit..."
			self:emit()
		end
		return false
	end
	if self.operation then
		return true
	end
	if not self.binding.alive() then
		self:observe()
		return false
	end
	if not same(self.binding.read(), self.expected) then
		self:observe()
		return false
	end
	local began, token = pcall(self.history.begin, label, distinguishEmpty)
	if not began then
		self.message = "Could not begin history recording: " .. ErrorText.clean(token)
		self:emit()
		return false
	end
	if not token then
		self.message = "Another history recording is active"
		self:emit()
		return false
	end
	self.operation = {
		wasDirty = self.dirty,
		doc = Sources.copyDocument(self.document),
		snapshot = self.expected,
		token = token,
		changed = false,
	}
	return true
end

function Session.command(self: Session, command: Commands.Command, fromGestureStart: boolean?): boolean
	if self.ending then
		self:settle()
	end
	if not self:isEditable() then
		if self.ending then
			self.message = "Finishing previous edit..."
			self:emit()
		end
		return false
	end
	local previous = self.operation
	local noEnvelope = self.definition.envelopeHint ~= nil
	if noEnvelope and command.channel == "envelope" then
		return false
	end
	local base = if fromGestureStart and previous then previous.gestureBase or previous.doc else self.document
	local candidate = Sources.copyDocument(base)
	local err = Commands.apply(candidate, command, Store.id, self.definition.maxAuthorKeys, self.definition)
	if noEnvelope then
		candidate.source.channels = { value = candidate.source.channels.value }
		if candidate.source.kind == "NativeEnvelope" then
			candidate.source.kind = "Curve"
		end
	end
	if
		candidate.source.kind == "Channels"
		or (candidate.source.kind == "Constant" and not candidate.source.channels.value)
	then
		err = "Source cannot be edited by this property editor"
	end
	candidate.pendingNative = true
	if not err then
		local _, encodingError = Store.validate(candidate, self.definition)
		err = encodingError
	end
	if not err and self.binding.validateEdit then
		err = self.binding.validateEdit(candidate)
		if previous then
			if previous.editError and self.message == previous.editError then
				self.message = ""
			end
			previous.editError = err
		end
	end
	if err then
		self.message = err
		self:emit()
		return false
	end
	if Sources.same(candidate.source, self.document.source) then
		self.constraintWork, self.constraintError, self.constraintResult = nil, nil, nil
		if self.binding.repeatEdit and self.binding.repeatEdit() then
			if not self:begin(command.historyLabel) then
				return false
			end
			local operation = assert(self.operation, "Missing explicit group operation")
			operation.changed = true
		end
		return true
	end
	if not self:begin(command.historyLabel) then
		return false
	end
	local op = self.operation :: Operation
	if
		command.channel == "envelope"
		or command.constrainEnvelope
		or (
			(command.kind == "Mode" or command.kind == "Interpolation" or command.kind == "Weighted")
			and candidate.source.channels.envelope ~= nil
		)
	then
		self:submitEnvelope(candidate, base, command.envelopePrecision)
		return true
	end
	self.constraintWork, self.constraintError, self.constraintResult = nil, nil, nil
	self.document = candidate
	self.dirty = true
	self.revision += 1
	self.compiled = nil
	self.compileThread = nil
	op.changed = true
	self.message = ""
	self:emit()
	return true
end

-- One resumable worker owns the gesture baseline. New requests replace its
-- candidate, and stale candidate proofs are abandoned at the next checkpoint.
function Session.submitEnvelope(
	self: Session,
	requested: Types.Document,
	base: Types.Document,
	precision: number?
)
	local op = self.operation :: Operation
	self.constraintMetrics.requests += 1
	self.constraintError, self.constraintResult = nil, nil
	local previous = self.constraintWork
	if previous and previous.operation == op and previous.base == base and previous.epoch == self.epoch then
		previous.requested, previous.serial = requested, previous.serial + 1
		previous.revision, previous.requestedAt = self.revision, os.clock()
		previous.precision = precision or 1e-6
		return
	end
	local work: ConstraintWork = {
		operation = op,
		base = base,
		requested = requested,
		serial = 1,
		precision = precision or 1e-6,
		epoch = self.epoch,
		revision = self.revision,
		requestedAt = os.clock(),
		baseline = if base == op.doc then op.envelopeBaseline else nil,
		worker = nil,
	}
	self.constraintWork = work
	local stale, cancelled = {}, {}
	work.worker = coroutine.create(function()
		local mark = os.clock()
		local serial: number? = nil
		local function checkpoint()
			if
				self.closed
				or self.constraintWork ~= work
				or self.operation ~= op
				or self.epoch ~= work.epoch
				or self.revision ~= work.revision
			then
				error(cancelled)
			end
			if serial and serial ~= work.serial then
				error(stale)
			end
			if os.clock() - mark >= 0.0025 then
				coroutine.yield()
				mark = os.clock()
				if
					self.closed
					or self.constraintWork ~= work
					or self.operation ~= op
					or self.epoch ~= work.epoch
					or self.revision ~= work.revision
				then
					error(cancelled)
				end
				if serial and serial ~= work.serial then
					error(stale)
				end
			end
		end
		if not work.baseline then
			work.baseline = EnvelopeConstraint.certify(base.source, self.definition, checkpoint)
			if base == op.doc then
				op.envelopeBaseline = work.baseline
			end
		end
		while true do
			serial = work.serial
			local ok, document, result = pcall(
				EnvelopeConstraint.solve,
				base,
				work.requested,
				self.definition,
				checkpoint,
				work.precision,
				work.baseline
			)
			if ok and serial == work.serial then
				return { document = document, result = result }
			end
			if not ok and document ~= stale then
				error(if document == cancelled then "Envelope request was cancelled." else tostring(document))
			end
			serial = nil
			checkpoint()
		end
	end)
end

function Session.advanceEnvelope(self: Session): boolean
	local work = self.constraintWork
	if not work then
		return true
	end
	if
		self.closed
		or self.operation ~= work.operation
		or self.epoch ~= work.epoch
		or self.revision ~= work.revision
	then
		self.constraintWork = nil
		return true
	end
	local started = os.clock()
	local worker = work.worker :: thread
	local ok, outcome = coroutine.resume(worker)
	self.constraintMetrics.slices += 1
	self.constraintMetrics.maxSliceMs =
		math.max(self.constraintMetrics.maxSliceMs, (os.clock() - started) * 1000)
	if not ok then
		self.constraintWork = nil
		self.constraintError = "Envelope verification failed; the last verified value was kept. "
			.. ErrorText.clean(outcome)
		self.message = self.constraintError or "Envelope verification failed."
		return true
	end
	if coroutine.status(worker) ~= "dead" then
		self.message = "Checking Envelope limits..."
		return false
	end
	self.constraintWork = nil
	local result = outcome.result :: EnvelopeConstraint.Result
	self.constraintResult = if result.limited and not result.message then result else nil
	self.constraintError = result.message
	if outcome.document then
		local candidate = outcome.document :: Types.Document
		local checked, invalid = Store.validate(candidate, self.definition)
		if not checked then
			self.constraintError = invalid
				or "Envelope verification failed; the last verified value was kept."
		-- command proved requested != current; the unchanged revision/epoch guards
		-- retain that proof when solve returns the request without adjustments.
		elseif result.unchangedRequest or not Sources.same(candidate.source, self.document.source) then
			candidate.pendingNative = true
			self.document = candidate
			self.dirty = true
			self.revision += 1
			self.compiled, self.compileThread = nil, nil
			work.operation.changed = true
			self.constraintMetrics.applied += 1
		end
	end
	self.constraintMetrics.lastLatencyMs = (os.clock() - work.requestedAt) * 1000
	self.message = self.constraintError or ""
	return true
end

-- Coalesce pointer positions while the current canonical revision compiles.
-- Display data may follow the pointer ahead of canonical/native updates; no
-- artifact can overwrite a newer canonical revision or a different target.
function Session.anchorGesture(self: Session)
	-- Adding then moving a key is one recording. Keep the pre-add document for Cancel/Undo.
	if self.operation then
		self.operation.gestureBase = self.document
	end
end
function Session.queueGesture(self: Session, command: Commands.Command): boolean
	return self:command(command, true)
end
local function compileDocument(
	self: Session,
	doc: Types.Document,
	definition: Types.PropertyDefinition,
	revision: number,
	basis: Snapshot,
	checkpoint: (() -> ())?
)
	if self.binding.compileDocument then
		return self.binding.compileDocument(doc, revision, basis, checkpoint)
	end
	return Compiler.compile(doc, definition, definition.backends[1] or "Unsupported", revision, checkpoint)
end

function Session.compileDraft(self: Session, doc: Types.Document): Types.CompiledArtifact
	return compileDocument(self, doc, self.definition, self.revision, self.expected)
end

function Session.compile(self: Session): Types.CompiledArtifact
	if not self.compiled or self.compiled.provisional or self.compiled.revision ~= self.revision then
		self.compiled = compileDocument(
			self,
			self.document,
			self.definition,
			self.revision,
			if self.operation then self.operation.snapshot else self.expected
		)
	end
	return self.compiled :: Types.CompiledArtifact
end

-- One resumable compiler per session, with a small measured work slice. A newer
-- document drops the old coroutine; there are no unbounded queued jobs.
function Session.prepare(self: Session): Types.CompiledArtifact?
	if self.compiled and not self.compiled.provisional and self.compiled.revision == self.revision then
		return self.compiled
	end
	if not self.compileThread or self.compileRevision ~= self.revision then
		local doc, definition, revision = self.document, self.definition, self.revision
		local basis = if self.operation then self.operation.snapshot else self.expected
		self.compileRevision = revision
		self.compileEpoch = self.epoch
		self.compileThread = coroutine.create(function()
			local mark = os.clock()
			return compileDocument(self, doc, definition, revision, basis, function()
				if os.clock() - mark >= 0.0025 then
					coroutine.yield()
					mark = os.clock()
				end
			end)
		end)
	end
	local worker = self.compileThread :: thread
	local ok, result = coroutine.resume(worker)
	if not ok then
		self.compileThread = nil
		self.compiled = {
			status = "Rejected",
			backend = self.definition.backends[1] or "Unsupported",
			revision = self.revision,
			points = nil,
			error = 0,
			tolerance = 0,
			randomnessChanged = false,
			requiresAcceptance = false,
			diagnostics = { debug.traceback(worker, tostring(result)) },
			work = 0,
		}
	elseif coroutine.status(worker) == "dead" then
		self.compileThread = nil
		self:receive(result :: Types.CompiledArtifact, self.compileEpoch)
	else
		self.message = "Preparing native approximation..."
		return nil
	end
	return self.compiled
end

-- Also usable by a future bounded asynchronous compiler. Closed/old results cannot win.
function Session.receive(self: Session, artifact: Types.CompiledArtifact, epoch: number): boolean
	if self.closed or epoch ~= self.epoch or artifact.revision ~= self.revision then
		return false
	end
	self.compiled = artifact
	return true
end

function Session.stopFinish(self: Session)
	local pending = self.finishThread
	self.finishThread = nil
	if pending and coroutine.status(pending) == "suspended" then
		pcall(task.cancel, pending)
	end
end
-- A released gesture must not wait a whole render frame per2.5ms compiler
-- portion. Resume one current owner at the next task resumption point instead.
-- The compiler's proof/checkpoint and all flush ownership checks are unchanged.
function Session.scheduleFinish(self: Session)
	if self.finishThread or self.closed or self.historyError or not self.ending or not self.operation then
		return
	end
	local operation, epoch = self.operation, self.epoch
	self.finishThread = task.defer(function()
		self.finishThread = nil
		if
			self.closed
			or self.operation ~= operation
			or self.epoch ~= epoch
			or not self.ending
			or self.historyError
		then
			return
		end
		self:flush()
		if self.operation == operation and self.epoch == epoch then
			self:scheduleFinish()
		end
	end)
end
function Session.commit(self: Session)
	if self.operation and not self.historyError then
		self.ending = true
		self:scheduleFinish()
	end
end

function Session.finishRecording(self: Session, status: string?, authorApplied: boolean?)
	self:stopFinish()
	local op = self.operation
	if op then
		local ok, err = pcall(function()
			self.history.finish(op.token)
			return ""
		end)
		if not ok then
			-- A native call can fail before or after completing its work. Keep the
			-- token for explicit Refresh recovery; never blindly roll back or spin.
			self.historyError = ErrorText.clean(err)
			self.readonly, self.ending = true, false
			self.lastResult = { token = op.token, status = "Rejected", authorApplied = authorApplied == true }
			self.message = "History finalization is unconfirmed. Editing paused; Refresh to retry or restart Studio. "
				.. ErrorText.clean(err)
			return
		end
		self.lastResult =
			{ token = op.token, status = status or "Unchanged", authorApplied = authorApplied == true }
		-- The last legal sample may finish compiling after the pointer crossed a limit.
		if op.editError and (not status or status == "Applied") then
			self.message = op.editError
		elseif status == "Cancelled" and self.message == op.editError then
			self.message = ""
		end
	end
	if self.historyError then
		self.readonly = false
	end
	self.historyError = nil
	self.operation = nil
	self.ending = false
	if self.binding.afterHistory then
		local reload, notice = self.binding.afterHistory()
		if reload or not same(self.binding.read(), self.expected) then
			self:reload()
		end
		if notice then
			self.message = notice
		end
	end
end

local function writeOwnedArtifact(self: Session, artifact: Types.CompiledArtifact)
	local expected = self.expected
	if expected.exposure then
		assert(same(self.binding.read(), expected), "External Color or Brightness change preserved")
	end
	self.binding.writeArtifact(artifact, self.document)
	local observed = self.binding.read()
	self.expected = {
		native = observed.native,
		metadata = expected.metadata,
		invalidMetadata = expected.invalidMetadata,
		exposure = observed.exposure,
	}
	assert(
		observed.metadata == expected.metadata and observed.invalidMetadata == expected.invalidMetadata,
		"Concurrent authoring metadata preserved"
	)
end

local function saveDocument(self: Session, encoded: string, operation: Operation)
	if self.binding.writeCompoundMetadata then
		self.binding.writeCompoundMetadata(
			encoded,
			operation.snapshot,
			self.expected,
			self.appliedArtifact,
			self.document.pendingNative == true
		)
	else
		self.binding.writeMetadata(encoded)
	end
end

function Session.preview(self: Session)
	local artifact = self.compiled
	if not artifact or artifact.revision ~= self.revision then
		if self.binding.compileDocument then
			artifact = self:prepare()
		else
			if not self.previewWorkspace then
				self.previewWorkspace = Compiler.newPreviewWorkspace()
			end
			artifact = Compiler.preview(self.document, self.definition, self.revision, self.previewWorkspace)
		end
		self.compiled = artifact
	end
	if not artifact then
		self.message = "Verifying curve bounds..."
		return
	end
	if artifact.status == "Rejected" or artifact.status == "Unsupported" then
		self.message = table.concat(artifact.diagnostics, "; ")
		return
	end
	if self.appliedArtifact == artifact then
		return
	end
	local ok, err = pcall(function()
		writeOwnedArtifact(self, artifact :: Types.CompiledArtifact)
		self.appliedArtifact = artifact
	end)
	if not ok then
		self:cancel()
		self.message = "Preview failed: " .. ErrorText.clean(err)
	else
		self.message = ""
	end
end

-- Called once per editor Heartbeat. Only the newest revision is compiled/written.
function Session.flush(self: Session)
	local op = self.operation
	if self.closed or self.deleted or self.historyError then
		return
	end
	if not op then
		if self.readonly or (self.compiled and self.compiled.revision == self.revision) then
			return
		end
		local artifact = self:prepare()
		if artifact then
			if artifact.status == "Rejected" or artifact.status == "Unsupported" or self.dirty then
				self.message = table.concat(artifact.diagnostics, "; ")
			elseif artifact.requiresAcceptance then
				self.message = "Saved authoring uses an accepted native approximation"
			elseif self.message == "Preparing native approximation..." then
				self.message = ""
			end
		end
		self:emit()
		return
	end
	if not self.binding.alive() or not same(self.binding.read(), self.expected) then
		self:observe()
		return
	end
	local constrained = self.constraintWork ~= nil
	if constrained then
		if not self:advanceEnvelope() then
			self:emit()
			return
		end
	end
	if not op.changed then
		if self.ending then
			self:finishRecording()
		end
		if constrained then
			self:emit()
		end
		return
	end
	if not self.ending then
		self:preview()
		self:emit()
		return
	end
	local artifact = self:prepare()
	if not artifact then
		if not self.appliedArtifact or self.appliedArtifact.revision ~= self.revision then
			self:preview()
		end
		self:emit()
		return
	end
	if artifact.status == "Rejected" or artifact.status == "Unsupported" then
		self.message = table.concat(artifact.diagnostics, "; ")
		if self.ending then
			-- Save the unapplied authoring inside this same gesture transaction.
			-- Closing the panel must not lose a draft awaiting first approval.
			local ok, err = pcall(function()
				-- A refused final draft must keep the last valid preview from this
				-- gesture. Explicit cancel still restores op.snapshot selectively.
				self.expected = self.binding.read()
				self.document.pendingNative = true
				local encoded, invalid = Store.encode(self.document, self.expected.native, self.definition)
				assert(encoded, invalid or "Cannot save pending authoring")
				saveDocument(self, encoded, op)
				self.expected = self.binding.read()
				self:finishRecording("Pending", true)
				self.dirty = true
			end)
			if not ok then
				self:cancel()
				self.message = "Save failed: " .. ErrorText.clean(err)
			end
		end
		self:emit()
		return
	end
	local ok, err = pcall(function()
		if self.appliedArtifact ~= artifact then
			writeOwnedArtifact(self, artifact)
			self.appliedArtifact = artifact
		end
		if self.ending then
			self.document.pendingNative = false
			local encoded, invalid = Store.encode(self.document, self.expected.native, self.definition)
			if not encoded then
				error(invalid or "Cannot serialize document")
			end
			-- Snapshot uses the native value read back after the engine conversion.
			saveDocument(self, encoded, op)
			self.expected = self.binding.read()
			self.dirty = false
			if self.message == "Preparing native approximation..." then
				self.message = ""
			end
			self:finishRecording("Applied", true)
		end
	end)
	if not ok then
		self:cancel()
		self.message = "Apply failed: " .. ErrorText.clean(err)
	end
	self:emit()
end

function Session.cancel(self: Session)
	self:stopFinish()
	self.constraintWork, self.constraintError, self.constraintResult = nil, nil, nil
	local op = self.operation
	if not op then
		return
	end
	if self.historyError then
		self:finishRecording("Rejected", if self.lastResult then self.lastResult.authorApplied else false)
		self:emit()
		return
	end
	-- FinishRecording.Cancel rolls back all recorded writes in Studio, including
	-- external edits. Compare and restore ONLY our fields, then close with Commit.
	if self.binding.alive() and self.binding.rollback then
		self.binding.rollback(op.snapshot, self.expected)
	elseif self.binding.alive() then
		local current = self.binding.read()
		if
			Store.sameNative(current.native, self.expected.native)
			and not Store.sameNative(current.native, op.snapshot.native)
		then
			pcall(self.binding.writeSnapshot, op.snapshot.native)
			current = self.binding.read()
		end
		if current.metadata == self.expected.metadata and current.metadata ~= op.snapshot.metadata then
			pcall(self.binding.writeMetadata, op.snapshot.metadata)
		end
	end
	self.document = Sources.copyDocument(op.doc)
	self.dirty = op.wasDirty
	self.revision += 1
	self.compiled = nil
	self.appliedArtifact = nil
	self.compileThread = nil
	self:finishRecording("Cancelled", false)
	if self.binding.alive() then
		local current = self.binding.read()
		if not self.operation and not same(current, op.snapshot) then
			-- A foreign write (or failed restore) must not become an expected
			-- baseline while the author document still describes the old value.
			self:reload()
			return
		end
		self.expected = current
	end
	self:emit()
end

function Session.historyChanged(self: Session): boolean
	if self.closed then
		return false
	end
	local current = self.binding.read()
	if same(current, self.expected) then
		return false
	end
	local selection, active = table.clone(self.selection), self.activeId
	self:cancel()
	self:reload()
	local initial = self.initial
	if not current.metadata and initial and same(current, initial.snapshot) then
		self.document = Sources.copyDocument(initial.doc)
	end
	local surviving = {}
	for _, curve in self.document.source.channels do
		for _, key in curve.keys do
			if selection[key.id] then
				surviving[key.id] = true
			end
		end
	end
	self.selection = surviving
	self.activeId = if active and surviving[active] then active else nil
	self:emit()
	return true
end

-- Settle a released gesture before a new edit/target can replace its owner.
-- The compiler is bounded by author/native limits; external ownership checks
-- remain in flush. An unreleased gesture still cancels normally.
function Session.settle(self: Session)
	local operation = self.operation
	while
		operation
		and self.ending
		and self.operation == operation
		and not self.closed
		and not self.deleted
		and not self.historyError
	do
		self:flush()
	end
end

function Session.close(self: Session)
	if self.closed then
		return
	end
	if self.ending then
		self:settle()
	else
		self:cancel()
	end
	if self.historyError then
		warn("[Prometheus FX] " .. self.message)
	end
	self.closed = true
	self:stopFinish()
	self.constraintWork, self.constraintError, self.constraintResult = nil, nil, nil
	self.epoch += 1
	if self.previewWorkspace then
		Compiler.clearPreviewWorkspace(self.previewWorkspace)
		self.previewWorkspace = nil
	end
	self.compiled = nil
	self.onChanged = nil
	self.compileThread = nil
	if self.disconnect then
		self.disconnect()
		self.disconnect = nil
	end
end
return Session
