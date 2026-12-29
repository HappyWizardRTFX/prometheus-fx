--!strict
-- Small functions that several of these parts use.
local Encoding = game:GetService("EncodingService")
local Identity = require(script.Parent.Parent.Parent.Shared.ProductIdentity).runtime
local Context = require(script.Parent.Context)

local Helpers = {}

Helpers.version, Helpers.packageName = Identity.version, Identity.package

Helpers.manifestKey = Identity.manifest

Helpers.forwardSource = '--!strict\nreturn require(script.Parent:WaitForChild("PFX"))\n'

Helpers.metadataKeys = {
	Identity.owner,
	Identity.versionKey,
	Identity.manifest,
	Identity.legacyOwner,
	Identity.legacyVersion,
	Identity.legacyManifest,
}

Helpers.rootMetadata = {} :: { [string]: boolean }

for _, key in Helpers.metadataKeys do
	Helpers.rootMetadata[key] = true
end

function Helpers.named(parent: Instance, name: string): Instance?
	local result: Instance? = nil

	for _, child in parent:GetChildren() do
		if child.Name == name then
			assert(not result, "Duplicate objects named " .. name .. ".")
			result = child
		end
	end

	return result
end

function Helpers.retainInRecovery(instance: Instance, folder: Folder?): Folder
	if folder then
		instance.Parent = folder
		return folder
	end

	local storage = game:GetService("ServerStorage")

	local index = 1
	while storage:FindFirstChild("PFX_RuntimeRecovery_" .. index) do
		index += 1
	end

	local recovery = Instance.new("Folder")
	recovery.Name, recovery.Parent = "PFX_RuntimeRecovery_" .. index, storage
	instance.Parent = recovery

	return recovery
end

function Helpers.owned(instance: Instance?): boolean
	return instance ~= nil
		and instance:GetAttribute(Identity.owner) == Helpers.packageName
		and type(instance:GetAttribute(Identity.versionKey)) == "number"
		and instance:GetAttribute(Identity.legacyOwner) == nil
		and instance:GetAttribute(Identity.legacyVersion) == nil
		and instance:GetAttribute(Identity.legacyManifest) == nil
end

function Helpers.legacyOwned(instance: Instance?): boolean
	return instance ~= nil
		and instance:GetAttribute(Identity.legacyOwner) == Identity.legacyPackage
		and type(instance:GetAttribute(Identity.legacyVersion)) == "number"
		and instance:GetAttribute(Identity.owner) == nil
		and instance:GetAttribute(Identity.versionKey) == nil
		and instance:GetAttribute(Identity.manifest) == nil
end

function Helpers.isCompatibilityAlias(instance: Instance): boolean
	return instance:IsA("ModuleScript")
		and Helpers.owned(instance)
		and instance:GetAttribute("PFXRuntimeCompatibility") == true
end

function Helpers.isLegacyBootstrap(instance: Instance): boolean
	return instance:IsA("LocalScript") and Helpers.legacyOwned(instance)
end

function Helpers.legacySlot(parent: Instance, name: string): Instance?
	local candidate: Instance? = nil

	for _, child in parent:GetChildren() do
		if child.Name == name and (Helpers.legacyOwned(child) or Helpers.owned(child)) then
			assert(not candidate, "Duplicate managed runtime: " .. name)
			candidate = child
		end
	end

	return candidate
end

function Helpers.installedVersion(instance: Instance): number
	return instance:GetAttribute(
		if Helpers.owned(instance) then Identity.versionKey else Identity.legacyVersion
	) :: number
end

function Helpers.stamp(instance: Instance?): string
	if not instance then
		return "absent"
	end

	local parts: { string } = {}

	for _, key in Helpers.metadataKeys do
		local value = instance:GetAttribute(key)
		table.insert(parts, key .. "=" .. typeof(value) .. ":" .. tostring(value))
	end

	return table.concat(parts, "\0")
end

function Helpers.readNodes(
	root: Instance,
	readSource: (LuaSourceContainer) -> string,
	bootstrap: boolean?
): Context.Nodes
	local nodes: Context.Nodes = {}
	local function walk(instance: Instance, path: string)
		assert(not nodes[path], "Duplicate package member: " .. path)
		local parts = { instance.ClassName }
		local source, unsaved = "", false

		if instance:IsA("LuaSourceContainer") then
			source = readSource(instance)
			unsaved = source ~= (instance :: any).Source
			table.insert(parts, source)
		end

		if instance:IsA("BaseScript") then
			table.insert(parts, tostring(if bootstrap and path == "" then false else instance.Disabled))
		end

		local attributes: { string } = {}

		for key, value in instance:GetAttributes() do
			if path ~= "" or not Helpers.rootMetadata[key] then
				table.insert(attributes, key .. "=" .. typeof(value) .. ":" .. tostring(value))
			end
		end

		table.sort(attributes)

		for _, attribute in attributes do
			table.insert(parts, attribute)
		end

		local tags = instance:GetTags()
		table.sort(tags)

		for _, tag in tags do
			table.insert(parts, "tag=" .. tag)
		end

		nodes[path] =
			{ instance = instance, signature = table.concat(parts, "\0"), source = source, unsaved = unsaved }

		for _, child in instance:GetChildren() do
			walk(child, path .. "/" .. child.Name)
		end
	end

	walk(root, "")
	return nodes
end

function Helpers.fingerprint(nodes: Context.Nodes): string
	local keys: { string } = {}

	for key in nodes do
		table.insert(keys, key)
	end

	table.sort(keys)
	local parts: { string } = {}

	for _, key in keys do
		table.insert(parts, key .. "\1" .. nodes[key].signature)
	end

	return table.concat(parts, "\2")
end

function Helpers.digest(source: string): string
	local bytes = Encoding:ComputeStringHash(source, Enum.HashAlgorithm.Sha256)
	local hex = string.gsub(bytes, ".", function(byte)
		return string.format("%02x", string.byte(byte))
	end)

	return "sha256-v1:" .. hex
end

Helpers.injectionMessage =
	"Enable Script Injection for Prometheus FX in Plugins → Manage Plugins to install or update the game script."

function Helpers.injectionDenied(problem: any): boolean
	local message = string.lower(tostring(problem))

	return string.find(message, "permission", 1, true) ~= nil
		or string.find(message, "capability", 1, true) ~= nil
		or string.find(message, "security", 1, true) ~= nil
		or string.find(message, "denied", 1, true) ~= nil
		or string.find(message, "inject", 1, true) ~= nil
end

return Helpers
