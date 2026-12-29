--!strict
-- What Row.new returns.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Library = require(script.Parent.Parent.Parent.editor.CurveLibrary)
local CurvePreset = require(script.Parent.Parent.Parent.editor.CurvePreset)
local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(library: Context.Context)
	local input = library.input
	local ports = library.ports
	local dialog = library.dialog
	local shield = library.shield
	local closeMenu = library.closeMenu

	return {
		actions = library.actions,
		menu = library.menu,
		shield = shield,
		choice = library.choice,
		menuLease = library.menuLease,
		confirmation = dialog,
		toast = library.toast,
		undoButton = library.undoButton,
		activity = library.activity,
		press = library.press,
		move = library.move,
		finish = library.finish,
		save = library.save,
		remove = library.remove,
		restore = library.restore,
		undo = library.undo,
		openMenu = library.openMenu,

		close = function(releaseImages: boolean?)
			dialog.dismiss(library.list)

			if library.drag then
				input:finish(true)
			end

			closeMenu()
			library.clearUndo(true)

			if releaseImages ~= false then
				library.clearImages()
			end
		end,

		refresh = function()
			if library.read() then
				library.rebuild()
			end
		end,

		render = function()
			if library.shownWire ~= library.wire then
				library.rebuild()
			end

			if shield.Visible and not library.current(library.menuContext) then
				closeMenu()
			end

			library.refreshImages()
		end,

		model = function()
			return Library.copy(library.model)
		end,

		stats = function()
			local result: any = library.thumbnail.stats()
			result.collapseTask = library.collapseTask ~= nil
			result.pendingTask, result.undoTask, result.drag, result.menu =
				library.thumbnailTask ~= nil, library.undoTask ~= nil, library.drag ~= nil, shield.Visible

			return result
		end,

		key = function(key: string): boolean
			if key == "Escape" and (shield.Visible or library.drag ~= nil) then
				if library.drag then
					input:finish(true)
				end

				closeMenu()
				return true
			end

			return shield.Visible
		end,

		outside = function(event: InputObject): boolean
			if not shield.Visible then
				return library.background(event)
			end

			return library.dismissMenu(event)
		end,

		resolve = function(
			id: string,
			preserve: boolean?,
			mirrored: boolean?
		): (Types.Document?, string?, boolean?)
			local record = library.model.records[id]
			local s = ports.getSession()
			if not record or not s then
				return nil, "Saved curve no longer exists"
			end

			return CurvePreset.apply(
				record.data,
				ports.definition(),
				s:presetSource(preserve),
				preserve,
				mirrored
			)
		end,
	}
end

return Interface
