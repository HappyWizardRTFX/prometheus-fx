--!strict
-- What the row shows now.
local Confirm = require(script.Parent.Parent.ConfirmDialog)
local Library = require(script.Parent.Parent.Parent.editor.CurveLibrary)
local Thumbnail = require(script.Parent.Parent.CurveThumbnail)
local Context = require(script.Parent.Context)

local State = {}

-- Sets the starting state.
function State.create(library: Context.Context)
	library.list = library.view.templateRoot
	library.dialog = Confirm.get(library.input)
	library.model = Library.defaults()
	library.wire, library.generation, library.busy, library.closed = "", 0, false, false
	library.shownWire, library.menuGeneration = "", 0
	library.readable = false
	library.rowError = nil
	library.actions = {}
	library.bound = {}
	library.buttonActions = {}

	library.thumbnail = Thumbnail.new(library.scope, library.ports.createThumbnail)
	library.thumbnailTask = nil
	library.thumbnailsAgain = false
	library.menuContext = nil
	library.menuAction = nil
	library.menuAnchor = Vector2.zero
	library.undoBefore = nil
	library.undoExpected = nil
	library.undoTask = nil
	library.sharedUndo = nil

	library.drag = nil
end

return State
