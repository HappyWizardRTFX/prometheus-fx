--!strict
-- Connects a button to its left and right click.
local Gui = require(script.Parent.Parent.Gui)
local Scope = require(script.Parent.Parent.Scope)
local Draft = require(script.Parent.Parent.TextDraft)
local Action = require(script.Parent.Parent.ActionLease)
local Context = require(script.Parent.Context)

local Buttons = {}

-- Creates bindButton.
function Buttons.create(shelf: Context.Context)
	local scope = shelf.scope
	local input = shelf.input

	local ghost = Gui.frame(shelf.parent, {
		Name = "PresetDrag",
		Size = UDim2.fromOffset(80, 26),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		BackgroundTransparency = 0.3,
		Visible = false,
		Interactable = false,
		ZIndex = 38,
	})
	shelf.ghost = ghost
	scope:own(ghost)

	local function bindButton(
		button: TextButton,
		run: () -> boolean?,
		right: (() -> boolean?)?,
		owner: Scope.Scope?,
		documentAction: boolean?,
		keyboardOnly: boolean?
	)
		local owned = owner or scope
		shelf.actions[button] = Action.bind(
			button,
			owned,
			input,
			function()
				local s = shelf.getSession()

				return {
					owner = if s then Draft.owner(s) else nil,
					epoch = if s then s.epoch else 0,
					revision = if s then s.revision else 0,
					keyId = if s then s.document.id else "GradientLibrary",
				}
			end,
			function()
				return shelf.generation
			end,
			function(isRight)
				if not shelf.settleName() then
					return false
				end

				if input.active and input.state ~= "Wheel" then
					return false
				end

				if input.state == "Wheel" then
					input:finish(false)
				end

				return isRight or documentAction == false or shelf.settle()
			end,
			run,
			right,
			function(event)
				return not shelf.consumedKeys[event]
					and (button:GetAttribute("TabKey") == nil or (not input:matches(
						"renameCategory",
						event,
						nil,
						button
					) and not input:matches("moveCategory", event, "drag", button)))
					and (not keyboardOnly or event.UserInputType == Enum.UserInputType.Keyboard)
			end
		)

		if owner == shelf.rowScope then
			table.insert(shelf.rowActions, button)
		end
	end
	shelf.bindButton = bindButton
end

return Buttons
