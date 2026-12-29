--!strict
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Context = require(script.Parent.quickmenu.Context)
local Parts = require(script.Parent.quickmenu.Parts)
local Closing = require(script.Parent.quickmenu.Closing)
local Rows = require(script.Parent.quickmenu.Rows)
local Submenus = require(script.Parent.quickmenu.Submenus)
local NumberField = require(script.Parent.quickmenu.NumberField)
local Choices = require(script.Parent.quickmenu.Choices)
local ContextMenu = require(script.Parent.quickmenu.ContextMenu)
local Drawing = require(script.Parent.quickmenu.Drawing)
local Opening = require(script.Parent.quickmenu.Opening)
local Keyboard = require(script.Parent.quickmenu.Keyboard)
local Mouse = require(script.Parent.quickmenu.Mouse)
local Interface = require(script.Parent.quickmenu.Interface)

local Quick = {}

function Quick.new(parent: GuiObject, scope: Scope.Scope, input: Input.Input, model: any, ports: any)
	local quick = Context.new({
		parent = parent,
		scope = scope,
		input = input,
		model = model,
		ports = ports,
	})

	-- The menu and its parts
	Parts.create(quick)
	Parts.createPanels(quick)
	Closing.create(quick)

	-- Rows and submenus
	Rows.create(quick)
	Submenus.create(quick)
	NumberField.create(quick)
	Choices.create(quick)
	ContextMenu.create(quick)

	-- Drawing, keys and clicks
	Drawing.create(quick)
	Opening.create(quick)
	Keyboard.create(quick)
	Mouse.create(quick)
	return Interface.create(quick)
end

return Quick
