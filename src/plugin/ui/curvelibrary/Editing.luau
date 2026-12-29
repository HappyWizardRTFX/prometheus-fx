--!strict
-- Saves, duplicates, deletes and restores curves.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Presets = require(script.Parent.Parent.Parent.editor.Presets)
local Library = require(script.Parent.Parent.Parent.editor.CurveLibrary)
local CurvePreset = require(script.Parent.Parent.Parent.editor.CurvePreset)
local Context = require(script.Parent.Context)

local Editing = {}

-- Creates save, duplicate, remove and restore.
function Editing.create(library: Context.Context)
	local ports = library.ports
	local list = library.list
	local current = library.current
	local read = library.read
	local change = library.change

	local function makeData(): (CurvePreset.Data?, string?)
		local s = ports.getSession()
		if not ports.available() or not s or not s:isEditable() or not ports.settle() then
			return nil, "Open an editable numeric curve first"
		end

		if s ~= ports.getSession() then
			return nil, "The edited emitter changed"
		end

		if s.ending then
			s:settle()
		end

		return CurvePreset.capture(s.document, ports.definition())
	end
	library.makeData = makeData

	local function duplicate(data: CurvePreset.Data): string?
		local id = Library.duplicate(library.model, data)
		if id then
			return id
		end

		local canonical = CurvePreset.canonical(data)

		for _, builtin in library.model.order do
			if Presets.describe(builtin) then
				local doc = Presets.makeId(builtin, ports.definition())
				local captured = if doc then CurvePreset.capture(doc, ports.definition()) else nil
				if captured and CurvePreset.canonical(captured) == canonical then
					return builtin
				end
			end
		end

		return nil
	end
	library.duplicate = duplicate

	local function reveal(id: string)
		for _, button in library.view.templates do
			if button:GetAttribute("PresetId") == id then
				PanelScale.setCanvasPosition(
					list,
					Vector2.new(
						0,
						math.clamp(
							button.Position.Y.Offset,
							0,
							math.max(0, list.CanvasSize.Y.Offset - PanelScale.logicalSize(list).Y)
						)
					)
				)

				break
			end
		end
	end

	local function save(): boolean
		local data, problem = makeData()
		if not data then
			ports.message(problem or "Cannot save this curve")
			return false
		end

		local context = ports.context()
		if not read() or not current(context) then
			ports.message(library.rowError or "The edited emitter changed")
			return false
		end

		if duplicate(data) then
			ports.message("Already in the row")
			return false
		end

		local nextModel = Library.copy(library.model)
		local id, invalid = Library.append(nextModel, data)
		if not id then
			ports.message(invalid or "Cannot save curve")
			return false
		end

		local ok = change(nextModel, 'Saved "' .. nextModel.records[id].name .. '"', context)
		if ok then
			reveal(id)
		end

		return ok
	end
	library.save = save

	local function remove(id: string): boolean
		local context = ports.context()
		if not read() or not current(context) then
			ports.message(library.rowError or "Curve context changed")
			return false
		end

		local entry = Presets.describe(id) or library.model.records[id]
		if not entry then
			return false
		end

		local nextModel = Library.copy(library.model)
		if not Library.remove(nextModel, id) then
			return false
		end

		return change(nextModel, 'Removed "' .. entry.name .. '"', context)
	end
	library.remove = remove

	local function restore(): boolean
		local context = ports.context()
		if not read() or not current(context) then
			ports.message(library.rowError or "Curve context changed")
			return false
		end

		local nextModel = Library.copy(library.model)
		Library.restore(nextModel)
		return change(nextModel, "Default curves restored", context)
	end
	library.restore = restore
end

-- Creates undo.
function Editing.createUndo(library: Context.Context)
	local ports = library.ports
	local clearUndo = library.clearUndo

	local function undo(): boolean
		if library.sharedUndo then
			local ok = library.sharedUndo()
			if ok then
				clearUndo()
			end

			return ok
		end

		local before, expected = library.undoBefore, library.undoExpected
		if library.busy or not before or not expected then
			return false
		end

		library.busy = true

		local ok, problem = ports.patch(expected, before, function()
			return not library.closed
		end)

		library.busy = false

		if not ok then
			ports.message(problem or "Curve library Undo was not saved")
			return false
		end

		clearUndo()

		if not library.read() then
			ports.message(library.rowError or "Curve library is unavailable")
			return false
		end

		library.rebuild()
		ports.message("")
		return true
	end
	library.undo = undo
end

return Editing
