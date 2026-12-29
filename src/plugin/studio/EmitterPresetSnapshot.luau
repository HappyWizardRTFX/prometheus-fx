--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Properties = require(script.Parent.ParticleProperties)
local Beta = require(script.Parent.ParticleBetaProperties)
local Metadata = require(script.Parent.AuthoringMetadata)
local Document = require(script.Parent.DocumentStore)
local Lighting = require(script.Parent.ColorLighting)
local Temporary = require(script.Parent.TemporaryPreview)
local Codec = require(script.Parent.ValueCodec)
local Safe = require(script.Parent.SafePayload)
local Read = require(script.Parent.SettingsRead)
local Marker = require(script.Parent.IsolationMarker)
local EditorState = require(script.Parent.Parent.Runtime.EditorState)

local Snapshot = {}

export type Attribute = { key: string, value: Codec.Value }
export type Container = { name: string, attributes: { Attribute } }

export type Data = {
	version: number,
	enabled: boolean?,
	properties: { [string]: Codec.Value },
	attributes: { Attribute },
	containers: { Container },
	autoPlay: boolean,
	legacyAutoPlay: boolean,
	portableBurst: boolean?,
	timedStream: boolean?,
}

export type Reader = (ParticleEmitter, string) -> (any, string?)

local propertyNames = table.clone(Properties)
table.insert(propertyNames, "Texture")
table.insert(propertyNames, "Rate")
Snapshot.properties = table.freeze(propertyNames)

local propertySet: { [string]: boolean } = {}

for _, name in propertyNames do
	propertySet[name] = true
end

for _, name in Beta.names do
	propertySet[name] = true
end

local containers: { [string]: boolean } = { [Metadata.name] = true, [Metadata.legacyName] = true }
local excluded: { [string]: boolean } = {}

for _, name in
	{
		Identity.temporary.attribute,
		Identity.temporary.legacy,
		Identity.temporary.formatKey,
		Identity.temporary.session,
		Identity.isolation.attribute,
		Identity.isolation.legacy,
		EditorState.previewAttribute,
		"RTFXTexturePreviewFormat",
		"RTFXTexturePreviewSession",
	}
do
	excluded[name] = true
end

function Snapshot.isTransientAttribute(name: string): boolean
	return excluded[name] == true
end

local function allowedAttribute(key: string, root: boolean): boolean
	if root then
		return not excluded[key]
	end

	return key ~= EditorState.previewRecovery and key ~= EditorState.previewMuteOwner
end

