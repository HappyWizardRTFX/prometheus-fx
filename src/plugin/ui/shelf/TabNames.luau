--!strict
-- Renames a tab.
local Gui = require(script.Parent.Parent.Gui)
local Scope = require(script.Parent.Parent.Scope)
local Read = require(script.Parent.Parent.Parent.studio.SettingsRead)
local Draft = require(script.Parent.Parent.TextDraft)
local Context = require(script.Parent.Context)

local TabNames = {}

-- Renames a tab in place.
function TabNames.create(shelf: Context.Context)
	local getSession = shelf.getSession
	local shown = shelf.shown
	local saveLayout = shelf.saveLayout

	shelf.tabDrag = nil

	local function sameContext(state: any): boolean
		local s = getSession()

		return shown()
			and s ~= nil
			and Draft.owner(s) == state.owner
			and s.epoch == state.epoch
			and (state.library or s.revision == state.revision)
			and shelf.generation == state.generation
	end
	shelf.sameContext = sameContext

	shelf.cancelName = function()
		local state = shelf.rename
		shelf.rename = nil

		if state then
			state.scope:destroy()
		end
	end

	shelf.settleName = function(): boolean
		local state = shelf.rename
		if not state then
			return true
		end

		if state.saving then
			return false
		end

		if not sameContext(state) then
			shelf.cancelName()
			return false
		end

		local text = state.field.Text
		if not utf8.len(text) then
			shelf.message.Text = "Enter a valid tab name"
			return false
		end

		if #text > 24 then
			local length = 24
			while length > 0 and not utf8.len(string.sub(text, 1, length)) do
				length -= 1
			end

			text = string.sub(text, 1, length)
		end

		local after = Read.copy(state.layout)
		after.categoryNames = after.categoryNames or {}
		after.categoryNames[state.key] = if text == "" then nil else text
		state.saving = true
		local ok = saveLayout(after, state.layout, true)

		state.saving = false
		if shelf.rename == state and ok then
			shelf.cancelName()
		end

		local port = shelf.layoutPort
		local renamedTab: string = state.key
		local beforeName = (state.layout.categoryNames or {})[renamedTab]
		local afterName = after.categoryNames[renamedTab]
		if ok and port and port.record and beforeName ~= afterName then
			local function replay(expected: string?, restored: string?): boolean
				local fresh = if port.refresh then port.refresh() else port.read()
				if not fresh or (fresh.categoryNames or {})[renamedTab] ~= expected then
					return false
				end

				local nextLayout = Read.copy(fresh)
				nextLayout.categoryNames = nextLayout.categoryNames or {}
				nextLayout.categoryNames[renamedTab] = restored

				local changed = saveLayout(nextLayout, fresh, true)
				return changed
			end

			port.record("Rename gradient category", function()
				return replay(afterName, beforeName)
			end, function()
				return replay(beforeName, afterName)
			end)
		end

		return ok
	end

	local function beginTabRename(tabKey: string): boolean
		if
			shelf.busy
			or not shown()
			or not shelf.categoryKey(tabKey)
			or shelf.input.active
			or not shelf.settleName()
		then
			return false
		end

		local s = getSession()
		if not s then
			return false
		end

		local epoch = shelf.generation
		local prefs = shelf.currentLayout()
		if not prefs or not shown() or epoch ~= shelf.generation or s ~= getSession() then
			return false
		end

		local button: TextButton? = nil

		for _, candidate in shelf.categories do
			if candidate:GetAttribute("TabKey") == tabKey then
				button = candidate
			end
		end

		if not button then
			return false
		end

		local owned = Scope.new()
		local field = Gui.textbox(button, {
			Name = "RenameCategory",
			Size = UDim2.fromScale(1, 1),
			TextSize = 10,
			Text = button.Text,
			TextTruncate = Enum.TextTruncate.AtEnd,
			ZIndex = button.ZIndex + 4,
		})
		owned:own(field)

		shelf.rename = {
			library = true,
			key = tabKey,
			field = field,
			scope = owned,
			owner = Draft.owner(s),
			epoch = s.epoch,
			revision = s.revision,
			generation = shelf.generation,
			layout = prefs,
			saving = false,
		}

		owned:track(field.InputBegan:Connect(function(event)
			shelf.nameKey(event)
		end))

		owned:track(field.FocusLost:Connect(function(_, cause)
			if cause and cause.UserInputType == Enum.UserInputType.Keyboard and shelf.nameKey(cause) then
				return
			end

			shelf.settleName()
		end))

		field:CaptureFocus()
		return true
	end
	shelf.beginTabRename = beginTabRename
end

return TabNames
