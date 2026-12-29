--!strict
-- Writes the curve and closes the Undo step.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Sources = require(script.Parent.Parent.Parent.Shared.curves.ValueSource)
local Compiler = require(script.Parent.Parent.Parent.Shared.compile.BackendCompiler)
local Store = require(script.Parent.Parent.Parent.studio.DocumentStore)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Saving = {}

-- Also usable by a future bounded asynchronous compiler. Closed/old results cannot win.
function Saving.receive(self: Contract.Session, artifact: Types.CompiledArtifact, epoch: number): boolean
	if self.closed or epoch ~= self.epoch or artifact.revision ~= self.revision then
		return false
	end

	self.compiled = artifact
	return true
end

function Saving.stopFinish(self: Contract.Session)
	local pending = self.finishThread
	self.finishThread = nil

	if pending and coroutine.status(pending) == "suspended" then
		pcall(task.cancel, pending)
	end
end

-- A released gesture must not wait a whole render frame per2.5ms compiler
-- portion. Resume one current owner at the next task resumption point instead.
-- The compiler's proof/checkpoint and all flush ownership checks are unchanged.
function Saving.scheduleFinish(self: Contract.Session)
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

function Saving.commit(self: Contract.Session)
	if self.operation and not self.historyError then
		self.ending = true
		self:scheduleFinish()
	end
end

function Saving.finishRecording(self: Contract.Session, status: string?, authorApplied: boolean?)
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
		if reload or not Helpers.same(self.binding.read(), self.expected) then
			self:reload()
		end

		if notice then
			self.message = notice
		end
	end
end

local function writeOwnedArtifact(self: Contract.Session, artifact: Types.CompiledArtifact)
	local expected = self.expected
	if expected.exposure then
		assert(Helpers.same(self.binding.read(), expected), "External Color or Brightness change preserved")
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

local function saveDocument(self: Contract.Session, encoded: string, operation: Contract.Operation)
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

function Saving.preview(self: Contract.Session)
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
function Saving.flush(self: Contract.Session)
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

	if not self.binding.alive() or not Helpers.same(self.binding.read(), self.expected) then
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

function Saving.cancel(self: Contract.Session)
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
		if not self.operation and not Helpers.same(current, op.snapshot) then
			-- A foreign write (or failed restore) must not become an expected
			-- baseline while the author document still describes the old value.
			self:reload()
			return
		end

		self.expected = current
	end

	self:emit()
end

function Saving.historyChanged(self: Contract.Session): boolean
	if self.closed then
		return false
	end

	local current = self.binding.read()
	if Helpers.same(current, self.expected) then
		return false
	end

	local selection, active = table.clone(self.selection), self.activeId
	self:cancel()
	self:reload()

	local initial = self.initial
	if not current.metadata and initial and Helpers.same(current, initial.snapshot) then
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
function Saving.settle(self: Contract.Session)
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

return Saving
