--!strict
-- Adds or updates the Game Script.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local ActionHistory = require(script.Parent.Parent.ActionHistory)
local History = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local Identity = require(script.Parent.Parent.Parent.Shared.ProductIdentity).runtime
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Installing = {}

-- The new objects, kept together so that a failed installation can remove them.
type Made = { package: ModuleScript?, startup: LocalScript?, alias: ModuleScript? }

-- Creates finish, which closes the Undo step.
function Installing.createFinish(installer: Context.Context)
	local controller = installer.controller

	function controller:finish(): boolean
		if not installer.pending then
			return true
		end

		local ok, message = pcall(function()
			ActionHistory.finishRecording(
				installer.pending :: string,
				Enum.FinishRecordingOperation.Commit,
				nil,
				installer.pendingChanged
			)
		end)

		if ok then
			installer.pending, installer.pendingChanged = nil, false
			installer.changed()
		else
			controller.message = "Finishing runtime installation history: " .. ErrorText.clean(message)
		end

		return ok
	end
end

-- What stands in the place now and has to be replaced or restored.
local function emptySlots(
	installer: Context.Context,
	pinnedRoot: Instance?,
	pinnedBoot: Instance?,
	pinnedLegacy: Instance?,
	pinnedLegacyBoot: Instance?,
	bootstrapParent: Instance
): { Context.Original }
	local destination = installer.destination

	return {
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
end

-- Stops when somebody else changed an object that is about to be replaced.
local function verifyOriginal(installer: Context.Context, slot: Context.Original)
	local instance = slot.instance
	if not instance then
		return
	end

	assert(
		instance.Parent == (if slot.detached then nil else slot.parent)
			and instance.Name == slot.name
			and Helpers.stamp(instance) == slot.stamp
			and Helpers.fingerprint(Helpers.readNodes(instance, installer.readSource)) == slot.fingerprint,
		"An original runtime object changed during installation; original preserved."
	)
end

-- Reads an installed object back and compares it with the bundle.
local function verifyNode(
	installer: Context.Context,
	instance: Instance,
	parent: Instance,
	name: string,
	nodes: Context.Nodes,
	hash: string
)
	assert(
		instance.Parent == parent and instance.Name == name and Helpers.named(parent, name) == instance,
		"Runtime placement changed during installation."
	)

	assert(
		Helpers.owned(instance)
			and instance:GetAttribute(Identity.versionKey) == Helpers.version
			and instance:GetAttribute(Helpers.manifestKey) == hash,
		"Runtime ownership, version or digest changed."
	)

	assert(
		Helpers.fingerprint(Helpers.readNodes(instance, installer.readSource)) == Helpers.fingerprint(nodes),
		"Runtime source readback differs."
	)
end

-- Copies the bundled scripts and marks them as ours.
local function makeCopies(installer: Context.Context, made: Made, withAlias: boolean)
	local options = installer.options

	made.package = options.bundle:Clone()
	local bundled = assert(options.bundle:FindFirstChild("AutoPlay"), "Bundled bootstrap is missing.")
	assert(bundled:IsA("LocalScript"), "Bundled bootstrap is not a LocalScript.")
	made.startup = bundled:Clone()

	local package = assert(made.package, "Bundled runtime is not Archivable.")
	local startup = assert(made.startup, "Bundled bootstrap is not Archivable.")

	if withAlias then
		local alias = Instance.new("ModuleScript")
		made.alias = alias
		alias.Name, alias.Source = Identity.legacyName, Helpers.forwardSource
		alias:SetAttribute("PFXRuntimeCompatibility", true)
		alias:SetAttribute(Identity.owner, Helpers.packageName)
		alias:SetAttribute(Identity.versionKey, Helpers.version)
		alias:SetAttribute(Helpers.manifestKey, installer.expectedCompatHash)
	end

	package.Name, startup.Name = Identity.name, Identity.bootstrap
	startup.Disabled = false
	for _, instance in { package :: Instance, startup :: Instance } do
		instance:SetAttribute(Identity.owner, Helpers.packageName)
		instance:SetAttribute(Identity.versionKey, Helpers.version)
	end

	package:SetAttribute(Helpers.manifestKey, installer.expectedHash)
	startup:SetAttribute(Helpers.manifestKey, installer.expectedBootHash)
end

-- Removes what was added and puts the originals back. Whatever somebody else has
-- changed meanwhile is kept in a recovery folder. Tells whether that happened.
local function undoInstall(
	installer: Context.Context,
	made: Made,
	originals: { Context.Original },
	bootstrapParent: Instance
): boolean
	local recovered = false
	local destination = installer.destination

	local recovery: Folder? = nil
	local function stash(instance: Instance)
		recovery = Helpers.retainInRecovery(instance, recovery)
		recovered = true
	end

	local function discard(
		instance: Instance?,
		parent: Instance,
		name: string,
		nodes: Context.Nodes,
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
			return Helpers.fingerprint(Helpers.readNodes(instance, installer.readSource))
					== Helpers.fingerprint(nodes)
				and Helpers.owned(instance)
				and instance:GetAttribute(Identity.versionKey) == Helpers.version
				and instance:GetAttribute(Helpers.manifestKey) == hash
		end)
		if readable and same then
			instance:Destroy()
		else
			stash(instance)
		end
	end

	local function restore(slot: Context.Original)
		local instance = slot.instance
		if not instance or instance.Parent then
			return
		end

		local readable, occupant = pcall(Helpers.named, slot.parent, slot.name)
		if readable and not occupant then
			instance.Parent = slot.parent
		else
			stash(instance)
		end
	end

	discard(made.package, destination, Identity.name, installer.expected, installer.expectedHash)
	discard(
		made.startup,
		bootstrapParent,
		Identity.bootstrap,
		installer.expectedBoot,
		installer.expectedBootHash
	)
	discard(
		made.alias,
		destination,
		Identity.legacyName,
		installer.expectedCompat,
		installer.expectedCompatHash
	)

	for _, slot in originals do
		restore(slot)
	end

	return recovered
end

-- Both scripts must stand in their places with the bundled code.
local function verifyScripts(
	installer: Context.Context,
	package: ModuleScript,
	startup: LocalScript,
	bootstrapParent: Instance
)
	local destination = installer.destination

	verifyNode(installer, package, destination, Identity.name, installer.expected, installer.expectedHash)
	verifyNode(
		installer,
		startup,
		bootstrapParent,
		Identity.bootstrap,
		installer.expectedBoot,
		installer.expectedBootHash
	)
end

-- Tells the user what went wrong and what was kept.
local function explainFailure(installer: Context.Context, message: any, state: string, recovered: boolean)
	local controller = installer.controller

	local permission = Helpers.injectionDenied(message)
	if permission then
		installer.deniedInstallState = state
	end

	controller.message = (
		if permission
			then "Studio blocked script insertion. Allow Script Injection for Prometheus FX in Plugin Management, then retry. "
			else "Runtime installation failed: "
	) .. ErrorText.clean(message)

	if recovered then
		controller.message ..= " External edits or originals were preserved; inspect ServerStorage for PFX_RuntimeRecovery folders and resolve the conflict."
	end
end

-- Creates install.
function Installing.create(installer: Context.Context)
	local options = installer.options
	local destination = installer.destination
	local currentBootstrap = installer.currentBootstrap
	local controller = installer.controller
	local changed = installer.changed
	local refresh = installer.refresh

	function controller:install(automatic: boolean?): boolean
		if RunService:IsRunning() then
			controller.message = "Install the runtime in Edit mode."
			return false
		end

		if installer.pending then
			return controller:finish()
		end

		local state = refresh(true)

		if installer.unsaved then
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

		if automatic and (state ~= "Missing" or state == installer.deniedInstallState) then
			return false
		end

		if installer.reviewRequired and (not controller.review or os.clock() > controller.confirmUntil) then
			controller.message = "Review the diff and confirm Replace before changing a modified runtime."
			return false
		end

		local bootstrapParent = currentBootstrap()
		if not bootstrapParent then
			controller.message = "StarterPlayerScripts is still loading. Try again."
			return false
		end

		installer.deniedInstallState = nil

		local prepared, preparationProblem = pcall(function()
			installer.prepareBundle()
			return true
		end)
		if not prepared then
			if Helpers.injectionDenied(preparationProblem) then
				installer.deniedInstallState = state
				controller.message = Helpers.injectionMessage
			else
				controller.message = "Could not read the bundled game script. "
					.. ErrorText.clean(preparationProblem)
			end

			changed()
			return false
		end

		local pinnedRoot, pinnedBoot, pinnedLegacy, pinnedLegacyBoot, pinnedSignature =
			installer.root,
			installer.bootstrap,
			installer.legacyRoot,
			installer.legacyBoot,
			installer.signature

		local function unchanged(): boolean
			return refresh(true) == state
				and currentBootstrap() == bootstrapParent
				and installer.observedBootstrap == bootstrapParent
				and installer.root == pinnedRoot
				and installer.bootstrap == pinnedBoot
				and installer.legacyRoot == pinnedLegacy
				and installer.legacyBoot == pinnedLegacyBoot
				and installer.signature == pinnedSignature
				and not installer.unsaved
				and (
					not installer.reviewRequired
					or (controller.review and os.clock() <= controller.confirmUntil)
				)
		end

		if options.before and not options.before() then
			return false
		end

		if not unchanged() then
			if not automatic and controller.state == "Current" and not installer.unsaved then
				controller.review = false
				controller.message = "The PFX game script is already installed and verified."
				changed()

				return true
			end

			controller.message =
				"Runtime changed while finishing the edit; inspect the current package before retrying."

			return false
		end

		local made: Made = {}
		local committed = false

		local originals =
			emptySlots(installer, pinnedRoot, pinnedBoot, pinnedLegacy, pinnedLegacyBoot, bootstrapParent)

		local ok, message = pcall(function()
			for _, slot in originals do
				if slot.instance then
					slot.fingerprint =
						Helpers.fingerprint(Helpers.readNodes(slot.instance, installer.readSource))
					slot.stamp = Helpers.stamp(slot.instance)
				end
			end

			makeCopies(installer, made, pinnedLegacy ~= nil)
			local package = made.package :: ModuleScript
			local startup = made.startup :: LocalScript
			local forward = made.alias

			if options.stage then
				options.stage("prepared")
			end

			assert(unchanged(), "Runtime changed during preparation; original preserved.")
			installer.pending = History:TryBeginRecording(
				if automatic then "PrometheusFX.AutoAddGameScript" else "PrometheusFX.InstallRuntime",
				if automatic then "Add PFX game script" else "PFX: Install game script"
			)
			assert(installer.pending, "Another history recording is active.")
			assert(unchanged(), "Runtime changed while history began; original preserved.")

			for i = 1, 2 do
				local slot = originals[i]
				verifyOriginal(installer, slot)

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
			verifyScripts(installer, package, startup, bootstrapParent)
			assert(not startup.Disabled, "Installed bootstrap is disabled.")

			-- The legacy bootstrap/package remain intact until both replacement
			-- nodes have passed readback. Recheck detached originals too.
			for _, slot in originals do
				verifyOriginal(installer, slot)
			end

			assert(
				Helpers.legacySlot(destination, Identity.legacyName) == pinnedLegacy
					and Helpers.legacySlot(bootstrapParent, Identity.legacyBootstrap) == pinnedLegacyBoot,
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

				verifyNode(
					installer,
					forward,
					destination,
					Identity.legacyName,
					installer.expectedCompat,
					installer.expectedCompatHash
				)
			end

			verifyScripts(installer, package, startup, bootstrapParent)

			assert(
				not Helpers.legacySlot(bootstrapParent, Identity.legacyBootstrap),
				"A legacy bootstrap appeared during installation."
			)

			for _, slot in originals do
				verifyOriginal(installer, slot)
			end

			committed = true
			installer.pendingChanged = true
			assert(controller:finish(), controller.message)
		end)

		if not ok then
			local recovered = false

			if not committed then
				recovered = undoInstall(installer, made, originals, bootstrapParent)

				controller:finish()
			end

			explainFailure(installer, message, state, recovered)

			changed()
			return false
		end

		controller.review = false
		controller.message = "PFX game script installed and verified."
		changed()
		refresh(true)

		return controller.state == "Current"
	end
end

-- Creates activate.
function Installing.createActivate(installer: Context.Context)
	local options = installer.options
	local controller = installer.controller

	function controller:activate(): boolean
		installer.refresh(true)

		if installer.unsaved then
			return controller:install()
		end

		if installer.reviewRequired then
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
end

return Installing
