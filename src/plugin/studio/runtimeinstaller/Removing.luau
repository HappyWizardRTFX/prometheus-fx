--!strict
-- Removes the Game Script.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local History = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local Identity = require(script.Parent.Parent.Parent.Shared.ProductIdentity).runtime
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Removing = {}

-- Creates remove.
function Removing.create(installer: Context.Context)
	local options = installer.options
	local destination = installer.destination
	local readSource = installer.readSource
	local controller = installer.controller
	local refresh = installer.refresh

	function controller:canRemove(): boolean
		local state = refresh()

		return not RunService:IsRunning()
			and not installer.pending
			and not installer.unsaved
			and not installer.reviewRequired
			and (state == "Current" or state == "Outdated" or state == "Incomplete")
	end

	function controller:remove(automatic: boolean?): boolean
		refresh(true)

		if (automatic and controller.state ~= "Current") or not controller:canRemove() then
			return false
		end

		local before = installer.signature
		local bootstrapParent = installer.currentBootstrap()
		local slots: { Context.Original } = {}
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
				stamp = Helpers.stamp(instance),
			})
		end

		capture(installer.root, destination, Identity.name)
		capture(installer.bootstrap, bootstrapParent, Identity.bootstrap)
		capture(installer.legacyRoot, destination, Identity.legacyName)
		capture(installer.legacyBoot, bootstrapParent, Identity.legacyBootstrap)

		local conflict = "The game script changed during removal."
		local function verifyPlacements()
			for _, slot in slots do
				local instance = slot.instance
				local absentLegacy = not instance
					and (slot.name == Identity.legacyName or slot.name == Identity.legacyBootstrap)

				local occupant = if absentLegacy
					then Helpers.legacySlot(slot.parent, slot.name)
					else Helpers.named(slot.parent, slot.name)
				assert(occupant == (if slot.detached then nil else instance), conflict)

				if instance then
					assert(
						instance.Name == slot.name
							and instance.Parent == (if slot.detached then nil else slot.parent)
							and (Helpers.owned(instance) or Helpers.legacyOwned(instance))
							and Helpers.stamp(instance) == slot.stamp,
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
			assert(before == installer.signature and controller:canRemove(), conflict)
			verifyPlacements()

			for _, slot in slots do
				if slot.instance then
					slot.fingerprint = Helpers.fingerprint(Helpers.readNodes(slot.instance, readSource))
				end
			end

			verifyPlacements()
			installer.pending = History:TryBeginRecording(
				if automatic then "PrometheusFX.AutoRemoveGameScript" else "PrometheusFX.RemoveGameScript",
				if automatic then "Remove PFX game script" else "PFX: Remove game script"
			)
			assert(installer.pending, "Another edit is in progress.")

			if options.stage then
				options.stage("removal began")
			end

			for _, slot in slots do
				local instance = slot.instance
				if instance then
					-- An editor source read can run a callback before returning.
					assert(
						Helpers.fingerprint(Helpers.readNodes(instance, readSource)) == slot.fingerprint,
						conflict
					)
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
					assert(
						Helpers.fingerprint(Helpers.readNodes(slot.instance, readSource)) == slot.fingerprint,
						conflict
					)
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
					local readable, occupant = pcall(Helpers.named, slot.parent, instance.Name)
					if readable and not occupant then
						instance.Parent = slot.parent
					else
						recovery = Helpers.retainInRecovery(instance, recovery)
					end
				end
			end

			if installer.pending then
				-- Commit the recorder after restoring our writes. The native
				-- recording can also contain an independent author's edits.
				controller:finish()
			end

			controller.message = "Could not remove the game script. " .. ErrorText.clean(problem)

			if recovery then
				controller.message ..= " An original is preserved in ServerStorage/" .. recovery.Name .. "."
			end

			installer.changed()
			return false
		end

		installer.pendingChanged = true

		if not controller:finish() then
			return false
		end

		refresh(true)
		controller.message = "Game script removed. Undo restores it."
		return true
	end
end

return Removing
