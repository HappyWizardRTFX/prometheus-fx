--!strict
-- What the card remembers: opened rows, chosen rows and the last press.
local Scope = require(script.Parent.Parent.Scope)
local Context = require(script.Parent.Context)

local State = {}

-- Sets the starting state.
function State.create(card: Context.Context)
	local scope = card.scope

	card.primaryChoice = nil
	card.choiceTarget = nil
	card.choiceFrame = nil
	card.detailRows = {}
	card.detailScope = Scope.new()
	card.rowScope = Scope.new()
	card.preparedRows = nil
	card.rendering = false

	local queued = false
	local function queue()
		if queued or scope.destroyed then
			return
		end

		queued = true
		task.defer(function()
			queued = false

			if not scope.destroyed and card.root.Visible then
				card.render()
			end
		end)
	end
	card.queue = queue
end

-- Closes the editors that are open inside rows.
function State.createEditors(card: Context.Context)
	card.note = ""
	local opened: { [any]: any } = {}
	card.opened = opened
	card.lastOpen = nil
	card.listApi = nil

	local function closeEditor(emitter: any)
		local owner = opened[emitter]
		opened[emitter] = nil

		if owner then
			owner.destroy()
		end

		if card.lastOpen == emitter then
			card.lastOpen = nil
		end
	end
	card.closeEditor = closeEditor

	local function closeEditors()
		for emitter in opened do
			closeEditor(emitter)
		end
	end
	card.closeEditors = closeEditors

	card.scope:addCleanup(function()
		card.detailScope:destroy()
		card.rowScope:destroy()

		if card.preparedRows then
			card.preparedRows.scope:destroy()
		end

		closeEditors()
	end)
end

return State
