--!strict

-- Selection card for several emitters (final design 2026-11-11): player row,
-- then one row per emitter with a single button (eye = Solo). Left click picks
-- a layer. Double-click opens the group editor, right-click toggles inline fields.
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Context = require(script.Parent.groupcard.Context)
local Parts = require(script.Parent.groupcard.Parts)
local State = require(script.Parent.groupcard.State)
local RowData = require(script.Parent.groupcard.RowData)
local SoloButtons = require(script.Parent.groupcard.SoloButtons)
local CardButtons = require(script.Parent.groupcard.CardButtons)
local Picking = require(script.Parent.groupcard.Picking)
local RowParts = require(script.Parent.groupcard.RowParts)
local Rows = require(script.Parent.groupcard.Rows)
local RowState = require(script.Parent.groupcard.RowState)
local RowPainting = require(script.Parent.groupcard.RowPainting)
local Rendering = require(script.Parent.groupcard.Rendering)
local Visibility = require(script.Parent.groupcard.Visibility)
local ListInterface = require(script.Parent.groupcard.ListInterface)
local Interface = require(script.Parent.groupcard.Interface)

local Card = {}
Card.maxRows = Context.MAX_ROWS
Card.rowPitch = Context.ROW_PITCH

export type Skipped = Context.Skipped

export type State = Context.State

export type Ports = Context.Ports

function Card.new(parent: Instance, scope: Scope.Scope, input: Input.Input, ports: Ports)
	local card = Context.new({
		parent = parent,
		scope = scope,
		input = input,
		ports = ports,
	})

	-- The card and its state
	Parts.create(card)
	Parts.createList(card)
	State.create(card)
	State.createEditors(card)
	RowData.create(card)

	-- Buttons and rows
	SoloButtons.create(card)
	CardButtons.create(card)
	Picking.create(card)
	RowParts.create(card)
	Rows.create(card)

	-- Drawing
	RowState.create(card)
	RowPainting.create(card)
	Rendering.create(card)
	Visibility.create(card)
	ListInterface.create(card)
	return Interface.create(card)
end

return Card
