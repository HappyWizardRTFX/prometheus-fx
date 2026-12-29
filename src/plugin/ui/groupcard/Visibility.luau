--!strict
-- Starts and stops the card together with its page.

local Context = require(script.Parent.Context)

local Visibility = {}

-- Connects size and visibility.
function Visibility.create(card: Context.Context)
	local scope = card.scope
	local root = card.root

	card.ports.hint(card.title, "")
	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(card.render))
	local visible = root.Visible
	local function updateVisibility(nextVisible: boolean, keepPicks: boolean?)
		visible = nextVisible

		if not nextVisible then
			card.lastPress = nil
			card.closeEditors()

			if card.primaryChoice then
				card.primaryChoice.Visible = false
			end

			card.choiceTarget = nil

			if not keepPicks then
				table.clear(card.picked)
				card.anchor = nil
			end
		end

		root.Visible = nextVisible

		if nextVisible then
			card.render()
		end
	end
	card.updateVisibility = updateVisibility

	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(function()
		-- App writes render once after its synchronous state is ready.
		-- An independent property change still updates the card owner.
		if root.Visible ~= visible then
			updateVisibility(root.Visible)
		end
	end))
end

return Visibility
