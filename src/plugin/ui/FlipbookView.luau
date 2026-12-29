--!strict
local Input = require(script.Parent.InputAdapter)
local Scope = require(script.Parent.Scope)
local Context = require(script.Parent.flipbook.Context)
local State = require(script.Parent.flipbook.State)
local Canvas = require(script.Parent.flipbook.Canvas)
local Playing = require(script.Parent.flipbook.Playing)
local Menu = require(script.Parent.flipbook.Menu)
local Tiles = require(script.Parent.flipbook.Tiles)
local Fields = require(script.Parent.flipbook.Fields)
local Opening = require(script.Parent.flipbook.Opening)
local QuickCommands = require(script.Parent.flipbook.QuickCommands)
local Buttons = require(script.Parent.flipbook.Buttons)
local Interface = require(script.Parent.flipbook.Interface)

export type Record = Context.Record

type Ports = Context.Ports

local View = {}

function View.new(canvas: Frame, scope: Scope.Scope, input: Input.Input, ports: Ports)
	local flip = Context.new({
		canvas = canvas,
		scope = scope,
		input = input,
		ports = ports,
	})

	-- The preview
	State.create(flip)
	Canvas.create(flip)
	Playing.create(flip)

	-- The menu
	Menu.create(flip)
	Tiles.create(flip)
	Tiles.createSelection(flip)
	Fields.createField(flip)
	Fields.create(flip)
	Opening.create(flip)

	-- Commands
	QuickCommands.create(flip)
	Buttons.create(flip)
	return Interface.create(flip)
end

return View
