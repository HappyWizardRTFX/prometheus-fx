--!strict
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Context = require(script.Parent.curvelibrary.Context)
local State = require(script.Parent.curvelibrary.State)
local Parts = require(script.Parent.curvelibrary.Parts)
local Messages = require(script.Parent.curvelibrary.Messages)
local Storage = require(script.Parent.curvelibrary.Storage)
local Editing = require(script.Parent.curvelibrary.Editing)
local CardMenu = require(script.Parent.curvelibrary.CardMenu)
local Dragging = require(script.Parent.curvelibrary.Dragging)
local Pressing = require(script.Parent.curvelibrary.Pressing)
local Drawing = require(script.Parent.curvelibrary.Drawing)
local Connecting = require(script.Parent.curvelibrary.Connecting)
local Interface = require(script.Parent.curvelibrary.Interface)

local Row = {}

export type Ports = Context.Ports

function Row.new(view: any, overlays: Frame, input: Input.Input, scope: Scope.Scope, ports: Ports)
	local library = Context.new({
		view = view,
		overlays = overlays,
		input = input,
		scope = scope,
		ports = ports,
	})

	-- The row
	State.create(library)
	Parts.create(library)
	Messages.createMenuClosing(library)
	Messages.create(library)

	-- Saved curves
	Storage.create(library)
	Editing.create(library)
	Editing.createUndo(library)
	CardMenu.create(library)

	-- Dragging and drawing
	Dragging.create(library)
	Pressing.create(library)
	Drawing.create(library)
	Drawing.createRebuild(library)
	Connecting.create(library)
	return Interface.create(library)
end

return Row
