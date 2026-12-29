--!strict
local Context = require(script.Parent.isolation.Context)
local State = require(script.Parent.isolation.State)
local Status = require(script.Parent.isolation.Status)
local Watching = require(script.Parent.isolation.Watching)
local Writing = require(script.Parent.isolation.Writing)
local Choosing = require(script.Parent.isolation.Choosing)
local Releasing = require(script.Parent.isolation.Releasing)
local Synchronizing = require(script.Parent.isolation.Synchronizing)
local Transactions = require(script.Parent.isolation.Transactions)
local Recovery = require(script.Parent.isolation.Recovery)
local Additions = require(script.Parent.isolation.Additions)
local UndoHistory = require(script.Parent.isolation.UndoHistory)
local Interface = require(script.Parent.isolation.Interface)

-- Editor preview mutates the DataModel. Portable markers survive reload/save/clone.

local Isolation = { noOtherEmitters = Context.NO_OTHER_EMITTERS }

export type Transactions = Context.Transactions

type Mask = Context.Mask

type State = Context.State

function Isolation.new(
	root: Instance,
	changed: ((boolean) -> ())?,
	transactions: Transactions?,
	options: { owner: number?, recoveryRoot: Instance?, explorerNames: boolean? }?
)
	local solo = Context.new({
		root = root,
		changed = changed,
		transactions = transactions,
		options = options,
	})

	-- State
	State.create(solo)
	Status.create(solo)
	Watching.create(solo)
	Writing.create(solo)
	Choosing.createReads(solo)

	-- Muting and giving back
	Releasing.create(solo)
	Synchronizing.createBaseline(solo)
	Synchronizing.create(solo)
	Transactions.create(solo)
	Choosing.create(solo)

	-- Recovery, new emitters and Undo
	Recovery.create(solo)
	Recovery.createRestore(solo)
	Additions.createEnroll(solo)
	UndoHistory.create(solo)
	Additions.create(solo)
	return Interface.create(solo)
end

return Isolation
