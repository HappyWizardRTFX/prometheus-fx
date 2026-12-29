--!strict
-- Saves the open gradient to the shelf.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Builtins = require(script.Parent.Parent.Parent.editor.ColorPresets)
local Library = require(script.Parent.Parent.Parent.studio.ColorPresetStore)
local Store = require(script.Parent.Parent.Parent.studio.DocumentStore)
local Gradient = require(script.Parent.Parent.Parent.Shared.curves.ColorGradient)
local Identity = require(script.Parent.Parent.Parent.editor.GradientIdentity)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Context = require(script.Parent.Context)

local Saving = {}

-- Shows whether the gradient can be saved.
function Saving.createState(shelf: Context.Context)
	local scope = shelf.scope
	local getSession = shelf.getSession
	local saveButton = shelf.saveButton
	local find = shelf.find

	local saveHovered = false
	local function saveState()
		local s = getSession()
		local source = if s then s:view().source else nil
		local points = if source and source.channels.r then Gradient.points(source) else nil
		local record = if shelf.selectedId then find(shelf.selectedId) else nil
		local state, text, color = "ready", "Save current gradient to Mine", Gui.colors.dim

		if not s or not s:isEditable() or shelf.libraryError ~= nil or shelf.busy then
			state, color = "off", Gui.colors.grid
		elseif points and record and Identity.same(record.points, points) then
			state, text, color = "saved", "Already in Mine. Click to show it.", Gui.colors.grid
		elseif shelf.totalCount >= 48 then
			state, text, color = "full", "At most 48 custom gradients.", Gui.colors.grid
		end

		local enabled = state == "ready" or state == "saved"
		saveHovered = saveHovered and enabled and saveButton.Visible
		saveButton.Active, saveButton.Interactable = enabled, enabled
		saveButton.BackgroundTransparency = if saveHovered then 0 else 1
		Icons.color(shelf.saveIcon, if saveHovered then Gui.colors.text else color)
		saveButton:SetAttribute("Hint", text)
		saveButton:SetAttribute("SaveState", state)
	end
	shelf.saveState = saveState

	scope:track(saveButton.MouseEnter:Connect(function()
		saveHovered = true
		saveState()
	end))

	scope:track(saveButton.MouseLeave:Connect(function()
		saveHovered = false
		saveState()
	end))

	shelf.updateSelection = function()
		local s = getSession()
		local source = if s then s:view().source else nil
		local editable = s ~= nil and s:isEditable()
		if source == shelf.lastSource and editable == shelf.lastEditable then
			return
		end

		shelf.lastSource, shelf.lastEditable = source, editable
		local points = if source and source.channels.r then Gradient.points(source) else nil
		local selected = if shelf.selectedId then find(shelf.selectedId) else nil
		if not selected or not points or not Identity.same(selected.points, points) then
			shelf.selectedId = nil

			for _, record in shelf.records do
				if points and Identity.same(record.points, points) then
					shelf.selectedId = record.id
					break
				end
			end
		end

		for id, button in shelf.rows do
			button.Active, button.Interactable = true, true
			local stroke = button:FindFirstChild("SelectedStroke", true) :: UIStroke
			stroke.Enabled = shelf.selectedId == id
		end

		saveState()

		for _, button in shelf.variants do
			local preset = Builtins.builtins[button:GetAttribute("Category") :: number]
			local i = button:GetAttribute("Variant") :: number
			button.Active, button.Interactable = editable, editable
			local stroke = button:FindFirstChild("SelectedStroke", true) :: UIStroke
			stroke.Enabled = preset ~= nil and points ~= nil and Identity.same(preset.variants[i], points)
		end
	end
end

-- Saves the open gradient.
function Saving.create(shelf: Context.Context)
	local message = shelf.message
	local records = shelf.records
	local alive = shelf.alive
	local refresh = shelf.refresh
	local status = shelf.status
	local styleTabs = shelf.styleTabs
	local saveState = shelf.saveState
	local flashRow = shelf.flashRow

	local function saveCurrent(): (boolean, string?)
		if shelf.busy or not alive() or not shelf.settle() then
			return false, nil
		end

		local s = shelf.getSession()
		if not s or not s:isEditable() or s.document.source.kind ~= "ColorGradient" or not refresh() then
			return false, nil
		end

		local epoch = shelf.generation
		local points = Gradient.points(s:view().source)

		for _, record in records do
			if Identity.same(record.points, points) then
				shelf.category, shelf.selectedId =
					shelf.itemTab({ id = "mine:" .. record.id, home = "mine" }, shelf.layoutPrefs), record.id

				local hidden = table.find(shelf.layoutPrefs.hidden, "mine:" .. record.id) ~= nil
				if hidden and not shelf.visibility("mine:" .. record.id, false) then
					return false, record.id
				end

				shelf.rebuild()
				styleTabs()
				message.Text = "Gradient already saved" .. (if hidden then " - shown it again." else ".")
				message.TextColor3 = Tokens.colors.okText
				flashRow(record.id)

				return false, record.id
			end
		end

		if shelf.totalCount >= 48 then
			status(false, "At most 48 custom gradients can be saved")
			return false, nil
		end

		local used: { [string]: boolean } = {}

		for _, record in records do
			used[record.name] = true
		end

		local n = 1
		while used["Gradient " .. n] do
			n += 1
		end

		local id = Store.id()
		local record = { id = id, name = "Gradient " .. n, points = points }
		shelf.busy = true
		saveState()

		local ok, problem = Library.add(shelf.pluginInstance, record)
		shelf.busy = false
		status(ok, problem)

		if ok and alive() and epoch == shelf.generation and refresh() then
			shelf.category = "mine"
			shelf.selectedId = id
			shelf.rebuild()
			styleTabs()
			flashRow(id)
		end

		saveState()
		return ok, if ok then id else nil
	end
	shelf.saveCurrent = saveCurrent

	shelf.bindButton(shelf.saveButton, function()
		return (saveCurrent())
	end, nil, shelf.scope, true)
end

return Saving
