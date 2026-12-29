--!strict
-- Hides, deletes and restores gradients.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Read = require(script.Parent.Parent.Parent.studio.SettingsRead)
local PresetLayout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local Context = require(script.Parent.Context)

local Removing = {}

-- Hiding a gradient and undoing it.
function Removing.create(shelf: Context.Context)
	local layoutPort = shelf.layoutPort
	local restoreButton = shelf.restoreButton
	local showToast = shelf.showToast
	local alive = shelf.alive
	local shown = shelf.shown
	local status = shelf.status
	local journal = shelf.journal
	local saveLayout = shelf.saveLayout

	local function visibility(id: string, hidden: boolean): boolean
		if shelf.busy or not alive() then
			return false
		end

		local ok, problem

		if layoutPort and layoutPort.setHidden then
			-- Show the result at once; the stored write follows and only a
			-- failure rolls the shelf back.
			local optimistic = Read.copy(shelf.layoutPrefs)
			local index = table.find(optimistic.hidden, id)
			if hidden and not index then
				table.insert(optimistic.hidden, id)
			elseif not hidden and index then
				table.remove(optimistic.hidden, index)
			end

			shelf.layoutPrefs = optimistic
			shelf.rebuild()
			shelf.busy = true
			ok, problem = journal.setHidden(id, hidden)
			shelf.busy = false

			local stored = layoutPort.read()
			local same = #stored.hidden == #optimistic.hidden
			if same then
				for i, value in stored.hidden do
					if optimistic.hidden[i] ~= value then
						same = false
						break
					end
				end
			end

			shelf.layoutPrefs = stored
			status(ok, problem)

			if alive() and (not ok or not same) then
				shelf.rebuild()
			end
		else
			local after = Read.copy(shelf.layoutPrefs)
			local index = table.find(after.hidden, id)
			if hidden and not index then
				table.insert(after.hidden, id)
			elseif not hidden and index then
				table.remove(after.hidden, index)
			end

			ok = saveLayout(after)
		end

		if ok and hidden and alive() then
			showToast(id)
		end

		return ok
	end
	shelf.visibility = visibility

	local function hide(id: string): boolean
		local after = Read.copy(shelf.layoutPrefs)
		if table.find(after.hidden, id) then
			return false
		end

		return visibility(id, true)
	end
	shelf.hide = hide

	local function undoHidden(): boolean
		local id = shelf.toastId
		if not id or shelf.toastGeneration ~= shelf.generation then
			return false
		end

		return visibility(id, false)
	end
	shelf.undoHidden = undoHidden

	local function currentLayout(): PresetLayout.Layout?
		if layoutPort and layoutPort.refresh then
			local value, problem = layoutPort.refresh()
			if not value then
				status(false, problem)
				return nil
			end

			shelf.layoutPrefs = value
		end

		return Read.copy(shelf.layoutPrefs)
	end
	shelf.currentLayout = currentLayout

	local function restorable(prefs: PresetLayout.Layout): { [string]: boolean }
		local affected = {}

		for _, item in shelf.allItems() do
			if
				(prefs.placement and prefs.placement[item.id] ~= nil)
				or table.find(prefs.order, item.id)
				or table.find(prefs.hidden, item.id)
				or (item.category and table.find(prefs.removed or {}, item.id))
			then
				affected[item.id] = true
			end
		end

		return affected
	end
	shelf.restorable = restorable

	local function footerState()
		local enabled = next(restorable(shelf.layoutPrefs)) ~= nil and not shelf.busy
		restoreButton.Active, restoreButton.Interactable = enabled, enabled
		restoreButton.BackgroundTransparency = if enabled
			then shelf.trashButton.BackgroundTransparency
			else 0.6
		local hover = restoreButton:FindFirstChild("HoverStroke")
		if hover and hover:IsA("UIStroke") and not enabled then
			hover.Enabled = false
		end

		Icons.color(shelf.restoreIcon, if enabled then Gui.colors.text else Gui.colors.muted)
	end
	shelf.footerState = footerState

	local function undoShelf(): boolean
		local offer = shelf.undoOffer
		if not offer then
			return undoHidden()
		end

		if shelf.busy or not shown() or shelf.toastGeneration ~= shelf.generation then
			return false
		end

		if offer.entry then
			local epoch = shelf.generation
			shelf.busy = true
			local ok, problem = journal.undoLayout(offer.entry)

			shelf.busy = false
			status(ok, problem)

			if ok and shown() and shelf.generation == epoch then
				shelf.layoutPrefs = if layoutPort then layoutPort.read() else shelf.layoutPrefs
				shelf.rebuild()
			end

			return ok
		end

		if offer.snapshot then
			local epoch = shelf.generation
			shelf.busy = true
			local ok, problem = journal.undoDelete(offer.snapshot)

			shelf.busy = false
			status(ok, problem)

			if ok and shown() and shelf.generation == epoch and shelf.refresh() then
				shelf.rebuild()
			end

			return ok
		end

		local current = currentLayout()
		if not current then
			return false
		end

		local desired, problem = PresetLayout.delta(current, offer.after, offer.before)
		if not desired then
			status(false, problem)
			return false
		end

		local ok = saveLayout(desired, current)
		if not ok and shown() then
			showToast("layout", "Could not undo shelf change", offer)
		end

		return ok
	end
	shelf.undoShelf = undoShelf
end

