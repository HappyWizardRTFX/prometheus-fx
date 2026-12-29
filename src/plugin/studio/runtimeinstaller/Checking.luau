--!strict
-- Compares the place with the bundle.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Identity = require(script.Parent.Parent.Parent.Shared.ProductIdentity).runtime
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Checking = {}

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

local function pristine(instance: Instance?, actual: string, expected: string): boolean
	return actual == expected
		or (
			instance ~= nil
			and instance:GetAttribute(
					if Helpers.legacyOwned(instance) then Identity.legacyManifest else Helpers.manifestKey
				)
				== Helpers.digest(actual)
		)
end

local function diff(actual: Context.Nodes, expected: Context.Nodes, prefix: string): string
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

-- An object that uses a name of the Game Script although PFX did not make it.
local function blockingObject(installer: Context.Context): Instance?
	local blocking: Instance? = if installer.root
			and (not Helpers.owned(installer.root) or not installer.root:IsA("ModuleScript"))
		then installer.root
		elseif installer.bootstrap and (not Helpers.owned(installer.bootstrap) or not installer.bootstrap:IsA(
			"LocalScript"
		)) then installer.bootstrap
		elseif
			installer.legacyRoot
			and (
				not installer.legacyRoot:IsA("ModuleScript")
				or not (
					Helpers.legacyOwned(installer.legacyRoot)
					or Helpers.isCompatibilityAlias(installer.legacyRoot)
				)
			)
		then installer.legacyRoot
		elseif
			installer.legacyBoot and not Helpers.isLegacyBootstrap(installer.legacyBoot)
		then installer.legacyBoot
		else nil

	return blocking
end

-- Creates refresh.
function Checking.create(installer: Context.Context)
	local destination = installer.destination
	local readSource = installer.readSource
	local controller = installer.controller
	local watched = installer.watched
	local changed = installer.changed

	local function refresh(force: boolean?): string
		local bootstrapParent = installer.currentBootstrap()
		if installer.observedBootstrap ~= bootstrapParent then
			installer.observedBootstrap, controller.dirty = bootstrapParent, true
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

		local current: Context.Nodes, currentBoot: Context.Nodes = {}, {}
		local currentLegacy: Context.Nodes, currentLegacyBoot: Context.Nodes = {}, {}
		local ok, message = pcall(function(): string
			installer.reviewRequired = false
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

			installer.root = Helpers.named(destination, Identity.name)
			installer.bootstrap = if bootstrapParent
				then Helpers.named(bootstrapParent, Identity.bootstrap)
				else nil
			installer.legacyRoot = Helpers.legacySlot(destination, Identity.legacyName)

			installer.legacyBoot = if bootstrapParent
				then Helpers.legacySlot(bootstrapParent, Identity.legacyBootstrap)
				else nil
			if
				not installer.root
				and not installer.bootstrap
				and not installer.legacyRoot
				and not installer.legacyBoot
			then
				controller.review, controller.confirmUntil, controller.diff = false, 0, ""
				installer.signature, installer.unsaved = "", false
				controller.state = "Missing"

				return ""
			end

			installer.prepareBundle()

			if installer.root then
				current = Helpers.readNodes(installer.root, readSource)
			end

			if installer.bootstrap then
				currentBoot = Helpers.readNodes(installer.bootstrap, readSource)
			end

			if installer.legacyRoot then
				currentLegacy = Helpers.readNodes(installer.legacyRoot, readSource)
			end

			if installer.legacyBoot then
				currentLegacyBoot = Helpers.readNodes(installer.legacyBoot, readSource)
			end

			local actual, bootActual = Helpers.fingerprint(current), Helpers.fingerprint(currentBoot)
			local legacyActual, legacyBootActual =
				Helpers.fingerprint(currentLegacy), Helpers.fingerprint(currentLegacyBoot)

			controller.diff = diff(current, installer.expected, Identity.name)
				.. "\n"
				.. diff(currentBoot, installer.expectedBoot, Identity.bootstrap)
				.. "\n"
				.. (if installer.legacyRoot
					then diff(currentLegacy, installer.expectedCompat, Identity.legacyName)
					else "")
				.. "\n"
				.. diff(currentLegacyBoot, {}, Identity.legacyBootstrap)

			installer.unsaved = false

			for _, nodes in { current, currentBoot, currentLegacy, currentLegacyBoot } do
				installer.wire(nodes)

				for _, node in nodes do
					installer.unsaved = installer.unsaved or node.unsaved
				end
			end

			local nextSignature = table.concat({
				actual,
				bootActual,
				legacyActual,
				legacyBootActual,
				installer.expectedFingerprint,
				installer.expectedBootFingerprint,
				installer.expectedCompatFingerprint,
				Helpers.stamp(installer.root),
				Helpers.stamp(installer.bootstrap),
				Helpers.stamp(installer.legacyRoot),
				Helpers.stamp(installer.legacyBoot),
			}, "\3")

			if installer.signature ~= nextSignature then
				controller.review, controller.confirmUntil = false, 0
			end

			installer.signature = nextSignature

			local blocking = blockingObject(installer)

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

			local installedNodes: { Instance? } =
				{ installer.root, installer.bootstrap, installer.legacyRoot, installer.legacyBoot }
			for _, instance in installedNodes do
				if instance then
					local installed = Helpers.installedVersion(instance)
					if installed ~= installed or math.abs(installed) == math.huge then
						controller.state, controller.message =
							"Conflict", "Runtime version metadata is invalid; original preserved."

						return ""
					end

					if installed > (if Helpers.legacyOwned(instance) then 2 else Helpers.version) then
						controller.state, controller.message =
							"Newer", "A newer runtime is installed; no downgrade is available."

						return ""
					end
				end
			end

			installer.reviewRequired = (
				installer.root ~= nil and not pristine(installer.root, actual, installer.expectedFingerprint)
			)
				or (installer.bootstrap ~= nil and not pristine(
					installer.bootstrap,
					bootActual,
					installer.expectedBootFingerprint
				))
				or (installer.legacyRoot ~= nil and not pristine(
					installer.legacyRoot,
					legacyActual,
					installer.expectedCompatFingerprint
				))
				or (installer.legacyBoot ~= nil and not pristine(installer.legacyBoot, legacyBootActual, ""))

			if
				(installer.legacyRoot and Helpers.legacyOwned(installer.legacyRoot))
				or installer.legacyBoot
				or (installer.root and Helpers.installedVersion(installer.root) ~= Helpers.version)
				or (installer.bootstrap and Helpers.installedVersion(installer.bootstrap) ~= Helpers.version)
				or (
					installer.legacyRoot
					and Helpers.installedVersion(installer.legacyRoot) ~= Helpers.version
				)
			then
				controller.state = "Outdated"
				return ""
			end

			if not installer.root or not installer.bootstrap then
				controller.state = "Incomplete"
				return ""
			end

			controller.state = if not installer.unsaved
					and actual == installer.expectedFingerprint
					and bootActual == installer.expectedBootFingerprint
					and (not installer.legacyRoot or legacyActual == installer.expectedCompatFingerprint)
				then "Current"
				else "Modified"
			installer.reviewRequired = controller.state == "Modified"

			return ""
		end)

		if not ok and Helpers.injectionDenied(message) then
			controller.state, controller.message = "Permission", Helpers.injectionMessage
		elseif not ok then
			controller.state, controller.message =
				"Conflict",
				"PFX could not check its game script in this place; nothing was changed. " .. ErrorText.clean(
					message
				)
		end

		return controller.state
	end
	installer.refresh = refresh
end

return Checking
