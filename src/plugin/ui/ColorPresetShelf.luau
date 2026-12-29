--!strict
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Types = require(script.Parent.Parent.Shared.Types)
local PresetLayout = require(script.Parent.Parent.editor.PresetLayout)
local Context = require(script.Parent.shelf.Context)
local Parts = require(script.Parent.shelf.Parts)
local SavedGradients = require(script.Parent.shelf.SavedGradients)
local Header = require(script.Parent.shelf.Header)
local Toast = require(script.Parent.shelf.Toast)
local Buttons = require(script.Parent.shelf.Buttons)
local Status = require(script.Parent.shelf.Status)
local TabLayout = require(script.Parent.shelf.TabLayout)
local Catalog = require(script.Parent.shelf.Catalog)
local Removing = require(script.Parent.shelf.Removing)
local Dragging = require(script.Parent.shelf.Dragging)
local Saving = require(script.Parent.shelf.Saving)
local Tiles = require(script.Parent.shelf.Tiles)
local Tabs = require(script.Parent.shelf.Tabs)
local TabNames = require(script.Parent.shelf.TabNames)
local Interface = require(script.Parent.shelf.Interface)

local Shelf = {}
Shelf.expandedKey = Context.EXPANDED_KEY

function Shelf.new(
	parent: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	pluginInstance: Plugin,
	getSession: () -> Session.Session?,
	apply: ({ Types.ColorPoint }) -> boolean,
	settle: () -> boolean,
	message: TextLabel,
	hint: ((TextButton, string, Scope.Scope?) -> ())?,
	layoutPort: PresetLayout.Port?
)
	local shelf = Context.new({
		parent = parent,
		scope = scope,
		input = input,
		pluginInstance = pluginInstance,
		getSession = getSession,
		apply = apply,
		settle = settle,
		message = message,
		hint = hint,
		layoutPort = layoutPort,
	})

	-- The shelf and its parts
	Parts.create(shelf)
	SavedGradients.create(shelf)
	Header.create(shelf)
	Toast.create(shelf)
	Buttons.create(shelf)
	Status.create(shelf)
	TabLayout.create(shelf)

	-- Changing the shelf
	Catalog.create(shelf)
	Removing.create(shelf)
	Removing.createDelete(shelf)
	Removing.connect(shelf)
	Dragging.create(shelf)
	Dragging.connect(shelf)
	Saving.createState(shelf)

	-- Drawing the shelf
	Tiles.create(shelf)
	Saving.create(shelf)
	Tiles.createRebuild(shelf)
	Tabs.create(shelf)
	TabNames.create(shelf)
	Tabs.createKeys(shelf)
	Tabs.createPress(shelf)
	Tabs.createButtons(shelf)
	SavedGradients.confirm(shelf)
	return Interface.create(shelf)
end

return Shelf
