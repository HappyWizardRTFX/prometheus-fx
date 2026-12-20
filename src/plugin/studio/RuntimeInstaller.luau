--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local ActionHistory = require(script.Parent.ActionHistory)
local History = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local Editors = game:GetService("ScriptEditorService")
local Encoding = game:GetService("EncodingService")
local Code = require(script.Parent.SpawnCode)
local Identity = require(script.Parent.Parent.Shared.ProductIdentity).runtime
local Installer = {}
local version, packageName = Identity.version, Identity.package
local manifestKey = Identity.manifest
local forwardSource = '--!strict\nreturn require(script.Parent:WaitForChild("PFX"))\n'
local metadataKeys = {
	Identity.owner,
	Identity.versionKey,
	Identity.manifest,
	Identity.legacyOwner,
	Identity.legacyVersion,
	Identity.legacyManifest,
}
local rootMetadata: { [string]: boolean } = {}
for _, key in metadataKeys do
	rootMetadata[key] = true
end
type Node = { instance: Instance, signature: string, source: string, unsaved: boolean }
type Nodes = { [string]: Node }
type Original = {
	instance: Instance?,
	parent: Instance,
	name: string,
	detached: boolean,
	fingerprint: string,
	stamp: string,
}
export type Options = {
	bundle: ModuleScript,
	destination: Instance?,
	bootstrapParent: Instance?,
	starterPlayer: Instance?,
	before: (() -> boolean)?,
	changed: (() -> ())?,
	source: ((LuaSourceContainer) -> string)?,
	documentChanges: RBXScriptSignal?,
	stage: ((string) -> ())?,
}
local function named(parent: Instance, name: string): Instance?
	local result: Instance? = nil
	for _, child in parent:GetChildren() do
		if child.Name == name then
			assert(not result, "Duplicate objects named " .. name .. ".")
			result = child
		end
	end
	return result
end
local function retainInRecovery(instance: Instance, folder: Folder?): Folder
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
local function ownedBy(instance: Instance): boolean
	return instance:GetAttribute(Identity.owner) ~= nil or instance:GetAttribute(Identity.legacyOwner) ~= nil
end
-- With two or more children named `name`, the one that blocks setup: the
-- first that PFX did not make, else the second.
local function duplicateOf(parent: Instance, name: string): Instance?
	local found: { Instance } = {}
	for _, child in parent:GetChildren() do
		if child.Name == name then
			table.insert(found, child)
		end
	end
	if #found < 2 then
		return nil
	end
	for _, child in found do
		if not ownedBy(child) then
			return child
		end
	end
	return found[2]
end
local function owned(instance: Instance?): boolean
	return instance ~= nil
		and instance:GetAttribute(Identity.owner) == packageName
		and type(instance:GetAttribute(Identity.versionKey)) == "number"
		and instance:GetAttribute(Identity.legacyOwner) == nil
		and instance:GetAttribute(Identity.legacyVersion) == nil
		and instance:GetAttribute(Identity.legacyManifest) == nil
end
local function legacyOwned(instance: Instance?): boolean
	return instance ~= nil
		and instance:GetAttribute(Identity.legacyOwner) == Identity.legacyPackage
		and type(instance:GetAttribute(Identity.legacyVersion)) == "number"
		and instance:GetAttribute(Identity.owner) == nil
		and instance:GetAttribute(Identity.versionKey) == nil
		and instance:GetAttribute(Identity.manifest) == nil
end
function Installer.isCompatibilityAlias(instance: Instance): boolean
	return instance:IsA("ModuleScript")
		and owned(instance)
		and instance:GetAttribute("PFXRuntimeCompatibility") == true
end
function Installer.isLegacyBootstrap(instance: Instance): boolean
	return instance:IsA("LocalScript") and legacyOwned(instance)
end
local function legacySlot(parent: Instance, name: string): Instance?
	local candidate: Instance? = nil
	for _, child in parent:GetChildren() do
		if child.Name == name and (legacyOwned(child) or owned(child)) then
			assert(not candidate, "Duplicate managed runtime: " .. name)
			candidate = child
		end
	end
	return candidate
end
local function installedVersion(instance: Instance): number
	return instance:GetAttribute(
			if owned(instance) then Identity.versionKey else Identity.legacyVersion
		) :: number
end
local function stamp(instance: Instance?): string
	if not instance then
		return "absent"
	end
	local parts: { string } = {}
	for _, key in metadataKeys do
		local value = instance:GetAttribute(key)
		table.insert(parts, key .. "=" .. typeof(value) .. ":" .. tostring(value))
	end
	return table.concat(parts, "\0")
