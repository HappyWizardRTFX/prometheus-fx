--!strict
local History = game:GetService("ChangeHistoryService")
local HttpService = game:GetService("HttpService")
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local ActionHistory = require(script.Parent.ActionHistory)

local Batch = {}

export type Field = {
	read: () -> any,
	write: (any) -> (),
	before: any,
	after: any,
}

export type Plan = {
	fields: { Field },
	guard: () -> boolean,
	preflight: (() -> boolean)?,
	verify: (() -> ())?,
	committed: (() -> ())?,
}

function Batch.apply(
	plans: { Plan },
	label: string,
	current: () -> boolean,
	contextCurrent: (() -> boolean)?
): (number?, string?)
	local checkContext = contextCurrent or current

	local function owns(): boolean
		if not current() then
			return false
		end

		for _, plan in plans do
			if not plan.guard() then
				return false
			end
		end

		return true
	end

	local prepared, count, reason = pcall(function(): (number?, string?)
		if not owns() then
			return nil, "The selection changed. Try again."
		end

		local changedPlans = 0

		for _, plan in plans do
			if plan.preflight and not plan.preflight() then
				return nil, "A value changed before the edit. Try again."
			end

			local changed = false

			for _, field in plan.fields do
				if field.read() ~= field.before then
					return nil, "A value changed before the edit. Try again."
				end

				changed = changed or field.before ~= field.after
			end

			if changed then
				changedPlans += 1
			end
		end

		return changedPlans, nil
	end)

	if not prepared then
		return nil, ErrorText.clean(count)
	elseif not count then
		return nil, reason
	end

	if count == 0 then
		return 0, nil
	end

	local name = "PrometheusFX.Favorite." .. HttpService:GenerateGUID(false)
	local began, token = pcall(History.TryBeginRecording, History, name, "PFX: " .. label)
	if not began or not token then
		return nil, "Studio history is busy; try again."
	end

	local journal: { Field } = {}
	local ok, problem = pcall(function()
		for _, plan in plans do
			-- All plans are checked at both boundaries. During the write,
			-- recheck the live context and the target about to change.
			assert(checkContext() and plan.guard(), "The selection changed during the edit.")
			assert(not plan.preflight or plan.preflight(), "A dependent value changed during the edit.")

			for _, field in plan.fields do
				assert(field.read() == field.before, "A value changed during the edit.")

				if field.before ~= field.after then
					table.insert(journal, field)
					field.write(field.after)
					assert(field.read() == field.after, "The change could not be read back.")
				end
			end
		end

		assert(owns(), "The selection changed during the edit.")

		for _, plan in plans do
			if plan.verify then
				plan.verify()
			end
		end

		for _, field in journal do
			assert(field.read() == field.after, "A value changed before commit.")
		end
	end)

	local restored = true

	if not ok then
		for i = #journal, 1, -1 do
			local field = journal[i]
			local success = pcall(function()
				-- Compare only the values this operation attempted to write.
				if field.read() == field.after then
					field.write(field.before)
					assert(field.read() == field.before, "Rollback readback differs.")
				end
			end)
			restored = restored and success
		end
	end

	local finished = pcall(function()
		if #journal == 0 then
			ActionHistory.finishRecording(token, Enum.FinishRecordingOperation.Cancel)
		elseif ok then
			ActionHistory.finishRecording(token, Enum.FinishRecordingOperation.Commit)
		else
			-- Cancel would roll back unrelated writes in the native recording.
			ActionHistory.finishRecording(token, Enum.FinishRecordingOperation.Commit, nil, false)
		end
	end)

	if not finished or not restored then
		return nil, "Studio could not confirm the end of this edit."
	end

	if not ok then
		return nil, ErrorText.clean(problem)
	end

	for _, plan in plans do
		if plan.committed then
			plan.committed()
		end
	end

	return count, nil
end

return Batch
