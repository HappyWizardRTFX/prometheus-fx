--!strict
-- Keys while the menu is open.
local Scale = require(script.Parent.Parent.PanelScale)
local Shortcuts = require(script.Parent.Parent.Parent.editor.ShortcutController)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Keyboard = {}

-- Creates key.
function Keyboard.create(quick: Context.Context)
	local ports = quick.ports
	local source = quick.source
	local item = quick.item
	local choices = quick.choices
	local body = quick.body

	local function key(name, shift, control, alt)
		if
			Shortcuts.chord(name, shift, control, alt) == ports.bindings().OpenQuickMenu
			and not ports.typing()
		then
			if quick.opened then
				quick.close()
				return true
			end

			return quick.open()
		end

		if not quick.opened then
			return false
		end

		if quick.numberEdit then
			if name == "Escape" then
				quick.clearChoices()
			elseif name == "Return" or name == "KeypadEnter" then
				quick.numberEdit.submit(true)
			end

			return true
		end

		if name == "Escape" then
			quick.close()
			return true
		end

		local current = if source.root.Visible
			then source
			elseif item.root.Visible then item
			elseif choices.root.Visible then choices
			else nil
		if current then
			if name == "Left" and current == choices then
				quick.clearSubmenus()
				return true
			end

			if name == "Up" or name == "Down" then
				local step = if name == "Up" then -1 else 1
				local index = if current.active == 0 and step == -1
					then #current.entries
					else current.active + step
				while current.entries[index] and current.entries[index].allowed == false do
					index += step
				end

				if current.entries[index] then
					if current.buttons[current.active] then
						current.buttons[current.active].BackgroundTransparency = 1
					end

					current.buttons[index].BackgroundTransparency = 0
					current.active = index
					local top = (index - 1) * Helpers.rowHeight
					local scroller = current.scroll
					local offset, height = Scale.canvasPosition(scroller).Y, Scale.logicalSize(scroller).Y
					if top < offset or top + Helpers.rowHeight > offset + height then
						Scale.setCanvasPosition(
							scroller,
							Vector2.new(0, if top < offset then top else top + Helpers.rowHeight - height)
						)
					end
				end
			elseif name == "Return" or name == "KeypadEnter" then
				local entry = current.entries[if current.active == 0 then 1 else current.active]
				if entry and entry.allowed ~= false and entry.run then
					entry.run()
				end
			end

			return true
		end

		if name == "Up" or name == "Down" then
			local delta = if name == "Up" then -1 else 1
			local index = if quick.selected == 0 and delta == -1 then #quick.rows else quick.selected + delta
			while quick.rows[index] and not quick.rows[index].allowed do
				index += delta
			end

			if quick.rows[index] then
				quick.selected = index
				local y = Helpers.rowHeight * (index - 1)
				local offset, height = Scale.canvasPosition(body).Y, Scale.logicalSize(body).Y
				if y < offset or y + Helpers.rowHeight > offset + height then
					Scale.setCanvasPosition(
						body,
						Vector2.new(0, if y < offset then y else y + Helpers.rowHeight - height)
					)
				end

				quick.windowFirst = -1
				quick.redraw()
			end
		elseif name == "Return" or name == "KeypadEnter" or name == "Right" then
			local index = quick.selected
			if index == 0 then
				for i, candidate in quick.rows do
					if candidate.allowed then
						index = i
						break
					end
				end
			end

			local data = quick.rows[index]
			if data and (name ~= "Right" or data.submenu or (data.command and data.command.numberEdit)) then
				quick.choose(data)
			end
		end

		return true
	end
	quick.key = key
end

return Keyboard
