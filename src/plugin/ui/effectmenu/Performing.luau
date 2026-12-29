--!strict
-- Creates, saves, applies, renames and deletes presets.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Model = require(script.Parent.Parent.Parent.studio.EffectPresets)
local Context = require(script.Parent.Context)

local Performing = {}

type Handler = (intent: Context.Intent) -> Model.Result?

-- Creates perform.
function Performing.create(menu: Context.Context)
	local config = menu.config
	local model = menu.model
	local frame = menu.frame
	local dialog = menu.dialog
	local current = menu.current
	local itemFor = menu.itemFor

	local function commitName(replace: boolean?): Model.Result
		local draft = model.draft
		if draft and menu.renderedDraft == draft then
			-- Read the actual TextBox before an action, including Deferred signals.
			model:setName(menu.name.Text)
		end

		local result = model:commit(replace)
		if result.ok and draft and draft.kind == "Rename" and draft.id and draft.wire and result.wire then
			menu.renamed = { id = draft.id, before = draft.wire, after = result.wire, epoch = menu.epoch }
		end

		return result
	end

	local function ownRevision(intent: Context.Intent)
		local confirmed = menu.renamed
		if
			confirmed
			and confirmed.epoch == intent.epoch
			and confirmed.id == intent.id
			and confirmed.before == intent.wire
		then
			intent.wire = confirmed.after
		end
	end

	local handlers: { [string]: Handler } = {}

	function handlers.Create(intent)
		if not menu.canCreate(itemFor(intent.id or menu.selectedId), intent.kind) then
			return { ok = false, message = "Select an available preset for this structure." }
		end

		return config.create(intent.kind, intent.id or menu.selectedId, intent.wire)
	end

	function handlers.Apply(intent)
		return if intent.id then config.apply(intent.id, intent.wire) else nil
	end

	function handlers.Plus()
		return { ok = model:beginSave(), message = model.message }
	end

	function handlers.Rename(intent)
		if not intent.id then
			return nil
		end

		local item = itemFor(intent.id)
		if not item or item.wire ~= intent.wire then
			return { ok = false, message = "Preset changed. Reopen its actions." }
		end

		return { ok = model:beginRename(intent.id), message = model.message }
	end

	function handlers.More(intent)
		if not intent.id then
			return nil
		end

		menu.subId, menu.subWire = if menu.subId == intent.id then nil else intent.id, intent.wire
		menu.deleteId, menu.deleteWire = nil, nil
		return { ok = true }
	end

	function handlers.ConfirmDelete(intent)
		if not intent.id then
			return nil
		end

		local item = itemFor(intent.id)
		if not item or item.wire ~= intent.wire then
			return { ok = false, message = "Preset changed. Reopen its actions." }
		end

		local deletion = table.clone(intent)
		deletion.action = "Delete"
		local shownDialog = dialog.show(
			frame,
			"Delete this preset?",
			'Remove "' .. item.name .. '" from your saved effects.',
			"Delete preset",
			function(accepted)
				if not accepted then
					menu.deleteId, menu.deleteWire = nil, nil
					return true
				end

				return menu.submit(deletion)
			end,
			menu.subButtons.Delete
		)

		if shownDialog then
			menu.deleteId, menu.deleteWire, menu.subId, menu.subWire = intent.id, intent.wire, nil, nil
		end

		return { ok = shownDialog }
	end

	function handlers.CancelDelete()
		dialog.dismiss(frame)
		menu.deleteId, menu.deleteWire = nil, nil
		return { ok = true }
	end

	function handlers.Delete(intent)
		if not intent.id or not intent.wire then
			return nil
		end

		if menu.deleteId ~= intent.id or menu.deleteWire ~= intent.wire then
			return { ok = false, message = "Reopen the delete confirmation." }
		end

		local result = model:delete(intent.id, intent.wire)
		dialog.dismiss(frame)

		if result.ok then
			menu.deleteId, menu.deleteWire = nil, nil
		end

		return result
	end

	function handlers.Close()
		menu.close()
		return { ok = true }
	end

	menu.perform = function(intent: Context.Intent): Model.Result
		if not current(intent) then
			return { ok = false, message = "Preset action context changed. Try again." }
		end

		if intent.action == "Commit" then
			return commitName(false)
		elseif intent.action == "Save" then
			return commitName(model.draft ~= nil and model.draft.conflictId ~= nil)
		elseif intent.action == "Cancel" then
			model:cancel()
			return { ok = true }
		end

		if model.draft and intent.action ~= "Plus" and not commitName().ok then
			return { ok = false, message = model.message }
		end

		ownRevision(intent)

		if not current(intent) then
			return { ok = false, message = "Preset action context changed while saving its name." }
		end

		local handler = handlers[intent.action]
		local result = if handler then handler(intent) else nil
		return result or { ok = false, message = "Preset action is unavailable." }
	end
end

-- Creates submit, which runs one action at a time.
function Performing.createSubmit(menu: Context.Context)
	local jobs = menu.jobs
	local current = menu.current

	menu.submit = function(intent: Context.Intent): boolean
		if not current(intent) then
			return false
		end

		if menu.busy then
			-- One following semantic action may wait for the native blur save.
			if menu.jobKind == "Commit" and not menu.queued and intent.action ~= "Commit" then
				menu.queued = intent
				return true
			end

			return false
		end

		menu.busy, menu.jobKind = true, intent.action
		menu.refresh()
		local worker: thread
		worker = coroutine.create(function()
			local ok, result = pcall(menu.perform, intent)
			local outcome: Model.Result = if ok
				then result
				else {
					ok = false,
					message = "Could not complete preset action: " .. ErrorText.clean(result),
				}

			jobs[coroutine.running()] = nil
			menu.busy, menu.jobKind = false, nil
			local following = menu.queued

			menu.queued = nil

			if not menu.destroyed and menu.opened and menu.epoch == intent.epoch then
				menu.message = outcome.message or ""

				if outcome.ok and (intent.action == "Save" or intent.action == "Commit") and outcome.id then
					menu.selectedId = outcome.id
					menu.query, menu.suppressText = "", true
					menu.search.Text = ""
					menu.suppressText = false
				end

				if outcome.ok and intent.action == "Create" then
					menu.close()
				else
					if intent.action == "Rename" or intent.action == "Apply" then
						menu.subId, menu.subWire = nil, nil
					end

					menu.refresh()

					if outcome.id then
						menu.showId(outcome.id)
					end

					if outcome.ok and (intent.action == "Plus" or intent.action == "Rename") then
						menu.focusName()
					end
				end

				if following and outcome.ok and current(following) then
					menu.submit(following)
				end
			end
		end)

		jobs[worker] = true
		task.spawn(worker)
		return true
	end
end

return Performing
