--!strict
-- Turns the curve into the values Roblox plays.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Compiler = require(script.Parent.Parent.Parent.Shared.compile.BackendCompiler)
local Contract = require(script.Parent.Contract)

local Compiling = {}

local function compileDocument(
	self: Contract.Session,
	doc: Types.Document,
	definition: Types.PropertyDefinition,
	revision: number,
	basis: Contract.Snapshot,
	checkpoint: (() -> ())?
)
	if self.binding.compileDocument then
		return self.binding.compileDocument(doc, revision, basis, checkpoint)
	end

	return Compiler.compile(doc, definition, definition.backends[1] or "Unsupported", revision, checkpoint)
end

function Compiling.compileDraft(self: Contract.Session, doc: Types.Document): Types.CompiledArtifact
	return compileDocument(self, doc, self.definition, self.revision, self.expected)
end

function Compiling.compile(self: Contract.Session): Types.CompiledArtifact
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
function Compiling.prepare(self: Contract.Session): Types.CompiledArtifact?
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

return Compiling