end
local function readNodes(
	root: Instance,
	readSource: (LuaSourceContainer) -> string,
	bootstrap: boolean?
): Nodes
	local nodes: Nodes = {}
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
			if path ~= "" or not rootMetadata[key] then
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
local function fingerprint(nodes: Nodes): string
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
local function digest(source: string): string
	local bytes = Encoding:ComputeStringHash(source, Enum.HashAlgorithm.Sha256)
	local hex = string.gsub(bytes, ".", function(byte)
		return string.format("%02x", string.byte(byte))
	end)
	return "sha256-v1:" .. hex
end
local function pristine(instance: Instance?, actual: string, expected: string): boolean
	return actual == expected
		or (
			instance ~= nil
			and instance:GetAttribute(
					if legacyOwned(instance) then Identity.legacyManifest else manifestKey
				)
				== digest(actual)
		)
end
local function diff(actual: Nodes, expected: Nodes, prefix: string): string
	local keys: { [string]: boolean } = {}
	for key in actual do
		keys[key] = true
	end
	for key in expected do
		keys[key] = true
	end
	local ordered: { string } = {}
	for key in keys do
		table.insert(ordered, key)
	end
	table.sort(ordered)
	local lines: { string } = {}
	for _, key in ordered do
		local a, b = actual[key], expected[key]
		if a and b and a.signature == b.signature then
			continue
		end
		table.insert(lines, "--- installed/" .. prefix .. key .. "\n+++ bundled/" .. prefix .. key)
		if not a then
			table.insert(lines, "+ Missing member")
		elseif not b then
			table.insert(lines, "- Extra member [" .. a.instance.ClassName .. "]")
		elseif a.source == b.source then
			table.insert(lines, "- Class, properties, attributes or tags differ")
		else
			local old, new = string.split(a.source, "\n"), string.split(b.source, "\n")
			local first, last = 1, 0
			while first <= math.min(#old, #new) and old[first] == new[first] do
				first += 1
			end
			while last < math.min(#old, #new) - first + 1 and old[#old - last] == new[#new - last] do
				last += 1
			end
			table.insert(lines, "@@ line " .. first .. " @@")
			for i = first, #old - last do
				table.insert(lines, "- " .. old[i])
			end
			for i = first, #new - last do
				table.insert(lines, "+ " .. new[i])
			end
		end
	end
	return table.concat(lines, "\n")
end
local injectionMessage =
	"Enable Script Injection for Prometheus FX in Plugins → Manage Plugins to install or update the game script."
local function injectionDenied(problem: any): boolean
	local message = string.lower(tostring(problem))
	return string.find(message, "permission", 1, true) ~= nil
		or string.find(message, "capability", 1, true) ~= nil
		or string.find(message, "security", 1, true) ~= nil
		or string.find(message, "denied", 1, true) ~= nil
		or string.find(message, "inject", 1, true) ~= nil
end
function Installer.new(options: Options)
	local destination = options.destination or game:GetService("ReplicatedStorage")
	local starterPlayer = if options.bootstrapParent
		then nil
		else (options.starterPlayer or game:GetService("StarterPlayer"))
	local function currentBootstrap(): Instance?
		return options.bootstrapParent
			or (if starterPlayer then starterPlayer:FindFirstChild("StarterPlayerScripts") else nil)
	end
	local observedBootstrap: Instance? = nil
	local readSource = options.source
		or function(instance: LuaSourceContainer): string
			return Editors:GetEditorSource(instance)
		end
	local controller = {
		state = "Missing",
		message = "",
		review = false,
		diff = "",
		dirty = true,
		closed = false,
		confirmUntil = 0,
		-- The object that blocks setup in the Conflict state (shown/selected by the panel).
		conflict = nil :: Instance?,
	}
	local connections: { RBXScriptConnection } = {}
	local watched: { RBXScriptConnection } = {}
	local root: Instance? = nil
	local bootstrap: Instance? = nil
	local legacyRoot: Instance? = nil
	local legacyBoot: Instance? = nil
	local expected: Nodes = {}
	local expectedBoot: Nodes = {}
	local expectedCompat: Nodes = {}
	local bundleReady = false
	local expectedFingerprint, expectedBootFingerprint = "", ""
	local expectedHash, expectedBootHash = "", ""
	local expectedCompatFingerprint, expectedCompatHash = "", ""
	local signature = ""
	local unsaved = false
	local reviewRequired = false
	local pending: string? = nil
	local pendingChanged = false
	local deniedInstallState: string? = nil
	local function changed()
		if controller.closed then
			return
		end
		controller.dirty = true
		if options.changed then
			options.changed()
		end
	end
	local function wire(nodes: Nodes)
		for _, node in nodes do
			table.insert(watched, node.instance.Changed:Connect(changed))
			table.insert(watched, node.instance.AttributeChanged:Connect(changed))
			table.insert(watched, node.instance.ChildAdded:Connect(changed))
			table.insert(watched, node.instance.ChildRemoved:Connect(changed))
		end
	end
	local function prepareBundle()
		if not bundleReady then
			local bundledBoot =
				assert(options.bundle:FindFirstChild("AutoPlay"), "Bundled bootstrap is missing.")
			expected, expectedBoot =
				readNodes(options.bundle, readSource), readNodes(bundledBoot, readSource, true)
			expectedCompat = {
				[""] = {
					instance = options.bundle,
					source = forwardSource,
					unsaved = false,
					signature = "ModuleScript\0" .. forwardSource .. "\0PFXRuntimeCompatibility=boolean:true",
				},
			}
			expectedFingerprint, expectedBootFingerprint = fingerprint(expected), fingerprint(expectedBoot)
			expectedCompatFingerprint = fingerprint(expectedCompat)
			expectedHash, expectedBootHash, expectedCompatHash =
				digest(expectedFingerprint),
				digest(expectedBootFingerprint),
				digest(expectedCompatFingerprint)
			bundleReady = true
		end
	end
	local function refresh(force: boolean?): string
		local bootstrapParent = currentBootstrap()
		if observedBootstrap ~= bootstrapParent then
			observedBootstrap, controller.dirty = bootstrapParent, true
		end
		if not controller.dirty and not force then
			return controller.state
		end
		controller.dirty = false
		for _, connection in watched do
			connection:Disconnect()
		end
		table.clear(watched)
		if bootstrapParent then
			table.insert(watched, bootstrapParent.ChildAdded:Connect(changed))
			table.insert(watched, bootstrapParent.ChildRemoved:Connect(changed))
		end
		local current: Nodes, currentBoot: Nodes = {}, {}
		local currentLegacy: Nodes, currentLegacyBoot: Nodes = {}, {}
		local ok, message = pcall(function(): string
			reviewRequired = false
			controller.conflict = nil
			-- A second object with a player-script name blocks setup: name it
			-- (prefer the one PFX did not make) instead of a generic failure.
			local slots: { { parent: Instance, name: string } } =
				{ { parent = destination, name = Identity.name } }
			if bootstrapParent then
				table.insert(slots, { parent = bootstrapParent, name = Identity.bootstrap })
			end
			for _, slot in slots do
				local extra = duplicateOf(slot.parent, slot.name)
				if extra then
					controller.state, controller.conflict = "Conflict", extra
					controller.message = extra:GetFullName()
						.. " ("
						.. extra.ClassName
						.. ") has the same name as the PFX game script. Rename or remove it, then reopen this panel."
					return ""
				end
			end
			root = named(destination, Identity.name)
			bootstrap = if bootstrapParent then named(bootstrapParent, Identity.bootstrap) else nil
			legacyRoot = legacySlot(destination, Identity.legacyName)
			legacyBoot = if bootstrapParent
				then legacySlot(bootstrapParent, Identity.legacyBootstrap)
				else nil
			if not root and not bootstrap and not legacyRoot and not legacyBoot then
				controller.review, controller.confirmUntil, controller.diff = false, 0, ""
				signature, unsaved = "", false
				controller.state = "Missing"
				return ""
			end
			prepareBundle()
			if root then
				current = readNodes(root, readSource)
			end
			if bootstrap then
				currentBoot = readNodes(bootstrap, readSource)
			end
			if legacyRoot then
				currentLegacy = readNodes(legacyRoot, readSource)
			end
			if legacyBoot then
				currentLegacyBoot = readNodes(legacyBoot, readSource)
			end
			local actual, bootActual = fingerprint(current), fingerprint(currentBoot)
			local legacyActual, legacyBootActual = fingerprint(currentLegacy), fingerprint(currentLegacyBoot)
			controller.diff = diff(current, expected, Identity.name)
				.. "\n"
				.. diff(currentBoot, expectedBoot, Identity.bootstrap)
				.. "\n"
				.. (if legacyRoot then diff(currentLegacy, expectedCompat, Identity.legacyName) else "")
				.. "\n"
				.. diff(currentLegacyBoot, {}, Identity.legacyBootstrap)
			unsaved = false
			for _, nodes in { current, currentBoot, currentLegacy, currentLegacyBoot } do
				wire(nodes)
				for _, node in nodes do
					unsaved = unsaved or node.unsaved
				end
			end
			local nextSignature = table.concat({
				actual,
				bootActual,
				legacyActual,
				legacyBootActual,
				expectedFingerprint,
				expectedBootFingerprint,
				expectedCompatFingerprint,
				stamp(root),
				stamp(bootstrap),
				stamp(legacyRoot),
				stamp(legacyBoot),
			}, "\3")
			if signature ~= nextSignature then
				controller.review, controller.confirmUntil = false, 0
			end
			signature = nextSignature
			local blocking: Instance? = if root and (not owned(root) or not root:IsA("ModuleScript"))
				then root
				elseif bootstrap and (not owned(bootstrap) or not bootstrap:IsA("LocalScript")) then bootstrap
				elseif
					legacyRoot
					and (
						not legacyRoot:IsA("ModuleScript")
						or not (legacyOwned(legacyRoot) or Installer.isCompatibilityAlias(legacyRoot))
					)
				then legacyRoot
				elseif legacyBoot and not Installer.isLegacyBootstrap(legacyBoot) then legacyBoot
				else nil
			if blocking then
				-- Name the exact object and what to do; nothing is changed here.
				controller.state = "Conflict"
				controller.conflict = blocking
				controller.message = blocking:GetFullName()
					.. " ("
					.. blocking.ClassName
					.. ") was not made by PFX but uses the game script's name. Rename or remove it, then reopen this panel."
				return ""
			end
			local installedNodes: { Instance? } = { root, bootstrap, legacyRoot, legacyBoot }
			for _, instance in installedNodes do
				if instance then
					local installed = installedVersion(instance)
					if installed ~= installed or math.abs(installed) == math.huge then
						controller.state, controller.message =
							"Conflict", "Runtime version metadata is invalid; original preserved."
						return ""
					end
					if installed > (if legacyOwned(instance) then 2 else version) then
						controller.state, controller.message =
							"Newer", "A newer runtime is installed; no downgrade is available."
						return ""
					end
				end
			end
			reviewRequired = (root ~= nil and not pristine(root, actual, expectedFingerprint))
				or (bootstrap ~= nil and not pristine(bootstrap, bootActual, expectedBootFingerprint))
				or (legacyRoot ~= nil and not pristine(legacyRoot, legacyActual, expectedCompatFingerprint))
				or (legacyBoot ~= nil and not pristine(legacyBoot, legacyBootActual, ""))
			if
				(legacyRoot and legacyOwned(legacyRoot))
				or legacyBoot
				or (root and installedVersion(root) ~= version)
				or (bootstrap and installedVersion(bootstrap) ~= version)
				or (legacyRoot and installedVersion(legacyRoot) ~= version)
			then
				controller.state = "Outdated"
				return ""
			end
			if not root or not bootstrap then
				controller.state = "Incomplete"
				return ""
			end
			controller.state = if not unsaved
					and actual == expectedFingerprint
					and bootActual == expectedBootFingerprint
					and (not legacyRoot or legacyActual == expectedCompatFingerprint)
				then "Current"
				else "Modified"
			reviewRequired = controller.state == "Modified"
			return ""
		end)
		if not ok and injectionDenied(message) then
			controller.state, controller.message = "Permission", injectionMessage
		elseif not ok then
			controller.state, controller.message =
				"Conflict",
				"PFX could not check its game script in this place; nothing was changed. " .. ErrorText.clean(
					message
				)
		end
		return controller.state
	end

	function controller:status(force: boolean?): string
		return refresh(force)
	end
	function controller:displayStatus(): string
		local state = self:status()
		if state == deniedInstallState then
			return "Permission"
		end
		deniedInstallState = nil
		return state
	end
	function controller:previewWritable(force: boolean?): (boolean, string?)
		if controller.closed or pending or RunService:IsRunning() or History:IsRecordingInProgress() then
			return false, "Finish the current Studio edit before changing preview mutes."
		end
		local state = refresh(force)
		if state == "Missing" or state == "Current" then
			return true, nil
		end
		return false,
			if state == "Permission"
				then injectionMessage
				else "Open In game and update the PFX game script before using this preview."
	end
	function controller:card()
		local state = self:displayStatus()
		local found: number? = nil
		for _, node in { root, bootstrap, legacyRoot, legacyBoot } do
			if node and (owned(node) or legacyOwned(node)) then
				local value = installedVersion(node)
				if value == value and value < math.huge then
					found = math.max(found or value, value)
				end
			end
		end
		return require(script.Parent.RuntimeCardStatus).get(state, found, version)
	end
	function controller:label(): (string, string)
		local state = self:displayStatus()
		if pending then
			return "history finish pending", "Finish"
		end
		if RunService:IsRunning() then
			return state, "Edit mode only"
		end
		local text = ({
			Missing = "not installed",
			Incomplete = "incomplete",
			Current = "v" .. tostring(version) .. " installed",
			Outdated = "update available",
			Modified = "modified",
			Newer = "newer version",
			Conflict = "name or inspection conflict",
			Permission = "Script Injection required",
		})[state]
		local button = ({
			Missing = "Add script",
			Incomplete = "Repair",
			Current = "Up to date",
			Outdated = "Update",
			Modified = "Review",
			Newer = "Read-only",
			Conflict = "Show the object",
			Permission = "Try again",
		})[state]
		if reviewRequired and not controller.review then
			button = "Review"
		end
		if reviewRequired and controller.review then
			button = if os.clock() <= controller.confirmUntil then "Confirm Replace" else "Replace"
		end
		return text or state, button or "Inspect"
	end
	function controller:code(target: Instance?): string
		return if controller.review
			then "-- Review runtime replacement. Save or revert unsaved script drafts before replacing.\n"
				.. controller.diff
			else Code.forTarget(target)
	end
	function controller:gameCode(target: Instance?): string
		return Code.forTarget(target)
	end
	function controller:finish(): boolean
		if not pending then
			return true
		end
		local ok, message = pcall(function()
			ActionHistory.finishRecording(
				pending :: string,
				Enum.FinishRecordingOperation.Commit,
				nil,
				pendingChanged
			)
		end)
		if ok then
			pending, pendingChanged = nil, false
			changed()
		else
			controller.message = "Finishing runtime installation history: " .. ErrorText.clean(message)
		end
		return ok
	end
	function controller:install(automatic: boolean?): boolean
		if RunService:IsRunning() then
			controller.message = "Install the runtime in Edit mode."
			return false
		end
		if pending then
			return controller:finish()
		end
		local state = refresh(true)
		if unsaved then
			controller.message = "Save or revert open runtime script drafts before replacing the package."
			return false
		end
		if state == "Current" then
			if automatic then
				return false
			end
			return true
		end
		if state == "Conflict" or state == "Newer" or state == "Permission" then
			return false
		end
		if automatic and (state ~= "Missing" or state == deniedInstallState) then
			return false
		end
		if reviewRequired and (not controller.review or os.clock() > controller.confirmUntil) then
			controller.message = "Review the diff and confirm Replace before changing a modified runtime."
			return false
		end
		local bootstrapParent = currentBootstrap()
		if not bootstrapParent then
			controller.message = "StarterPlayerScripts is still loading. Try again."
			return false
		end
		deniedInstallState = nil
		local prepared, preparationProblem = pcall(function()
			prepareBundle()
			return true
		end)
		if not prepared then
			if injectionDenied(preparationProblem) then
				deniedInstallState = state
				controller.message = injectionMessage
			else
				controller.message = "Could not read the bundled game script. "
					.. ErrorText.clean(preparationProblem)
			end
			changed()
			return false
		end
		local pinnedRoot, pinnedBoot, pinnedLegacy, pinnedLegacyBoot, pinnedSignature =
			root, bootstrap, legacyRoot, legacyBoot, signature
		local function unchanged(): boolean
			return refresh(true) == state
				and currentBootstrap() == bootstrapParent
				and observedBootstrap == bootstrapParent
				and root == pinnedRoot
				and bootstrap == pinnedBoot
				and legacyRoot == pinnedLegacy
				and legacyBoot == pinnedLegacyBoot
				and signature == pinnedSignature
				and not unsaved
				and (not reviewRequired or (controller.review and os.clock() <= controller.confirmUntil))
		end
		if options.before and not options.before() then
			return false
		end
		if not unchanged() then
			if not automatic and controller.state == "Current" and not unsaved then
				controller.review = false
				controller.message = "The PFX game script is already installed and verified."
				changed()
				return true
			end
			controller.message =
				"Runtime changed while finishing the edit; inspect the current package before retrying."
			return false
		end
		local fresh: ModuleScript? = nil
		local boot: LocalScript? = nil
		local compatibility: ModuleScript? = nil
		local committed = false
		local originals: { Original } = {
			{
				instance = pinnedRoot,
				parent = destination,
				name = Identity.name,
				detached = false,
				fingerprint = "",
				stamp = "",
			},
			{
				instance = pinnedBoot,
				parent = bootstrapParent,
				name = Identity.bootstrap,
				detached = false,
				fingerprint = "",
				stamp = "",
			},
			{
				instance = pinnedLegacy,
				parent = destination,
				name = Identity.legacyName,
				detached = false,
				fingerprint = "",
				stamp = "",
			},
			{
				instance = pinnedLegacyBoot,
				parent = bootstrapParent,
				name = Identity.legacyBootstrap,
				detached = false,
				fingerprint = "",
				stamp = "",
			},
		}
		local function verifyOriginal(slot: Original)
			local instance = slot.instance
			if not instance then
				return
			end
			assert(
				instance.Parent == (if slot.detached then nil else slot.parent)
					and instance.Name == slot.name
					and stamp(instance) == slot.stamp
					and fingerprint(readNodes(instance, readSource)) == slot.fingerprint,
				"An original runtime object changed during installation; original preserved."
			)
		end
		local function verifyNode(
			instance: Instance,
			parent: Instance,
			name: string,
			nodes: Nodes,
			hash: string
		)
			assert(
				instance.Parent == parent and instance.Name == name and named(parent, name) == instance,
				"Runtime placement changed during installation."
			)
			assert(
				owned(instance)
					and instance:GetAttribute(Identity.versionKey) == version
					and instance:GetAttribute(manifestKey) == hash,
				"Runtime ownership, version or digest changed."
			)
			assert(
				fingerprint(readNodes(instance, readSource)) == fingerprint(nodes),
				"Runtime source readback differs."
			)
		end
		local ok, message = pcall(function()
			for _, slot in originals do
				if slot.instance then
					slot.fingerprint = fingerprint(readNodes(slot.instance, readSource))
					slot.stamp = stamp(slot.instance)
				end
			end
			fresh = options.bundle:Clone()
			local bundled = assert(options.bundle:FindFirstChild("AutoPlay"), "Bundled bootstrap is missing.")
			assert(bundled:IsA("LocalScript"), "Bundled bootstrap is not a LocalScript.")
			boot = bundled:Clone()
			local package = assert(fresh, "Bundled runtime is not Archivable.")
			local startup = assert(boot, "Bundled bootstrap is not Archivable.")
			local forward: ModuleScript? = nil
			if pinnedLegacy then
				local alias = Instance.new("ModuleScript")
				compatibility, forward = alias, alias
				alias.Name, alias.Source = Identity.legacyName, forwardSource
				alias:SetAttribute("PFXRuntimeCompatibility", true)
				alias:SetAttribute(Identity.owner, packageName)
				alias:SetAttribute(Identity.versionKey, version)
				alias:SetAttribute(manifestKey, expectedCompatHash)
			end
			package.Name, startup.Name = Identity.name, Identity.bootstrap
			startup.Disabled = false
			for _, instance in { package :: Instance, startup :: Instance } do
				instance:SetAttribute(Identity.owner, packageName)
				instance:SetAttribute(Identity.versionKey, version)
			end
			package:SetAttribute(manifestKey, expectedHash)
			startup:SetAttribute(manifestKey, expectedBootHash)
			if options.stage then
				options.stage("prepared")
			end
			assert(unchanged(), "Runtime changed during preparation; original preserved.")
			pending = History:TryBeginRecording(
				if automatic then "PrometheusFX.AutoAddGameScript" else "PrometheusFX.InstallRuntime",
				if automatic then "Add PFX game script" else "PFX: Install game script"
			)
			assert(pending, "Another history recording is active.")
			assert(unchanged(), "Runtime changed while history began; original preserved.")
			for i = 1, 2 do
				local slot = originals[i]
				verifyOriginal(slot)
				if slot.instance then
					slot.instance.Parent = nil
					slot.detached = true
				end
			end
			package.Parent = destination
			if options.stage then
				options.stage("runtime parented")
			end
			assert(currentBootstrap() == bootstrapParent, "StarterPlayerScripts changed during installation.")
			startup.Parent = bootstrapParent
			if options.stage then
				options.stage("bootstrap parented")
			end
			assert(currentBootstrap() == bootstrapParent, "StarterPlayerScripts changed during installation.")
			verifyNode(package, destination, Identity.name, expected, expectedHash)
			verifyNode(startup, bootstrapParent, Identity.bootstrap, expectedBoot, expectedBootHash)
			assert(not startup.Disabled, "Installed bootstrap is disabled.")
			-- The legacy bootstrap/package remain intact until both replacement
			-- nodes have passed readback. Recheck detached originals too.
			for _, slot in originals do
				verifyOriginal(slot)
			end
			assert(
				legacySlot(destination, Identity.legacyName) == pinnedLegacy
					and legacySlot(bootstrapParent, Identity.legacyBootstrap) == pinnedLegacyBoot,
				"Legacy runtime identity changed before compatibility installation."
			)
			for i = 3, 4 do
				local slot = originals[i]
				if slot.instance then
					slot.instance.Parent = nil
					slot.detached = true
				end
			end
			if forward then
				forward.Parent = destination
				if options.stage then
					options.stage("compatibility parented")
				end
				verifyNode(forward, destination, Identity.legacyName, expectedCompat, expectedCompatHash)
			end
			verifyNode(package, destination, Identity.name, expected, expectedHash)
			verifyNode(startup, bootstrapParent, Identity.bootstrap, expectedBoot, expectedBootHash)
			assert(
				not legacySlot(bootstrapParent, Identity.legacyBootstrap),
				"A legacy bootstrap appeared during installation."
			)
			for _, slot in originals do
				verifyOriginal(slot)
			end
			committed = true
			pendingChanged = true
			assert(controller:finish(), controller.message)
		end)
		if not ok then
			local recovered = false
			if not committed then
				local recovery: Folder? = nil
				local function stash(instance: Instance)
					recovery = retainInRecovery(instance, recovery)
					recovered = true
				end
				local function discard(
					instance: Instance?,
					parent: Instance,
					name: string,
					nodes: Nodes,
					hash: string
				)
					if not instance then
						return
					end
					if instance.Parent and (instance.Parent ~= parent or instance.Name ~= name) then
						recovered = true
						return
					end
					local readable, same = pcall(function()
						return fingerprint(readNodes(instance, readSource)) == fingerprint(nodes)
							and owned(instance)
							and instance:GetAttribute(Identity.versionKey) == version
							and instance:GetAttribute(manifestKey) == hash
					end)
					if readable and same then
						instance:Destroy()
					else
						stash(instance)
					end
				end
				local function restore(slot: Original)
					local instance = slot.instance
					if not instance or instance.Parent then
						return
					end
					local readable, occupant = pcall(named, slot.parent, slot.name)
					if readable and not occupant then
						instance.Parent = slot.parent
					else
						stash(instance)
					end
				end
				discard(fresh, destination, Identity.name, expected, expectedHash)
				discard(boot, bootstrapParent, Identity.bootstrap, expectedBoot, expectedBootHash)
				discard(compatibility, destination, Identity.legacyName, expectedCompat, expectedCompatHash)
				for _, slot in originals do
					restore(slot)
				end
				controller:finish()
			end
			local permission = injectionDenied(message)
			if permission then
				deniedInstallState = state
			end
			controller.message = (
				if permission
					then "Studio blocked script insertion. Allow Script Injection for Prometheus FX in Plugin Management, then retry. "
					else "Runtime installation failed: "
			) .. ErrorText.clean(message)
			if recovered then
				controller.message ..= " External edits or originals were preserved; inspect ServerStorage for PFX_RuntimeRecovery folders and resolve the conflict."
			end
			changed()
			return false
		end
		controller.review = false
		controller.message = "PFX game script installed and verified."
		changed()
		refresh(true)
		return controller.state == "Current"
	end

	function controller:activate(): boolean
		refresh(true)
		if unsaved then
			return controller:install()
		end
		if reviewRequired then
			if not controller.review then
				controller.review = true
				controller.message = "Review the runtime changes, then choose Replace."
				if options.changed then
					options.changed()
				end
				return false
			end
			if os.clock() > controller.confirmUntil then
				controller.confirmUntil = os.clock() + 3
				controller.message = "Confirm Replace within 3 seconds after reviewing the diff."
				if options.changed then
					options.changed()
				end
				return false
			end
		end
		return controller:install()
	end
	function controller:canRemove(): boolean
		local state = refresh()
		return not RunService:IsRunning()
			and not pending
			and not unsaved
			and not reviewRequired
			and (state == "Current" or state == "Outdated" or state == "Incomplete")
	end
	function controller:remove(automatic: boolean?): boolean
		refresh(true)
		if (automatic and controller.state ~= "Current") or not controller:canRemove() then
			return false
		end
		local before = signature
		local bootstrapParent = currentBootstrap()
		local slots: { Original } = {}
		local function capture(instance: Instance?, parent: Instance?, name: string)
			if not parent then
				return
			end
			table.insert(slots, {
				instance = instance,
				parent = parent,
				name = name,
				detached = false,
				fingerprint = "",
				stamp = stamp(instance),
			})
		end
		capture(root, destination, Identity.name)
		capture(bootstrap, bootstrapParent, Identity.bootstrap)
		capture(legacyRoot, destination, Identity.legacyName)
		capture(legacyBoot, bootstrapParent, Identity.legacyBootstrap)
		local conflict = "The game script changed during removal."
		local function verifyPlacements()
			for _, slot in slots do
				local instance = slot.instance
				local absentLegacy = not instance
					and (slot.name == Identity.legacyName or slot.name == Identity.legacyBootstrap)
				local occupant = if absentLegacy
					then legacySlot(slot.parent, slot.name)
					else named(slot.parent, slot.name)
				assert(occupant == (if slot.detached then nil else instance), conflict)
				if instance then
					assert(
						instance.Name == slot.name
							and instance.Parent == (if slot.detached then nil else slot.parent)
							and (owned(instance) or legacyOwned(instance))
							and stamp(instance) == slot.stamp,
						conflict
					)
				end
			end
		end
		if options.before and not options.before() then
			return false
		end
		local ok, problem = pcall(function()
			refresh(true)
			assert(before == signature and controller:canRemove(), conflict)
			verifyPlacements()
			for _, slot in slots do
				if slot.instance then
					slot.fingerprint = fingerprint(readNodes(slot.instance, readSource))
				end
			end
			verifyPlacements()
			pending = History:TryBeginRecording(
				if automatic then "PrometheusFX.AutoRemoveGameScript" else "PrometheusFX.RemoveGameScript",
				if automatic then "Remove PFX game script" else "PFX: Remove game script"
			)
			assert(pending, "Another edit is in progress.")
			if options.stage then
				options.stage("removal began")
			end
			for _, slot in slots do
				local instance = slot.instance
				if instance then
					-- An editor source read can run a callback before returning.
					assert(fingerprint(readNodes(instance, readSource)) == slot.fingerprint, conflict)
					verifyPlacements()
					slot.detached = true
					instance.Parent = nil
					if options.stage then
						options.stage("removed " .. slot.name)
					end
					verifyPlacements()
				end
			end
			for _, slot in slots do
				if slot.instance then
					assert(fingerprint(readNodes(slot.instance, readSource)) == slot.fingerprint, conflict)
				end
			end
			verifyPlacements()
		end)
		if not ok then
			local recovery: Folder? = nil
			for index = #slots, 1, -1 do
				local slot = slots[index]
				local instance = slot.instance
				if slot.detached and instance and instance.Parent == nil then
					local readable, occupant = pcall(named, slot.parent, instance.Name)
					if readable and not occupant then
						instance.Parent = slot.parent
					else
						recovery = retainInRecovery(instance, recovery)
					end
				end
			end
			if pending then
				-- Commit the recorder after restoring our writes. The native
				-- recording can also contain an independent author's edits.
				controller:finish()
			end
			controller.message = "Could not remove the game script. " .. ErrorText.clean(problem)
			if recovery then
				controller.message ..= " An original is preserved in ServerStorage/" .. recovery.Name .. "."
			end
			changed()
			return false
		end
		pendingChanged = true
		if not controller:finish() then
			return false
		end
		refresh(true)
		controller.message = "Game script removed. Undo restores it."
		return true
	end
	function controller:close(unloading: boolean?): boolean
		local ok, finished = pcall(controller.finish, controller)
		if not (ok and finished) and not unloading then
			return false
		end
		controller.closed = true
		for _, c in connections do
			c:Disconnect()
		end
		for _, c in watched do
			c:Disconnect()
		end
		table.clear(connections)
		table.clear(watched)
		return ok and finished == true
	end
	function controller:connectedCount(): number
		local count = 0
		for _, list in { connections, watched } do
			for _, c in list do
				if c.Connected then
					count += 1
				end
			end
		end
		return count
	end
	for _, parent in { destination, starterPlayer } do
		table.insert(connections, parent.ChildAdded:Connect(changed))
		table.insert(connections, parent.ChildRemoved:Connect(changed))
	end
	table.insert(connections, History.OnUndo:Connect(changed))
	table.insert(connections, History.OnRedo:Connect(changed))
	table.insert(
		connections,
		(options.documentChanges or Editors.TextDocumentDidChange):Connect(function(document: ScriptDocument)
			-- Command Bar documents have no backing script, despite the API dump's
			-- nonoptional GetScript signature. Closed documents may also reject reads.
			local ok, source = pcall(function(): LuaSourceContainer?
				return document:GetScript()
			end)
			if
				ok
				and source
				and (
					(root and (source == root or source:IsDescendantOf(root)))
					or (bootstrap and (source == bootstrap or source:IsDescendantOf(bootstrap)))
					or (legacyRoot and (source == legacyRoot or source:IsDescendantOf(legacyRoot)))
					or (legacyBoot and (source == legacyBoot or source:IsDescendantOf(legacyBoot)))
				)
			then
				local updated, issue = pcall(changed :: () -> any)
				if not updated then
					warn("PFX could not update the game script review: " .. ErrorText.clean(issue))
				end
			end
		end)
	)
	return controller
end
return Installer
