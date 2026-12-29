--!strict
-- The saved gradients and the open tab.
local Scope = require(script.Parent.Parent.Scope)
local Builtins = require(script.Parent.Parent.Parent.editor.ColorPresets)
local Library = require(script.Parent.Parent.Parent.studio.ColorPresetStore)
local Read = require(script.Parent.Parent.Parent.studio.SettingsRead)
local PresetLayout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local Context = require(script.Parent.Context)

local SavedGradients = {}

-- Reads the saved gradients and sets the starting state.
function SavedGradients.create(shelf: Context.Context)
	local layoutPort = shelf.layoutPort

	-- Settings that were never saved answer only after several frames. The page opens
	-- with what is known now, and SavedGradients.confirm repeats the read in full.
	local records, libraryError, storedCount, unsure = Library.read(shelf.pluginInstance, true)
	shelf.unsureRecords = unsure == true
	shelf.records, shelf.libraryError = records, libraryError
	shelf.drawnSaved = {}
	shelf.totalCount = storedCount or #records

	if shelf.libraryError then
		shelf.message.Text = shelf.libraryError
	end

	shelf.category = "fire"

	local function categoryIndex(key: string): number?
		local index = table.find(PresetLayout.tabs, key)
		return if index == 6 then 0 else index
	end
	shelf.categoryIndex = categoryIndex

	local function categoryKey(value: number | string): string?
		if type(value) == "string" then
			return if table.find(PresetLayout.tabs, value) then value else nil
		end

		return if value == 0
			then "mine"
			else if Builtins.builtins[value] then PresetLayout.tabs[value] else nil
	end
	shelf.categoryKey = categoryKey

	shelf.busy = false
	shelf.generation = 0
	shelf.selectedId = nil
	shelf.rows = {}
	shelf.variants = {}
	shelf.categories = {}
	shelf.rowScope = Scope.new()
	shelf.rowActions = {}
	shelf.actions = {}

	shelf.layoutPrefs = if layoutPort then layoutPort.read() else { order = {}, hidden = {} }

	shelf.tileIds = {}
	shelf.cancelDrag = function() end
	shelf.revealing = false
end

-- True when the tiles of the open tab show the gradients that are saved now.
local function upToDate(shelf: Context.Context): boolean
	local saved = {}

	for _, item in shelf.catalog() do
		if item.record then
			table.insert(saved, item.record)
		end
	end

	return Read.equal(shelf.drawnSaved, saved)
end

-- A redraw replaces every tile. It would end a drag, lose a name being typed
-- and take the Undo button away.
local function idle(shelf: Context.Context): boolean
	return not shelf.busy
		and not shelf.input.active
		and shelf.rename == nil
		and shelf.resetState == nil
		and shelf.toastId == nil
end

-- Repeats in the background the reads that could not be trusted at once.
function SavedGradients.confirm(shelf: Context.Context)
	if not shelf.unsureRecords and not shelf.unsureExpanded then
		return
	end

	local worker: thread? = nil
	worker = task.defer(function()
		local savedClosed = false

		if shelf.unsureExpanded then
			local available, saved = Read.get(shelf.pluginInstance, Context.EXPANDED_KEY)
			savedClosed = available and saved == false
		end

		-- An action that saves gradients during the read makes its result old.
		while shelf.unsureRecords and shelf.alive() do
			if shelf.busy then
				task.wait()
				continue
			end

			local generation = shelf.generation
			shelf.refresh()

			if not shelf.busy and shelf.generation == generation then
				shelf.unsureRecords = false
			end
		end

		if shelf.alive() then
			shelf.footerState()
			shelf.updateSelection()
		end

		while shelf.alive() do
			-- A click on Presets is newer than the saved value and takes the mark away.
			local close = savedClosed and shelf.unsureExpanded
			if not close and upToDate(shelf) then
				break
			end

			if idle(shelf) then
				worker = nil
				shelf.expanded = shelf.expanded and not close
				shelf.rebuild()
				break
			end

			task.wait()
		end

		shelf.unsureExpanded = false
		worker = nil
	end)

	shelf.scope:addCleanup(function()
		if worker then
			task.cancel(worker)
		end
	end)
end

return SavedGradients
