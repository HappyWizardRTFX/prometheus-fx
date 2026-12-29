--!strict
-- The menu of the right click: add, remove and move.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Context = require(script.Parent.Context)

local ContextMenu = {}

local reasons = {
	Number = "Numbers can't be added.",
	Slider = "Sliders can't be added.",
	Label = "Labels can't be added.",
	Image = "Pictures can't be added.",
	Drag = "Drag handles can't be added.",
	Text = "Text fields can't be added",
	Helper = "Settings helpers can't be added.",
	SessionImage = "Session images cannot be saved as favorites.",
	EmitterTrack = "This control applies to a specific emitter or track.",
}

-- Creates contextMenu.
function ContextMenu.create(quick: Context.Context)
	local model = quick.model
	local ports = quick.ports
	local registry = quick.registry
	local clearSubmenus = quick.clearSubmenus

	quick.contextMenu = function(binding, point, record, picked)
		clearSubmenus()

		if not record then
			quick.main.root.Visible = false
		end

		local command = registry:lookup(binding.id)
		local title = if record then record.title else binding.title
		local entries: { any } = {}
		local function change(value, index)
			local existing = index or model:contains(binding.id, value)
			local label = if command then registry:title(binding.id, value) or title else title
			local name = if existing then "Remove from Quick Favorites" else "Add to Quick Favorites"

			if not record and command and command.kind == "choice" then
				if value ~= nil then
					local optionTitle = label

					for _, option in (command.options or {}) :: { Registry.Option } do
						if option.value == value then
							optionTitle = option.title
							break
						end
					end

					name = (if existing then "Remove “" else "Add “")
						.. optionTitle
						.. "” "
						.. (if existing then "from" else "to")
						.. " Quick Favorites"
				elseif binding.value ~= nil then
					name = (if existing then "Remove all " else "Add all ") .. command.title .. " options"
				end
			end

			table.insert(entries, {
				title = name,
				plain = true,
				allowed = not model.readOnly,
				icon = if record or (value == nil and binding.value ~= nil)
					then nil
					else if existing then "FavoriteStarFilled" else "FavoriteStar",
				run = function()
					local applied = if existing then model:remove(existing) else model:add(binding.id, value)
					if applied then
						ports.notice(
							(
								if existing
									then "Removed from Quick Favorites: "
									else "Added to Quick Favorites: "
							) .. label,
							true,
							point
						)
					elseif model.message then
						ports.notice(model.message, false, point)
					end

					if record then
						clearSubmenus()
						quick.redraw()
					else
						quick.close()
					end
				end,
			})
		end

		if not record and not binding.eligible then
			table.insert(entries, {
				title = binding.reason or reasons[binding.role] or "This button can't be added yet.",
				plain = true,
				allowed = false,
			})
		else
			change(binding.value, if record then record.index else nil)

			if not record and command and command.kind == "choice" and binding.value ~= nil then
				change(nil)
			end
		end

		local key = quick.fixedKey(command)
		if key then
			local chord = quick.keyText(command)
			table.insert(entries, {
				title = if chord ~= "" then "Change key · " .. chord .. "…" else "Assign key…",
				plain = true,

				run = function()
					quick.close()
					ports.shortcut(command, binding.value)
				end,
			})
		end

		if not record and ports.contextOptions then
			for _, option in ports.contextOptions(binding, picked) do
				local invoke = option.run
				option.run = function()
					quick.close()
					invoke()
				end

				table.insert(entries, option)
			end
		end

		quick.menu(if record then quick.item else quick.source, point, title, entries, quick.contextScope)
	end
end

return ContextMenu
