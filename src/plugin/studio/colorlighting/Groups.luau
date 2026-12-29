--!strict
-- Changes the color of several emitters.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Definitions = require(script.Parent.Parent.Parent.Shared.PropertyDefinitions)
local Store = require(script.Parent.Parent.DocumentStore)
local Batch = require(script.Parent.Parent.BatchEdit)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Groups = {}

-- Creates the group functions.
function Groups.create(light: Context.Context)
	local emitter = light.emitter
	local nativeSnapshot = light.nativeSnapshot
	local nativeBrightness = light.nativeBrightness
	local capture = light.capture
	local field = light.field

	local function groupDocument(
		definition: Types.PropertyDefinition
	): (Types.Document?, Context.Exposure?, string?)
		local before, invalid = capture()
		local data = if invalid then nil else light.dataOf(before)
		if not data then
			return nil, nil, "unsupported data"
		end

		if not data.packed and (before.curve or before.projection or before.colorMode) then
			return nil, nil, "legacy import"
		end

		if light.scalarReplaced(before, data) then
			return nil, nil, "Properties changed"
		end

		local scalar = definition.id == Definitions.Brightness.id
		if scalar and before.influence ~= 0 then
			return nil, nil, "Light influence"
		end

		local document = if scalar then light.authorCurve(definition, before) else light.gradient(before)
		return document, before, nil
	end
	light.groupDocument = groupDocument

	local function groupArtifact(
		definition: Types.PropertyDefinition,
		before: Context.Exposure,
		document: Types.Document,
		revision: number
	): Types.CompiledArtifact
		local compiler = assert(light.bind(definition).compileDocument, "Missing Color compiler")
		local native = if definition.id == Definitions.Brightness.id
			then nativeBrightness(before.brightness)
			else nativeSnapshot(before.color)

		return compiler(document, revision, { native = native, exposure = before })
	end
	light.groupArtifact = groupArtifact

	local function batchPlan(before: Context.Exposure, changes: { Context.Change }): Batch.Plan
		local expected = table.clone(before)
		local parent = emitter.Parent
		local journal: { Batch.Field } = {}

		for _, change in changes do
			local name, value = change.field, change.value
			local previous = field(expected, name)
			if value ~= previous then
				(expected :: any)[name] = value
				table.insert(journal, {
					before = previous,
					after = value,

					read = function()
						local current, invalid = capture()
						assert(not invalid, "Invalid Color authoring storage")
						return field(current, name)
					end,

					write = light.write[name],
				})
			end
		end

		local function matches(wanted: Context.Exposure): boolean
			local current, invalid = capture()
			return not invalid and light.samePair(current, wanted)
		end

		return {
			fields = journal,

			guard = function()
				return emitter.Parent == parent and emitter:IsDescendantOf(game)
			end,

			preflight = function()
				return matches(before)
			end,

			verify = function()
				assert(
					matches(expected),
					"A dependent Color or lighting value changed; external data preserved."
				)
			end,
		}
	end
	light.batchPlan = batchPlan

	local function groupPlan(
		definition: Types.PropertyDefinition,
		before: Context.Exposure,
		document: Types.Document,
		artifact: Types.CompiledArtifact
	): Batch.Plan
		assert(
			artifact.status ~= "Rejected" and artifact.status ~= "Unsupported",
			table.concat(artifact.diagnostics, " ")
		)

		local colorPoints = assert(artifact.colorPoints, "Missing Color keypoints for the group")
		local color = Helpers.sequence(colorPoints)
		local scalar = definition.id == Definitions.Brightness.id
		local after = table.clone(before)
		after.color = color

		local changes: { Context.Change } = { { field = "color", value = color } }

		if artifact.brightness then
			assert(before.influence == 0, "Brightness curve needs Light influence 0")
			after.brightness = artifact.brightness
			table.insert(changes, { field = "brightness", value = after.brightness })
		end

		document = table.clone(document)
		document.pendingNative = false
		local native = if scalar then nativeBrightness(after.brightness) else nativeSnapshot(after.color)
		local encoded, invalid = Store.encode(document, native, definition)
		assert(encoded, invalid)

		for _, change in light.compoundMetadata(scalar, encoded, before, after, artifact, false) do
			table.insert(changes, change)
		end

		return batchPlan(before, changes)
	end
	light.groupPlan = groupPlan
end

return Groups
