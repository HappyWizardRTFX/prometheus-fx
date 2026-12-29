--!strict
-- Checks an envelope in small steps.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Sources = require(script.Parent.Parent.Parent.Shared.curves.ValueSource)
local Store = require(script.Parent.Parent.Parent.studio.DocumentStore)
local EnvelopeConstraint = require(script.Parent.Parent.EnvelopeConstraint)
local Contract = require(script.Parent.Contract)

local Envelopes = {}

-- One resumable worker owns the gesture baseline. New requests replace its
-- candidate, and stale candidate proofs are abandoned at the next checkpoint.
function Envelopes.submitEnvelope(
	self: Contract.Session,
	requested: Types.Document,
	base: Types.Document,
	precision: number?
)
	local op = self.operation :: Contract.Operation
	self.constraintMetrics.requests += 1
	self.constraintError, self.constraintResult = nil, nil
	local previous = self.constraintWork
	if previous and previous.operation == op and previous.base == base and previous.epoch == self.epoch then
		previous.requested, previous.serial = requested, previous.serial + 1
		previous.revision, previous.requestedAt = self.revision, os.clock()
		previous.precision = precision or 1e-6

		return
	end

	local work: Contract.ConstraintWork = {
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

function Envelopes.advanceEnvelope(self: Contract.Session): boolean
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

return Envelopes
