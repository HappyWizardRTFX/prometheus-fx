--!strict
-- One curve that is being edited. Its parts are in the folder editorsession.
local Types = require(script.Parent.Parent.Shared.Types)
local Sources = require(script.Parent.Parent.Shared.curves.ValueSource)
local Compiler = require(script.Parent.Parent.Shared.compile.BackendCompiler)
local Contract = require(script.Parent.editorsession.Contract)
local Limits = require(script.Parent.editorsession.Limits)
local Loading = require(script.Parent.editorsession.Loading)
local Editing = require(script.Parent.editorsession.Editing)
local Envelopes = require(script.Parent.editorsession.Envelopes)
local Compiling = require(script.Parent.editorsession.Compiling)
local Saving = require(script.Parent.editorsession.Saving)

local Session = {}

Session.__index = Session

export type Exposure = Contract.Exposure
export type Snapshot = Contract.Snapshot
export type PropertyBinding = Contract.PropertyBinding
export type History = Contract.History
export type Phase = Contract.Phase
export type Session = Contract.Session

function Session.emit(self: Contract.Session)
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

function Session.phase(self: Contract.Session): Contract.Phase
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

function Session.isEditable(self: Contract.Session): boolean
	local phase = self:phase()
	return (phase == "Ready" or phase == "Editing") and (not self.binding.writable or self.binding.writable())
end

function Session.new(
	definition: Types.PropertyDefinition,
	binding: Contract.PropertyBinding,
	history: Contract.History
): Contract.Session
	local snapshot = binding.read()
	local doc = binding.importNative(snapshot.native)
	local self: Contract.Session = setmetatable({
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
	}, Session) :: any

	self:reload()
	self.initial = { snapshot = self.expected, doc = Sources.copyDocument(self.document) }
	self.disconnect = binding.observe(function()
		self:observe()
	end)

	return self
end

function Session.select(self: Contract.Session, ids: { [string]: boolean }, active: string?)
	self.selection = table.clone(ids)
	self.activeId = active
	self:emit()
end

function Session.view(self: Contract.Session): Types.Document
	return self.document
end

function Session.presetSource(self: Contract.Session, preserve: boolean?): Types.ValueSource
	local chain = self.presetChain
	if preserve and chain and chain.revision == self.revision and chain.epoch == self.epoch then
		return chain.source
	end

	return self.document.source
end

function Session.rememberPreset(self: Contract.Session, source: Types.ValueSource, preserve: boolean?)
	self.presetChain = if preserve
		then { source = Sources.copy(source), revision = self.revision, epoch = self.epoch }
		else nil
end

function Session.close(self: Contract.Session)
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

-- Keeps the curve inside the allowed range.
Session.setTolerance = Limits.setTolerance
Session.projectKeepInRange = Limits.projectKeepInRange
Session.setKeepInRange = Limits.setKeepInRange

-- Reads the curve from the emitter.
Session.reload = Loading.reload
Session.observe = Loading.observe

-- Changes the curve.
Session.begin = Editing.begin
Session.command = Editing.command
Session.anchorGesture = Editing.anchorGesture
Session.queueGesture = Editing.queueGesture

-- Checks an envelope in small steps.
Session.submitEnvelope = Envelopes.submitEnvelope
Session.advanceEnvelope = Envelopes.advanceEnvelope

-- Turns the curve into the values Roblox plays.
Session.compileDraft = Compiling.compileDraft
Session.compile = Compiling.compile
Session.prepare = Compiling.prepare

-- Writes the curve and closes the Undo step.
Session.receive = Saving.receive
Session.stopFinish = Saving.stopFinish
Session.scheduleFinish = Saving.scheduleFinish
Session.commit = Saving.commit
Session.finishRecording = Saving.finishRecording
Session.preview = Saving.preview
Session.flush = Saving.flush
Session.cancel = Saving.cancel
Session.historyChanged = Saving.historyChanged
Session.settle = Saving.settle

return Session
