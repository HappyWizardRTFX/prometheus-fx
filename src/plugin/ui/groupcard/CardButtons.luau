--!strict
-- What the buttons of the card do.
local Action = require(script.Parent.Parent.ActionLease)
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Context = require(script.Parent.Context)

local CardButtons = {}

-- Connects the buttons.
function CardButtons.create(card: Context.Context)
	local scope = card.scope
	local input = card.input
	local ports = card.ports
	local buttons = card.buttons
	local actions = card.actions

	for id, button in buttons do
		if id ~= "soloAll" then
			Registry.tag(button, "Emitter.Transport." .. id)
		else
			local registry = Registry.of(button)
			if registry then
				registry:exclude(button, "Solo all", "EmitterTrack")
			end
		end

		actions[id] = Action.bind(button, scope, input, ports.context, ports.generation, function()
			return id == "stop" or ports.settle()
		end, function()
			if id == "emit" then
				return ports.emit()
			elseif id == "stop" then
				ports.stop()
				return true
			elseif id == "replay" then
				return ports.replay(not ports.state().replay)
			end

			local apply = ports.soloAll
			local eligible = {}
			local on, hasEligible = card.soloAllState(eligible)
			if not apply or not hasEligible then
				return false
			end

			local ok, failure = apply(eligible, not on)
			card.note = if ok then "" else failure
			card.render()

			return ok
		end, if id == "soloAll" then card.clearSolo else nil)
	end

	ports.hint(
		buttons.emit,
		"Emit the highlighted emitters, or the whole Explorer selection when none are highlighted"
	)

	ports.hint(buttons.stop, "Stop preview and cancel Loop. Existing particles keep their Roblox lifetime.")
	ports.hint(buttons.replay, "Loop: replay after all particles finish, with a 0.5 s gap")
	ports.hint(buttons.soloAll, "Solo all: turn on every eye in this list. Right-click: clear Solo for all")

	actions.details = Action.bind(card.problem, scope, input, ports.context, ports.generation, function()
		return true
	end, function()
		card.expanded = not card.expanded
		card.detailsKey = nil
		card.render()

		return true
	end)
end

return CardButtons