local function attributes(object: Instance, root: boolean): { Attribute }
	local source, keys, result = object:GetAttributes(), {}, {}
	for key in source do
		if allowedAttribute(key, root) then
			table.insert(keys, key)
		end
	end

	table.sort(keys)
	assert(#keys <= 4096, "The emitter snapshot exceeds 4096 attributes per object")

	for _, key in keys do
		local value, problem = Codec.encodeAttribute(source[key])
		assert(value, problem or "Could not encode attribute")
		table.insert(result, { key = Codec.bytes(key), value = value })
	end

	return result
end

-- Native values only, for detecting a local edit across the final settings read.
-- Encoding, validation and preview ownership are handled by capture before publishing.
function Snapshot.nativeState(emitter: ParticleEmitter): any
	local state: { [any]: any } = {
		enabled = emitter.Enabled,
		attributes = emitter:GetAttributes(),
		tags = emitter:GetTags(),
	}

	for _, property in propertyNames do
		if property == "Texture" then
			local content = (emitter :: any).TextureContent
			state[property] = { content.SourceType, content.Uri, content.Object }
		else
			state[property] = (emitter :: any)[property]
		end
	end

	for _, property in Beta.names do
		local readable, value = pcall(function()
			return (emitter :: any)[property]
		end)
		if readable then
			state[property] = if Beta.isContent(property)
				then { value.SourceType, value.Uri, value.Object }
				else value
		end
	end

	for _, child in emitter:GetChildren() do
		if containers[child.Name] then
			state[child] = { name = child.Name, attributes = child:GetAttributes() }
		end
	end

	return state
end

local function decodedAttributes(raw: any, root: boolean): { [string]: any }
	assert(Safe.array(raw, 4096), "Unsupported attribute collection")
	local result: { [string]: any } = {}

	for _, entry in raw do
		assert(Safe.fields(entry, { key = true, value = true }), "Unsupported attribute record")
		local key = assert(Codec.string(entry.key), "Invalid attribute name encoding")
		assert(
			key ~= "" and result[key] == nil and allowedAttribute(key, root),
			"Invalid/reserved attribute name"
		)

		local value, problem = Codec.decodeAttribute(entry.value)
		assert(not problem, problem)
		result[key] = value
	end

	return result
end

local function portableTexture(emitter: ParticleEmitter): string
	local content = (emitter :: any).TextureContent
	if
		content.SourceType == Enum.ContentSourceType.Object
		or content.SourceType == Enum.ContentSourceType.Opaque
	then
		error("Upload the texture to Roblox before saving this emitter as a preset")
	end

	local uri = if content.SourceType == Enum.ContentSourceType.Uri then content.Uri else emitter.Texture
	assert(
		type(uri) == "string" and not string.match(string.lower(uri), "^rbxtemp:"),
		"Upload the texture to Roblox before saving this emitter as a preset"
	)

	return uri
end

local function betaValue(property: string, value: any): any
	if not Beta.isContent(property) then
		return value
	end

	assert(
		value.SourceType == Enum.ContentSourceType.Uri or value.SourceType == Enum.ContentSourceType.None,
		"Upload " .. property .. " to Roblox before saving this emitter as a preset"
	)

	local uri = if value.SourceType == Enum.ContentSourceType.Uri then value.Uri else ""
	assert(type(uri) == "string" and not uri:lower():match("^rbxtemp:"), "Unsupported " .. property .. " URI")
	return uri
end

local function authoring(emitter: ParticleEmitter)
	for _, definition in Definitions.product do
		local payload, invalid = Metadata.read(emitter, definition)
		assert(not invalid, "Conflicting authoring storage; original preserved")

		if payload then
			local doc, _, problem = Document.decode(payload, definition)
			assert(doc, problem or "Unsupported authoring data")
		end
	end

	assert(
		Lighting.validBrightnessStorage(emitter),
		"Unsupported Brightness authoring data; original preserved"
	)

	local hasRuntime = false

	for _, key in Schema.keys do
		hasRuntime = hasRuntime or emitter:GetAttribute(key) ~= nil
	end

	if hasRuntime or emitter:HasTag(Schema.burstTag) or emitter:HasTag(Schema.durationTag) then
		local config, issues = Schema.readRuntime(emitter)
		assert(config, if issues[1] then issues[1].message else "Unsupported PFX runtime data")
	end
end

function Snapshot.checkAuthoring(emitter: ParticleEmitter): (boolean, string?)
	local ok, problem = pcall(function()
		authoring(emitter)
		return true
	end)

	return ok, if ok then nil else ErrorText.clean(problem)
end

function Snapshot.capture(emitter: ParticleEmitter, reader: Reader?): (Data?, string?)
	if not emitter:IsA("ParticleEmitter") or Temporary.is(emitter) then
		return nil, "Open an authored ParticleEmitter first"
	end

	local ok, result = pcall(function(): Data
		authoring(emitter)
		local enabled, enabledProblem

		if reader then
			enabled, enabledProblem = reader(emitter, "Enabled")
		else
			enabled = emitter.Enabled
		end

		assert(
			not enabledProblem and type(enabled) == "boolean",
			enabledProblem or "Invalid authored Enabled state"
		)

		local marker = Marker.read(emitter)
		local preview, previewProblem = EditorState.preview(emitter)
		assert(not previewProblem, "Unsupported working copy recovery data; original preserved")

		if marker or preview then
			enabled = EditorState.authoredEnabled(emitter)
		end

		local properties: { [string]: Codec.Value } = {}

		for _, property in propertyNames do
			local value, problem

			if property == "Texture" then
				value = portableTexture(emitter)
			elseif reader then
				value, problem = reader(emitter, property)
			else
				value = (emitter :: any)[property]
			end

			assert(not problem, problem)
			local encoded, invalid = Codec.encode(value)
			assert(encoded, invalid or "Could not encode emitter property")
			properties[property] = encoded
		end

		for _, property in Beta.names do
			local readable, value = pcall(function()
				return (emitter :: any)[property]
			end)
			if readable then
				local encoded, invalid = Codec.encode(betaValue(property, value))
				assert(encoded, invalid)
				properties[property] = encoded
			end
		end

		local saved: { Container } = {}
		local seen: { [string]: boolean } = {}

		for _, child in emitter:GetChildren() do
			if containers[child.Name] then
				assert(
					not seen[child.Name] and child:IsA("Configuration") and child:GetAttribute("Format") == 1,
					"Unsupported authoring container; original preserved"
				)

				seen[child.Name] = true
				table.insert(saved, { name = Codec.bytes(child.Name), attributes = attributes(child, false) })
			end
		end

		table.sort(saved, function(a, b)
			return a.name < b.name
		end)

		return {
			version = 1,
			enabled = enabled,
			properties = properties,
			attributes = attributes(emitter, true),
			containers = saved,
			autoPlay = emitter:HasTag(Schema.tag),
			portableBurst = if emitter:HasTag(Schema.burstTag) then true else nil,
			timedStream = if emitter:HasTag(Schema.durationTag) then true else nil,
			legacyAutoPlay = emitter:HasTag(Schema.legacyTag),
		}
	end)

	return if ok then result else nil,
		if ok then nil else "Could not capture emitter: " .. ErrorText.clean(result)
end

local previewContainerName = Codec.bytes(EditorState.previewAuthoring)
local formatName = Codec.bytes("Format")
local formatValue = Codec.encode(1)

local function authoredSnapshot(data: Data): Data
	for index, container in data.containers do
		local entry = container.attributes[1]
		if
			container.name == previewContainerName
			and #container.attributes == 1
			and entry.key == formatName
			and Read.equal(entry.value, formatValue)
		then
			local copy = table.clone(data)
			copy.containers = table.clone(data.containers)
			table.remove(copy.containers, index)

			return copy
		end
	end

	return data
end

-- A working copy can create its recovery holder while a save is in progress.
-- Capture already filters the recovery attributes. Compare the remaining
-- authored content without changing the scene or the stored v1 record.
function Snapshot.sameAuthored(before: Data, after: Data): boolean
	return Read.equal(before, after) or Read.equal(authoredSnapshot(before), authoredSnapshot(after))
end

-- Older v1 captures did not record Enabled or FlipbookBlendFrames. Expand
-- them for new instances only; stored wires retain the original field presence.
local freshEmitter = Instance.new("ParticleEmitter")
local defaultBlend: Codec.Value = table.freeze({ kind = "boolean", data = freshEmitter.FlipbookBlendFrames })
freshEmitter:Destroy()

function Snapshot.forCreation(saved: Data): Data
	if saved.enabled ~= nil and saved.properties.FlipbookBlendFrames ~= nil then
		return saved
	end

	local result = table.clone(saved)
	if result.enabled == nil then
		result.enabled = saved.timedStream ~= true
	end

	if saved.properties.FlipbookBlendFrames == nil then
		result.properties = table.clone(saved.properties)
		result.properties.FlipbookBlendFrames = defaultBlend
	end

	return result
end

-- Materialize only outside Workspace. This validates real property and attribute
-- constraints without touching the source/target or generating scripts.
-- AutoPlay tags are returned as data and applied by the scene transaction.
function Snapshot.materialize(raw: any): (ParticleEmitter?, string?)
	local emitter = Instance.new("ParticleEmitter")
	local ok, problem = pcall(function()
		assert(Safe.fields(raw, {
			version = true,
			enabled = true,
			properties = true,
			attributes = true,
			containers = true,
			autoPlay = true,
			legacyAutoPlay = true,
			portableBurst = true,
			timedStream = true,
		}) and raw.version == 1, "Unsupported emitter snapshot version")

		assert(
			(raw.enabled == nil or type(raw.enabled) == "boolean")
				and (raw.portableBurst == nil or type(raw.portableBurst) == "boolean")
				and (raw.timedStream == nil or type(raw.timedStream) == "boolean")
				and type(raw.autoPlay) == "boolean"
				and type(raw.legacyAutoPlay) == "boolean",
			"Invalid AutoPlay state"
		)

		assert(Safe.fields(raw.properties, propertySet), "Unsupported emitter property")
		raw = Snapshot.forCreation(raw)

		for _, property in propertyNames do
			assert(raw.properties[property] ~= nil, "Missing emitter property: " .. property)
			local value, invalid = Codec.decode(raw.properties[property])
			assert(not invalid, invalid)

			local native: any = emitter
			native[property] = value
		end

		for _, property in Beta.names do
			local stored = raw.properties[property]
			if stored then
				local value, invalid = Codec.decode(stored)
				assert(not invalid, invalid)

				if Beta.isContent(property) then
					assert(
						type(value) == "string" and not value:lower():match("^rbxtemp:"),
						"Unsupported " .. property .. " URI"
					)

					value = if value == "" then Content.none else Content.fromUri(value)
				end

				local native: any = emitter
				if pcall(function()
					return native[property]
				end) then
					native[property] = value
					assert(
						Read.equal(Codec.encode(betaValue(property, native[property])), stored),
						"Emitter property cannot round-trip unchanged: " .. property
					)
				end
			end
		end

		portableTexture(emitter)

		for key, value in decodedAttributes(raw.attributes, true) do
			emitter:SetAttribute(key, value)
		end

		assert(Safe.array(raw.containers, 2), "Unsupported authoring containers")
		local seen: { [string]: boolean } = {}

		for _, entry in raw.containers do
			assert(
				Safe.fields(entry, { name = true, attributes = true }),
				"Unsupported authoring container record"
			)

			local name = assert(Codec.string(entry.name), "Invalid authoring container name")
			assert(containers[name] and not seen[name], "Unknown or duplicate authoring container")
			seen[name] = true

			local values = decodedAttributes(entry.attributes, false)
			assert(values.Format == 1, "Unsupported authoring container format")
			local child = Instance.new("Configuration")
			child.Name, child.Parent = name, emitter

			for key, value in values do
				child:SetAttribute(key, value)
			end
		end

		if raw.timedStream then
			emitter:AddTag(Schema.durationTag)
			emitter.Enabled = false
		end

		if raw.portableBurst then
			emitter:AddTag(Schema.burstTag)
		end

		-- Optional in v1: old snapshots retain their established defaults. New
		-- snapshots preserve authored On/Off rather than an active Solo override.
		if raw.enabled ~= nil then
			emitter.Enabled = raw.enabled
		end

		authoring(emitter)

		for _, property in propertyNames do
			local actual, invalid = Codec.encode((emitter :: any)[property])
			assert(
				actual and not invalid and Read.equal(actual, raw.properties[property]),
				"Emitter property cannot round-trip unchanged: " .. property
			)
		end

		assert(
			Read.equal(attributes(emitter, true), raw.attributes),
			"Emitter attributes did not round-trip unchanged"
		)

		for _, entry in raw.containers do
			local child = assert(emitter:FindFirstChild(assert(Codec.string(entry.name))))
			assert(
				Read.equal(attributes(child, false), entry.attributes),
				"Authoring attributes did not round-trip unchanged"
			)
		end
	end)

	if not ok then
		emitter:Destroy()
		return nil, "Unsupported emitter snapshot: " .. ErrorText.clean(problem)
	end

	return emitter, nil
end

function Snapshot.validate(raw: any): (Data?, string?)
	local emitter, problem = Snapshot.materialize(raw)
	if not emitter then
		return nil, problem
	end

	emitter:Destroy()
	return raw :: Data, nil
end

return Snapshot