-- Deleting gradients and restoring the built-in ones.
function Removing.createDelete(shelf: Context.Context)
	local input = shelf.input
	local getSession = shelf.getSession
	local showToast = shelf.showToast
	local alive = shelf.alive
	local shown = shelf.shown
	local refresh = shelf.refresh
	local status = shelf.status
	local saveLayout = shelf.saveLayout
	local restorable = shelf.restorable

	local function removeGradient(id: string, baseline: PresetLayout.Layout?, expected: any?): boolean
		if shelf.busy or not shown() then
			return false
		end

		local epoch = shelf.generation

		if string.sub(id, 1, 5) == "mine:" then
			local record = expected or shelf.find(string.sub(id, 6))
			if not record then
				return false
			end

			shelf.busy = true
			local ok, failure, snapshot = shelf.journal.remove(record.id, record)
			if not snapshot then
				shelf.busy = false
				status(false, failure)
				return false
			end

			shelf.busy = false
			status(ok, failure)

			if shown() and shelf.generation == epoch then
				refresh()
				shelf.rebuild()

				-- An unconfirmed write may already have removed the record. Keep
				-- its verified snapshot available instead of losing recovery.
				showToast(id, if ok then "Gradient deleted" else failure, { snapshot = snapshot })
			end

			return ok
		end

		local exists = false

		for _, item in shelf.allItems() do
			exists = exists or (item.category ~= nil and item.id == id)
		end

		if not exists then
			return false
		end

		local before = Read.copy(baseline or shelf.layoutPrefs)
		local after = Read.copy(before)
		after.removed = after.removed or {}
		if table.find(after.removed, id) then
			return false
		end

		table.insert(after.removed, id)
		local ok, entry, problem = saveLayout(after, before, false, "PFX: Remove built-in gradient")
		if entry and shown() and shelf.generation == epoch + 1 then
			showToast(
				id,
				if ok then "Built-in gradient removed" else problem or "Could not remove gradient",
				if entry then { entry = entry } else nil
			)
		end

		return ok
	end
	shelf.removeGradient = removeGradient

	local function confirmReset(yes: boolean): boolean
		local state = shelf.resetState
		shelf.closeReset()

		if not state then
			return false
		end

		if not yes then
			return true
		end

		if
			shelf.busy
			or not alive()
			or not input.widget.Enabled
			or state.generation ~= shelf.generation
			or (not state.fromQuick and (not shown() or state.session ~= getSession()))
		then
			return false
		end

		local before = state.layout
		local affected = restorable(before)
		local after = Read.copy(before)

		for _, slot in { "removed", "hidden", "order" } do
			for i = #after[slot], 1, -1 do
				local id = after[slot][i]
				if affected[id] and (slot ~= "removed" or string.sub(id, 1, 8) == "builtin:") then
					table.remove(after[slot], i)
				end
			end
		end

		for id in affected do
			after.placement[id] = nil
		end

		local epoch = shelf.generation
		local ok, entry, problem = saveLayout(after, before, false, "PFX: Reset gradient shelf")
		if entry and shown() and shelf.generation == epoch + 1 then
			showToast(
				"reset",
				if ok then "Gradient shelf reset" else problem or "Could not reset gradient shelf",
				{ entry = entry }
			)
		end

		return ok
	end
	shelf.confirmReset = confirmReset

	local function restoreBuiltins(fromQuick: boolean?): boolean
		if shelf.busy or not alive() or not input.widget.Enabled or (not fromQuick and not shown()) then
			return false
		end

		if input.active or not shelf.settleName() or not refresh() then
			return false
		end

		local epoch = shelf.generation
		local before = shelf.currentLayout()
		if not before or epoch ~= shelf.generation or (not fromQuick and not shown()) then
			return false
		end

		local affected = restorable(before)
		if next(affected) == nil then
			shelf.footerState()
			return false
		end

		shelf.resetState =
			{ layout = before, generation = shelf.generation, session = getSession(), fromQuick = fromQuick }

		return shelf.dialog.show(
			shelf.root,
			"Reset the gradient shelf?",
			"Restore the original positions and visibility. Your saved gradients and tab names stay in the shelf.",
			"Reset shelf",
			confirmReset,
			"Pointer"
		)
	end
	shelf.restoreBuiltins = restoreBuiltins
end

-- Connects the buttons of the footer.
function Removing.connect(shelf: Context.Context)
	local scope = shelf.scope
	local trashButton = shelf.trashButton
	local restoreButton = shelf.restoreButton
	local actions = shelf.actions
	local undoButton = shelf.undoButton
	local bindButton = shelf.bindButton

	bindButton(undoButton, shelf.undoShelf, nil, nil, false)
	bindButton(trashButton, function()
		shelf.message.Text = "Drag a gradient here to delete it"
		return true
	end, nil, nil, false)

	bindButton(restoreButton, shelf.restoreBuiltins, nil, nil, false)

	local registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
	shelf.registry = registry

	registry.control(undoButton, scope, "Color.Shelf.Undo", "Undo", "Color", nil, actions[undoButton].invoke)
	registry.control(
		trashButton,
		scope,
		"Color.Shelf.Trash",
		"Drag a gradient here to delete it",
		"Color",
		"TrashSoft",
		actions[trashButton].invoke
	)

	registry.tag(restoreButton, "Color.Shelf.Restore")

	local function toggleHidden(): boolean
		if shelf.busy then
			return false
		end

		shelf.revealing = not shelf.revealing
		shelf.rebuild()
		return true
	end
	shelf.toggleHidden = toggleHidden

	local function restoreHidden(): boolean
		local after = Read.copy(shelf.layoutPrefs)

		for _, item in shelf.catalog() do
			local i = table.find(after.hidden, item.id)
			if i then
				table.remove(after.hidden, i)
			end
		end

		return shelf.saveLayout(after)
	end
	shelf.restoreHidden = restoreHidden
end

return Removing
