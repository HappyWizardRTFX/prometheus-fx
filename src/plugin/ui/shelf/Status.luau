--!strict
-- Messages about saving, and the list of open gradients.
local Builtins = require(script.Parent.Parent.Parent.editor.ColorPresets)
local Library = require(script.Parent.Parent.Parent.studio.ColorPresetStore)
local Read = require(script.Parent.Parent.Parent.studio.SettingsRead)
local GradientHistory = require(script.Parent.Parent.Parent.studio.GradientHistory)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Context = require(script.Parent.Context)

local Status = {}

-- Creates the functions that read the library and report problems.
function Status.create(shelf: Context.Context)
	local scope = shelf.scope
	local pluginInstance = shelf.pluginInstance
	local message = shelf.message
	local layoutPort = shelf.layoutPort
	local root = shelf.root
	local records = shelf.records

	shelf.lastSource = nil
	shelf.lastEditable = nil

	local function alive(): boolean
		return not scope.destroyed and root.Parent ~= nil
	end
	shelf.alive = alive

	local function shown(): boolean
		if not shelf.expanded or not alive() or not shelf.input.widget.Enabled then
			return false
		end

		local ancestor: Instance? = root
		while ancestor do
			if ancestor:IsA("GuiObject") and not ancestor.Visible then
				return false
			end

			ancestor = ancestor.Parent
		end

		return true
	end
	shelf.shown = shown

	local function find(id: string): Library.Preset?
		for _, record in records do
			if record.id == id then
				return record
			end
		end

		return nil
	end
	shelf.find = find

	local function refresh(): boolean
		local fresh, problem, total = Library.read(pluginInstance)
		shelf.lastSource, shelf.lastEditable = nil, nil

		if problem then
			shelf.libraryError = problem
			message.Text = problem
			return false
		end

		if shelf.libraryError then
			message.Text = ""
		end

		shelf.libraryError = nil
		shelf.totalCount = total or #fresh
		table.clear(records)

		for _, record in fresh do
			table.insert(records, record)
		end

		return true
	end
	shelf.refresh = refresh

	local savedMessage = "Gradient library saved"
	local statusTimer: thread? = nil
	local function clearSavedStatus()
		if statusTimer then
			task.cancel(statusTimer)
			statusTimer = nil
		end

		if message.Text == savedMessage then
			message.Text = ""
		end
	end

	scope:addCleanup(clearSavedStatus)

	local function status(ok: boolean, problem: string?)
		if alive() then
			clearSavedStatus()
			message.TextColor3 = Tokens.colors.statusText
			message.Text = if ok then savedMessage else problem or "Could not save gradients"

			if ok then
				statusTimer = task.delay(1.6, function()
					statusTimer = nil
					clearSavedStatus()
				end)
			end
		end
	end
	shelf.status = status

	local function applyBuiltin(index: number, variant: number?): boolean
		local preset = Builtins.builtins[index]
		local points = if preset then preset.variants[variant or 1] else nil
		return points ~= nil and shelf.apply(points)
	end
	shelf.applyBuiltin = applyBuiltin

	local function close()
		clearSavedStatus()
		shelf.closeReset()
		shelf.cancelRenameTask()
		shelf.cancelName()
		shelf.cancelTabs()
		shelf.dismissToast()

		shelf.pulse.stop()
		shelf.cancelDrag()
		shelf.generation += 1
	end
	shelf.close = close

	local journal = GradientHistory.new(pluginInstance, function(ok, problem)
		status(ok, problem)

		if alive() and ok then
			local beforeLayout, beforeRecords = Read.copy(shelf.layoutPrefs), Read.copy(records)

			if layoutPort then
				shelf.layoutPrefs = layoutPort.read()
			end

			if
				refresh()
				and (
					not Read.equal(beforeLayout, shelf.layoutPrefs) or not Read.equal(beforeRecords, records)
				)
			then
				shelf.rebuild()
			end
		end
	end, layoutPort)
	shelf.journal = journal

	scope:addCleanup(journal.close)
end

return Status
