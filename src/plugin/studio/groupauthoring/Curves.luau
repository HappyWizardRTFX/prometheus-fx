--!strict
-- Edits one curve for all emitters.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Sources = require(script.Parent.Parent.Parent.Shared.curves.ValueSource)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Store = require(script.Parent.Parent.DocumentStore)
local Metadata = require(script.Parent.Parent.AuthoringMetadata)
local ColorLighting = require(script.Parent.Parent.ColorLighting)
local ColorStorage = require(script.Parent.Parent.BrightnessStorage)
local Batch = require(script.Parent.Parent.BatchEdit)
local HttpService = game:GetService("HttpService")
local Overrides = require(script.Parent.Parent.TextureOverrides)
local Contract = require(script.Parent.Contract)
local Members = require(script.Parent.Members)
local Helpers = require(script.Parent.Helpers)
local Skipping = require(script.Parent.Skipping)

local Curves = {}

-- What stays the same while the curve is open.
type Setup = {
	primary: ParticleEmitter,
	base: Session.PropertyBinding,
	def: Types.PropertyDefinition,
	ports: Contract.CurvePorts,
	numeric: boolean,
}

local function skip(setup: Setup, op: Contract.Operation, member: Contract.Member, reason: string)
	table.insert(op.skipped, member.label .. " (" .. reason .. ")")

	if member.emitter == setup.primary then
		op.primarySkipped = true
	end
end

-- Prepares a new value for every emitter whose property is a number curve.
local function numberPlans(
	setup: Setup,
	op: Contract.Operation,
	metadata: string,
	doc: Types.Document
): { Batch.Plan }
	local def = setup.def
	local value = assert(op.value, "The group edit has no compiled curve")
	local plans: { Batch.Plan } = {}
	local property = def.property

	for _, member in op.roster.eligible do
		local emitter = member.emitter
		local target = emitter :: any
		local blocked = Skipping.skippedMember(member, def)
		if blocked then
			skip(setup, op, member, blocked)
			continue
		end

		local before = member.metadata
		local latest, carrierInvalid = Metadata.read(emitter, def)
		if carrierInvalid or (latest ~= before and latest and not Store.decode(latest, def)) then
			skip(setup, op, member, "invalid authoring storage")
			continue
		end

		local function unchanged(expected: string?): boolean
			local live, corrupt = Metadata.read(emitter, def)
			return not corrupt and live == expected
		end

		local fields: { Batch.Field } = {}

		if target[property] ~= value or member.native ~= value then
			table.insert(fields, {
				before = member.native,
				after = value,

				read = function()
					return target[property]
				end,

				write = function(nextValue)
					target[property] = nextValue
				end,
			})
		end

		local shape = member.source
		local replaceMetadata = not before
			or not shape
			or not Sources.sameShape(shape, doc.source)
			or (member.native ~= value and latest ~= nil)
		if replaceMetadata then
			table.insert(fields, {
				before = before,
				after = metadata,

				read = function()
					local live, invalid = Metadata.read(emitter, def)
					assert(not invalid, "Authoring storage changed during the edit.")
					return live
				end,

				write = function(nextValue)
					Metadata.write(emitter, def, nextValue)
				end,
			})
		end

		if #fields > 0 then
			table.insert(plans, {
				fields = fields,

				guard = function()
					return emitter.Parent == member.parent
						and Members.blocked(emitter) == nil
						and not Helpers.legacy(emitter, def)
				end,

				preflight = function()
					return unchanged(before)
				end,

				verify = function()
					assert(
						unchanged(if replaceMetadata then metadata else before),
						"Authoring storage changed during the edit."
					)
				end,
			})
		end
	end

	return plans
end

-- Prepares a new value for every emitter whose property is a color.
local function colorPlans(setup: Setup, op: Contract.Operation, doc: Types.Document): { Batch.Plan }
	local primary, def = setup.primary, setup.def
	local plans: { Batch.Plan } = {}
	local artifact = assert(op.artifact, "Missing compiled Color curve")

	for _, member in op.roster.eligible do
		local emitter = member.emitter
		local blocked = Skipping.skippedMember(member, def)
		if blocked or not ColorLighting.validBrightnessStorage(emitter) then
			skip(setup, op, member, blocked or "invalid authoring storage")
			continue
		end

		local lighting = assert(member.lighting, "Missing member Color controller")
		local before = assert(member.exposure, "Missing member Color exposure")
		local result = if emitter == primary
			then artifact
			else op.previewArtifacts[emitter] or lighting.groupArtifact(
				def,
				before,
				doc,
				artifact.revision
			)
		local plan = lighting.groupPlan(def, before, doc, result)
		local guard = plan.guard
		plan.guard = function()
			return guard() and not Members.blocked(emitter) and not Helpers.legacy(emitter, def)
		end

		table.insert(plans, plan)
	end

	return plans
end

local function authored(setup: Setup, op: Contract.Operation, metadata: string)
	local primary, base, def, ports = setup.primary, setup.base, setup.def, setup.ports
	local doc = assert(Store.decode(metadata, def), "The group edit has no authored curve")
	local plans = if setup.numeric then numberPlans(setup, op, metadata, doc) else colorPlans(setup, op, doc)
	local count, problem = Batch.apply(plans, op.label, ports.current)
	assert(count, problem)

	if primary:IsDescendantOf(game) then
		op.current = base.read()
	end
end

