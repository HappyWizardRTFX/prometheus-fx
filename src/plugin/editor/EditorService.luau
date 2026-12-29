--!strict
-- Transport-neutral API. A future MCP server receives bounded data commands,
-- never UI coordinates or executable source. Binding identity belongs to owner.
local Session = require(script.Parent.EditorSession)
local Commands = require(script.Parent.Commands)
local Sources = require(script.Parent.Parent.Shared.curves.ValueSource)
local Store = require(script.Parent.Parent.studio.DocumentStore)
local Types = require(script.Parent.Parent.Shared.Types)

local Service = {}

type Result = {
	status: string,
	message: string?,
	authorApplied: boolean?,
	revision: number?,
	epoch: number?,
	artifact: Types.CompiledArtifact?,
	document: Types.Document?,
}

type PresetPort = {
	list: () -> { { id: string, name: string } },
	resolve: (string, boolean?, boolean?) -> (Types.Document?, string?),
	save: (string) -> any,
}

export type Request = {
	targetHandle: string,
	propertyId: string,
	documentId: string,
	revision: number,
	epoch: number,
	commands: { Commands.Command },
}

function Service.new(getSession: () -> Session.Session?, presets: PresetPort?)
	local previous: Session.Session? = nil
	local targetHandle = Store.id()
	local function current(): Session.Session?
		local s = getSession()
		if s ~= previous then
			previous = s
			targetHandle = Store.id()
		end

		return s
	end

	local function snapshot()
		local s = current()
		if not s or s.closed or s.deleted then
			return { status = "TargetGone" }
		end

		return {
			status = "Ready",
			apiVersion = 1,
			targetHandle = targetHandle,
			propertyId = if s then s.definition.id else nil,
			document = Sources.copyDocument(s.document),
			revision = s.revision,
			epoch = s.epoch,
			phase = s:phase(),
		}
	end

	local function prepare(request: Request): (Session.Session?, Types.Document?, string?)
		local s = current()
		if not s or s.closed or s.deleted then
			return nil, nil, "TargetGone"
		end

		if s.readonly then
			return nil, nil, "Unsupported"
		end

		if
			request.targetHandle ~= targetHandle
			or request.propertyId ~= s.definition.id
			or request.documentId ~= s.document.id
			or request.revision ~= s.revision
			or request.epoch ~= s.epoch
		then
			return nil, nil, "Conflict"
		end

		if s.operation then
			return nil, nil, "Busy"
		end

		if #request.commands < 1 or #request.commands > 256 then
			return nil, nil, "Rejected"
		end

		local doc = Sources.copyDocument(s.document)

		for _, command in request.commands do
			local err = Commands.apply(doc, command, Store.id, s.definition.maxAuthorKeys, s.definition)
			if err then
				return nil, nil, err
			end
		end

		local valid, err = Store.validate(doc, s.definition)
		if not valid then
			return nil, nil, err
		end

		return s, doc, nil
	end

	local function failure(err: string?): Result
		local known = err == "Conflict" or err == "Busy" or err == "TargetGone" or err == "Unsupported"

		return {
			status = if known then err or "Rejected" else "Rejected",
			message = err,
			authorApplied = false,
		}
	end

	local function apply(request: Request): Result
		local s, doc, err = prepare(request)
		if not s or not doc then
			return failure(err)
		end

		local envelope = false

		for _, command in request.commands do
			envelope = envelope
				or command.channel == "envelope"
				or command.constrainEnvelope == true
				or (
					(command.kind == "Mode" or command.kind == "Interpolation" or command.kind == "Weighted")
					and doc.source.channels.envelope ~= nil
				)
		end

		if not s:command({ kind = "Replace", preset = doc, constrainEnvelope = envelope }) then
			return failure(s.message)
		end

		if not s.operation then
			return { status = "Unchanged", authorApplied = false, revision = s.revision, epoch = s.epoch }
		end

		local token = if s.operation then s.operation.token else nil
		s:commit()
		s:settle()

		local outcome = s.lastResult
		local applied = outcome ~= nil and outcome.token == token and outcome.authorApplied

		local unchanged = outcome ~= nil
			and outcome.token == token
			and outcome.status == "Unchanged"
			and not s.constraintError

		return {
			status = if unchanged
				then "Unchanged"
				else if applied
						and outcome
						and outcome.status == "Applied"
					then "Applied"
					else "Rejected",
			authorApplied = applied,
			revision = s.revision,
			epoch = s.epoch,
			message = s.message,
		}
	end

	return {
		getCapabilities = function()
			local s = current()

			return {
				apiVersion = 1,
				targetHandle = targetHandle,
				propertyId = if s then s.definition.id else nil,
				backend = if s then s.definition.backends[1] else "Unsupported",
				maxBatchCommands = 256,
				arbitraryCode = false,
				transport = "in-process",
				backspace = "Unsupported",
			}
		end,

		getSnapshot = snapshot,

		listPresets = function()
			return if presets
				then { status = "Ready", presets = presets.list() }
				else { status = "Unsupported" }
		end,

		savePreset = function(request: Request, name: string)
			if not presets then
				return { status = "Unsupported" }
			end

			local s = current()
			if not s then
				return { status = "TargetGone" }
			end

			local copy = table.clone(request)
			copy.commands = { { kind = "Replace", preset = s.document } }
			local owner, _, err = prepare(copy)
			if not owner then
				return failure(err)
			end

			return presets.save(name)
		end,

		applyPreset = function(request: Request, id: string, preserveEnvelope: boolean?, mirrored: boolean?)
			if not presets then
				return { status = "Unsupported" }
			end

			local owner = current()
			local source = if owner then owner:presetSource(preserveEnvelope) else nil
			local doc, problem = presets.resolve(id, preserveEnvelope, mirrored)
			if not doc then
				return { status = "Rejected", message = problem or "Unknown preset" }
			end

			local copy = table.clone(request)
			copy.commands = { { kind = "Replace", preset = doc } }
			local result = apply(copy)
			if owner and source and (result.authorApplied or result.status == "Unchanged") then
				owner:rememberPreset(source, preserveEnvelope)
			end

			return result
		end,

		previewCommands = function(request): Result
			local s, doc, err = prepare(request)
			if not s or not doc then
				return failure(err)
			end

			local artifact = s:compileDraft(doc)

			return {
				status = if artifact.status == "Rejected" or artifact.status == "Unsupported"
					then artifact.status
					else "Ready",
				document = doc,
				artifact = artifact,
			}
		end,

		applyCommands = apply,
	}
end

return Service
