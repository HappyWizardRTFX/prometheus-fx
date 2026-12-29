--!strict
-- The words and the code the panel shows.
local History = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local Code = require(script.Parent.Parent.SpawnCode)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Describing = {}

-- Creates the functions the panel reads.
function Describing.create(installer: Context.Context)
	local controller = installer.controller
	local refresh = installer.refresh

	function controller:status(force: boolean?): string
		return refresh(force)
	end

	function controller:displayStatus(): string
		local state = self:status()
		if state == installer.deniedInstallState then
			return "Permission"
		end

		installer.deniedInstallState = nil
		return state
	end

	function controller:previewWritable(force: boolean?): (boolean, string?)
		if
			controller.closed
			or installer.pending
			or RunService:IsRunning()
			or History:IsRecordingInProgress()
		then
			return false, "Finish the current Studio edit before changing preview mutes."
		end

		local state = refresh(force)
		if state == "Missing" or state == "Current" then
			return true, nil
		end

		return false,
			if state == "Permission"
				then Helpers.injectionMessage
				else "Open In game and update the PFX game script before using this preview."
	end

	function controller:card()
		local state = self:displayStatus()
		local found: number? = nil

		for _, node in { installer.root, installer.bootstrap, installer.legacyRoot, installer.legacyBoot } do
			if node and (Helpers.owned(node) or Helpers.legacyOwned(node)) then
				local value = Helpers.installedVersion(node)
				if value == value and value < math.huge then
					found = math.max(found or value, value)
				end
			end
		end

		return require(script.Parent.Parent.RuntimeCardStatus).get(state, found, Helpers.version)
	end

	function controller:label(): (string, string)
		local state = self:displayStatus()

		if installer.pending then
			return "history finish pending", "Finish"
		end

		if RunService:IsRunning() then
			return state, "Edit mode only"
		end

		local text = ({
			Missing = "not installed",
			Incomplete = "incomplete",
			Current = "v" .. tostring(Helpers.version) .. " installed",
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

		if installer.reviewRequired and not controller.review then
			button = "Review"
		end

		if installer.reviewRequired and controller.review then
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
end

return Describing
