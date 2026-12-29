--!strict
-- Changes the curve.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Sources = require(script.Parent.Parent.Parent.Shared.curves.ValueSource)
local Store = require(script.Parent.Parent.Parent.studio.DocumentStore)
local Commands = require(script.Parent.Parent.Commands)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Editing = {}

function Editing.begin(self: Contract.Session, label: string?, distinguishEmpty: boolean?): boolean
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

	if not Helpers.same(self.binding.read(), self.expected) then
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

function Editing.command(
	self: Contract.Session,
	command: Commands.Command,
	fromGestureStart: boolean?
): boolean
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

	local op = self.operation :: Contract.Operation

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

-- Coalesce pointer positions while the current canonical revision compiles.
-- Display data may follow the pointer ahead of canonical/native updates; no
-- artifact can overwrite a newer canonical revision or a different target.
function Editing.anchorGesture(self: Contract.Session)
	-- Adding then moving a key is one recording. Keep the pre-add document for Cancel/Undo.
	if self.operation then
		self.operation.gestureBase = self.document
	end
end

function Editing.queueGesture(self: Contract.Session, command: Commands.Command): boolean
	return self:command(command, true)
end

return Editing