-- Shows the edited curve on temporary copies of the emitters.
local function showOnCopies(
	setup: Setup,
	op: Contract.Operation,
	artifact: Types.CompiledArtifact,
	document: Types.Document?,
	emit: boolean
)
	local primary, def, ports, numeric = setup.primary, setup.def, setup.ports, setup.numeric
	for _, member in op.previewMembers do
		local emitter = member.emitter
		if not ports.preview(emitter) or emitter.Parent ~= member.parent then
			continue
		end

		local copy = op.copies[emitter]
		if not copy then
			local ok, fresh = pcall(Helpers.previewCopy, emitter, op.owned)
			if ok and fresh then
				op.copies[emitter] = fresh
				copy = fresh
			end
		end

		if copy then
			Overrides.appearance(emitter, copy)

			if numeric then
				(copy :: any)[def.property] = op.value
			else
				local result = artifact

				if emitter ~= primary then
					local lighting = assert(member.lighting, "Missing member Color controller")
					local before = assert(member.exposure, "Missing member Color exposure")
					result = lighting.groupArtifact(
						def,
						before,
						assert(document, "Missing Color document"),
						artifact.revision
					)
					op.previewArtifacts[emitter] = result
				end

				if result.colorPoints then
					copy.Color = ColorStorage.sequence(result.colorPoints)

					if result.brightness then
						copy.Brightness = result.brightness
					end
				end
			end

			if emit then
				copy:Emit(1)
			end
		end
	end
end

local function writeArtifact(
	setup: Setup,
	op: Contract.Operation,
	artifact: Types.CompiledArtifact,
	document: Types.Document?
)
	local def, numeric = setup.def, setup.numeric
	op.artifact = artifact
	table.clear(op.previewArtifacts)

	if numeric then
		local points = assert(artifact.points, "The group edit needs native scalar keys")
		local keys: { NumberSequenceKeypoint } = {}

		for _, point in points do
			table.insert(keys, NumberSequenceKeypoint.new(point.t, point.value, point.envelope))
		end

		op.value = NumberSequence.new(keys)
		op.current.native = Store.native(points)
	else
		local points = assert(artifact.colorPoints, "Missing compiled Color keys")
		local after = table.clone(assert(op.current.exposure, "Missing primary Color exposure"))
		after.color = ColorStorage.sequence(points)
		after.brightness = artifact.brightness or after.brightness
		op.current.exposure = after
		op.current.native = if def.valueType == "Color"
			then Store.colorNative(points)
			else Store.native({
				{ t = 0, value = after.brightness, envelope = 0 },
				{ t = 1, value = after.brightness, envelope = 0 },
			})
	end

	local now = os.clock()
	local emit = now >= op.nextEmit
	if emit then
		op.nextEmit = now + 0.12
	end

	showOnCopies(setup, op, artifact, document, emit)
end

function Curves.curveBinding(
	primary: ParticleEmitter,
	base: Session.PropertyBinding,
	def: Types.PropertyDefinition,
	ports: Contract.CurvePorts
): (Session.PropertyBinding, Session.History)
	local active: Contract.Operation? = nil
	local reconcile, notice = false, nil :: string?
	local binding = table.clone(base)
	binding.afterHistory = function()
		local force, message = reconcile, notice
		reconcile, notice = false, nil
		return force, message
	end

	-- Keep in range and fit quality are settings. Only an edit gives members the primary curve.
	binding.preferenceOnly = true
	local setup: Setup =
		{ primary = primary, base = base, def = def, ports = ports, numeric = Members.numeric(def) }

	binding.read = function()
		local op = active
		return if op then op.current else base.read()
	end

	binding.alive = function()
		return active ~= nil or base.alive()
	end

	binding.writable = function()
		return active ~= nil
			or (
				ports.current()
				and Members.blocked(primary) == nil
				and not Helpers.legacy(primary, def)
				and (not base.writable or base.writable())
			)
	end

	binding.observe = function(callback)
		return base.observe(function()
			if not active then
				callback()
			end
		end)
	end

	binding.repeatEdit = function()
		local op = active
		return #(if op then op.roster else ports.capture()).differences > 0
	end

	binding.writeArtifact = function(artifact, document)
		writeArtifact(setup, assert(active, "The group gesture has ended"), artifact, document)
	end

	binding.writeCompoundMetadata = function(encoded, _before, _after, _artifact, pending)
		assert(not pending, "The group did not change because the curve exceeds native accuracy")
		authored(setup, assert(active, "The group gesture has ended"), encoded)
	end

	binding.rollback = function() end

	return binding,
		{
			begin = function(label)
				if not ports.current() or active then
					return nil
				end

				local roster = ports.capture()
				if roster.primary ~= primary then
					return nil
				end

				local handle = "PFX.Group." .. HttpService:GenerateGUID(false)
				active = {
					handle = handle,
					label = label or ("Edit " .. def.property),
					roster = roster,
					current = table.clone(base.read()),
					copies = {},
					owned = {},
					previewArtifacts = {},
					previewMembers = if roster.size > Helpers.previewLimit
						then { roster.entries[primary] }
						else roster.eligible,
					nextEmit = 0,
					skipped = {},
				}

				ports.started()
				return handle
			end,

			finish = function(handle)
				local op = active
				if not op or op.handle ~= handle then
					return
				end

				active = nil
				reconcile, notice = op.primarySkipped == true, Skipping.skippedNotice(op.skipped)
				Helpers.retirePreviews(op.owned)
				ports.released()
			end,
		}
end

return Curves
