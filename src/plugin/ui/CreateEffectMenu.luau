--!strict
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Context = require(script.Parent.effectmenu.Context)
local Parts = require(script.Parent.effectmenu.Parts)
local NameEditor = require(script.Parent.effectmenu.NameEditor)
local Submenu = require(script.Parent.effectmenu.Submenu)
local State = require(script.Parent.effectmenu.State)
local PicturePass = require(script.Parent.effectmenu.PicturePass)
local Intents = require(script.Parent.effectmenu.Intents)
local Buttons = require(script.Parent.effectmenu.Buttons)
local PresetRows = require(script.Parent.effectmenu.PresetRows)
local SubmenuPlacement = require(script.Parent.effectmenu.SubmenuPlacement)
local Refreshing = require(script.Parent.effectmenu.Refreshing)
local Opening = require(script.Parent.effectmenu.Opening)
local Performing = require(script.Parent.effectmenu.Performing)
local KindButtons = require(script.Parent.effectmenu.KindButtons)
local Pointing = require(script.Parent.effectmenu.Pointing)
local Ring = require(script.Parent.effectmenu.Ring)
local RingDrawing = require(script.Parent.effectmenu.RingDrawing)
local LauncherButton = require(script.Parent.effectmenu.LauncherButton)
local Typing = require(script.Parent.effectmenu.Typing)
local Keyboard = require(script.Parent.effectmenu.Keyboard)
local Outside = require(script.Parent.effectmenu.Outside)
local Interface = require(script.Parent.effectmenu.Interface)

local Menu = {}

export type Option = Context.Option

export type Config = Context.Config

function Menu.placement(
	size: Vector2,
	anchor: Vector2,
	anchorSize: Vector2,
	height: number
): (Vector2, Vector2)
	local width = math.max(1, math.min(240, size.X - 8))
	local actualHeight = math.max(1, math.min(height, size.Y - 8))
	local maxY = math.max(4, size.Y - actualHeight - 4)
	local above = anchor.Y - actualHeight - 4
	local below = anchor.Y + math.max(28, anchorSize.Y) + 4
	local y = if above >= 4
		then above
		elseif below <= maxY then below
		elseif anchor.Y < size.Y / 2 then maxY
		else 4

	return Vector2.new(math.clamp(anchor.X, 4, math.max(4, size.X - width - 4)), math.clamp(y, 4, maxY)),
		Vector2.new(width, actualHeight)
end

function Menu.new(
	widget: DockWidgetPluginGui,
	rail: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	options: { Option },
	hint: (TextButton, string) -> (),
	available: (string) -> (boolean, string),
	_activate: (string) -> (),
	beforeOpen: () -> (),
	getMode: () -> string,
	setMode: (string) -> (),
	anchor: TextButton?,
	config: Config
)
	local menu = Context.new({
		widget = widget,
		rail = rail,
		scope = scope,
		input = input,
		options = options,
		hint = hint,
		available = available,
		beforeOpen = beforeOpen,
		getMode = getMode,
		setMode = setMode,
		anchor = anchor,
		config = config,
	})

	-- The menu and its parts
	Parts.create(menu)
	NameEditor.create(menu)
	Parts.createList(menu)
	Submenu.create(menu)
	State.create(menu)
	PicturePass.createPreload(menu)

	-- Presets
	Intents.create(menu)
	PicturePass.create(menu)
	Buttons.create(menu)
	PresetRows.create(menu)
	SubmenuPlacement.create(menu)
	Refreshing.create(menu)

	-- Opening the menu and using it
	Opening.create(menu)
	Performing.create(menu)
	Performing.createSubmit(menu)
	KindButtons.create(menu)

	-- The ring and the button that opens it
	Pointing.create(menu)
	Ring.create(menu)
	RingDrawing.create(menu)
	Ring.createRelease(menu)
	LauncherButton.create(menu)

	-- Typing, keys and closing
	Typing.create(menu)
	Keyboard.create(menu)
	Outside.create(menu)
	Outside.connect(menu)
	return Interface.create(menu)
end

return Menu
