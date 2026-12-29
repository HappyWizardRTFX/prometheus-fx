--!strict
-- Keys while the menu is open.
local GuiService = game:GetService("GuiService")
local Context = require(script.Parent.Context)

local Keyboard = {}

local keys = { "One", "Two", "Three", "Four" }

-- Creates key.
function Keyboard.create(menu: Context.Context)
	local getMode = menu.getMode
	local model = menu.model
	local search = menu.search
	local name = menu.name
	local save = menu.save
	local cancel = menu.cancel
	local dialog = menu.dialog
	local presetRows = menu.presetRows
	local capture = menu.capture
	local canCreate = menu.canCreate

	local function key(keyName: string, modified: boolean): boolean
		if dialog.owns(menu.frame) then
			return dialog.key(keyName)
		end

		if not menu.widget.Enabled or menu.destroyed then
			return false
		end

		if menu.opened then
			if keyName == "Escape" then
				if model.draft then
					menu.suppressBlur = true
					model:cancel()

					if name:IsFocused() then
						name:ReleaseFocus(false)
					end

					menu.suppressBlur = false
					menu.refresh()
				elseif menu.subId or menu.deleteId then
					menu.subId, menu.subWire, menu.deleteId, menu.deleteWire = nil, nil, nil, nil
					menu.refresh()
				else
					menu.close()
				end

				return true
			end

			if menu.presentation == "Ring" and not modified then
				if keyName == "Up" or keyName == "PageUp" or keyName == "Down" or keyName == "PageDown" then
					local nextPage = math.clamp(
						menu.ringPage + (if keyName == "Up" or keyName == "PageUp" then -1 else 1),
						1,
						math.max(1, math.ceil(#menu.shown / 8))
					)
					if nextPage ~= menu.ringPage then
						menu.ringPage, menu.ringHover = nextPage, 0
						menu.generation += 1
						menu.refresh()
					end

					return true
				end

				if keyName == "Return" or keyName == "KeypadEnter" or keyName == "Space" then
					local item = menu.itemFor(if model.view then model.view.current else "classic")
					return item ~= nil and menu.submit(capture("Create", item.id, item.wire))
				end
			end

			local enter = keyName == "Return" or keyName == "KeypadEnter"
			if
				not modified
				and (enter or keyName == "Space")
				and not name:IsFocused()
				and not search:IsFocused()
			then
				local selected = GuiService.SelectedObject
				if selected == menu.plus then
					return menu.submit(capture("Plus"))
				end

				if selected == save and save.Visible then
					return menu.submit(capture("Save"))
				end

				if selected == cancel and cancel.Visible then
					return menu.submit(capture("Cancel"))
				end

				if menu.submenu.Visible then
					for action, control in menu.subButtons do
						if selected == control and control.Visible and control.Active then
							return menu.submit(
								capture(
									if action == "Delete" then "ConfirmDelete" else action,
									menu.subId,
									menu.subWire
								)
							)
						end
					end
				end

				for kind, control in menu.rows do
					if selected == control then
						return menu.selectMode(kind)
					end
				end

				for id, row in presetRows do
					if row.button.Visible then
						if selected == row.more and row.more.Active then
							return menu.submit(capture("More", id, row.item.wire))
						end

						if
							selected == row.button
							and row.button.Active
							and canCreate(row.item, getMode())
						then
							return menu.submit(capture("Create", id, row.item.wire))
						end
					end
				end
			end

			if enter and not modified then
				if model.draft then
					menu.submit(capture("Commit"))
				else
					local row = presetRows[menu.selectedId]
					if
						row
						and row.button.Visible
						and row.button.Active
						and canCreate(row.item, getMode())
					then
						menu.submit(capture("Create", row.id, row.item.wire))
					end
				end

				return true
			end

			if name:IsFocused() then
				return false
			end

			if not modified and (keyName == "Up" or keyName == "Down") then
				local at = 0

				for i, item in menu.shown do
					if item.id == menu.selectedId then
						at = i
						break
					end
				end

				local nextIndex =
					math.clamp(at + (if keyName == "Down" then 1 else -1), 1, math.max(1, #menu.shown))
				if menu.shown[nextIndex] then
					menu.selectedId = menu.shown[nextIndex].id
					menu.refresh()
					menu.showId(menu.selectedId)
				end

				return true
			end

			if search:IsFocused() then
				return false
			end
		end

		if modified or not (menu.opened or menu.input:inside(menu.button)) then
			return false
		end

		for i, code in keys do
			if keyName == code then
				menu.selectMode(menu.options[i].kind)
				return true
			end
		end

		if menu.opened and search.Visible and #keyName == 1 and string.match(keyName, "%a") then
			search:CaptureFocus()
			-- The native focused TextBox receives this event; never inject a character.
		end

		return false
	end
	menu.key = key
end

return Keyboard
