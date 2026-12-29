--!strict
-- What Menu.new returns.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(menu: Context.Context)
	local glyphs = menu.glyphs
	local search = menu.search
	local name = menu.name
	local presetRows = menu.presetRows

	return {
		press = menu.press,
		button = menu.button,
		newLease = menu.newLease,
		confirmation = menu.dialog,
		frame = menu.frame,
		shield = menu.shield,

		railIcons = function(pixels: number)
			if menu.anchor then
				return
			end

			for _, op in menu.options do
				local old = glyphs[op.kind]
				if
					old.Size ~= UDim2.fromOffset(pixels, pixels)
					or op.kind == "Emitter" and old:GetAttribute("PFXIconKind") ~= "New"
				then
					local visible = old.Visible
					old:Destroy()

					local replacement = Icons.mount(
						menu.button,
						if op.kind == "Emitter" then "New" else "Create" .. op.kind,
						Gui.colors.muted,
						pixels
					)
					replacement.Visible = visible

					glyphs[op.kind] = replacement
				end
			end
		end,

		rows = menu.rows,
		notice = menu.notice,
		open = menu.open,
		close = menu.close,
		refresh = menu.refresh,
		key = menu.key,
		selectMode = menu.selectMode,
		pointPreset = menu.pointPreset,
		ringPoint = menu.ringPoint,

		ring = function()
			return menu.ring
		end,

		wheel = menu.wheel,
		releaseAt = menu.releaseAt,
		createLast = menu.createLast,

		openPoint = function()
			return menu.openPoint
		end,

		presetRows = presetRows,
		search = search,
		name = name,
		plus = menu.plus,
		save = menu.save,
		cancel = menu.cancel,
		list = menu.list,
		body = menu.body,
		editor = menu.editor,
		submenu = menu.submenu,
		subButtons = menu.subButtons,
		pictures = menu.pictures,
		title = menu.title,
		caption = menu.caption,
		capture = menu.capture,
		perform = menu.perform,
		submit = menu.submit,
		updatePictures = menu.updatePictures,

		canCreateAt = function(id: string, point: Vector2): boolean
			local row = presetRows[id]
			return row ~= nil and menu.canCreateAt(row, point)
		end,

		isBusy = function()
			return menu.busy
		end,

		typing = function()
			return menu.opened and (name:IsFocused() or search:IsFocused())
		end,

		isOpen = function()
			return menu.opened
		end,
	}
end

return Interface
