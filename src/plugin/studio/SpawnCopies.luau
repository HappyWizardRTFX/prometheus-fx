--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local ActionHistory = require(script.Parent.ActionHistory)
local History = game:GetService("ChangeHistoryService")
local Http = game:GetService("HttpService")
local Marker = require(script.Parent.IsolationMarker)
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Copies = {}

export type Result = { ok: boolean, message: string, root: Instance?, emitter: ParticleEmitter? }

function Copies.new(enroll: ((ParticleEmitter, string) -> () -> ())?)
	local pending: string? = nil
	local operation = Enum.FinishRecordingOperation.Commit
	local placed: Result? = nil

	local function finish(): (boolean, string?)
		if not pending then
			return true
		end

		local ok, issue = pcall(function()
			ActionHistory.finishRecording(pending :: string, operation)
		end)
		if ok then
			pending = nil
		end

		return ok, if ok then nil else "Finishing Place Copy history: " .. ErrorText.clean(issue)
	end

	local function place(source: ParticleEmitter, point: Vector3): Result
		if pending then
			if not finish() then
				return {
					ok = false,
					message = "Finish the pending Place Copy recording before placing another copy.",
				}
			end

			if placed then
				local result = placed
				placed = nil
				return result
			end
		end

		if source:IsDescendantOf(workspace) then
			return { ok = false, message = "The emitter is already in Workspace." }
		end

		if not source:IsDescendantOf(game) or not source.Archivable then
			return { ok = false, message = "The source emitter is unavailable or not Archivable." }
		end

		if point.X ~= point.X or point.Y ~= point.Y or point.Z ~= point.Z or point.Magnitude == math.huge then
			return { ok = false, message = "Studio's insertion point is unavailable." }
		end

		local name = "PrometheusFX.PlaceCopy." .. Http:GenerateGUID(false)
		local began, token = pcall(History.TryBeginRecording, History, name, "PFX: Place emitter copy")
		if not began or not token then
			return { ok = false, message = "Finish the active edit before placing a copy." }
		end

		pending = token
		operation = Enum.FinishRecordingOperation.Cancel
		local root: Instance? = nil
		local copy: ParticleEmitter? = nil
		local cancelEnrollment: (() -> ())? = nil
		local ok, message = pcall(function()
			local shell = Instance.new("Part")
			root = shell
			shell.Name = Marker.authoredName(source) .. "_Preview"
			shell.Anchored, shell.Transparency, shell.CastShadow = true, 1, false
			shell.CanCollide, shell.CanTouch, shell.CanQuery = false, false, false
			shell.AudioCanCollide, shell.EnableFluidForces, shell.Massless = false, false, true

			local ancestor = source:FindFirstAncestorWhichIsA("BasePart")
			local originalPart = if ancestor and Schema.isPartContainer(ancestor) then ancestor else nil
			shell.Size = if originalPart then originalPart.Size else Vector3.one
			shell.CFrame = CFrame.new(point)
				* (if originalPart then originalPart.CFrame.Rotation else CFrame.identity)
			local target: Instance = shell

			if source.Parent and source.Parent:IsA("Attachment") then
				local attachment = Instance.new("Attachment")
				attachment.Name, attachment.CFrame, attachment.Parent =
					source.Parent.Name,
					if originalPart
						then originalPart.CFrame:ToObjectSpace(source.Parent.WorldCFrame)
						else source.Parent.CFrame,
					shell
				target = attachment
			end

			local clone = assert(source:Clone(), "The source emitter is not Archivable.")
			copy = clone
			local marker = Marker.read(clone)
			if marker then
				clone.Enabled, clone.Name = Marker.original(clone, marker)
				Marker.set(clone, nil)
			end

			clone.Parent = target
			operation = Enum.FinishRecordingOperation.Commit
			shell.Parent = workspace

			if enroll then
				cancelEnrollment = enroll(clone, name)
			end
		end)

		if not ok then
			if cancelEnrollment then
				pcall(cancelEnrollment)
			end

			if root then
				root:Destroy()
			end

			local closed = finish()

			return {
				ok = false,
				message = "Could not place the copy: " .. ErrorText.clean(message) .. (if closed
					then ""
					else "; history finish is still pending."),
			}
		end

		placed = { ok = true, message = "Emitter copy placed in Workspace.", root = root, emitter = copy }

		if not finish() then
			return {
				ok = false,
				message = "The copy was placed; finishing history is pending. Click Place Copy to retry.",
			}
		end

		local result = placed
		placed = nil
		return result :: Result
	end

	return { place = place, finish = finish }
end

return Copies
