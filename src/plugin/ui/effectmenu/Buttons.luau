--!strict
-- Connects a button to what it does.
local Scope = require(script.Parent.Parent.Scope)
local Input = require(script.Parent.Parent.InputAdapter)
local Action = require(script.Parent.Parent.ActionLease)
local Context = require(script.Parent.Context)

local Buttons = {}

-- Creates bindAction.
function Buttons.create(menu: Context.Context)
	local function unfreeze()
		if menu.pressEnd then
			menu.pressEnd:Disconnect()
			menu.pressEnd = nil
		end

		menu.freeze = false

		if menu.refreshPending and not menu.destroyed then
			menu.refreshPending = false
			menu.refresh()
		end
	end
	menu.unfreeze = unfreeze

	local function hold(event: InputObject)
		unfreeze()
		menu.freeze = true

		menu.pressEnd = event:GetPropertyChangedSignal("UserInputState"):Connect(function()
			if
				event.UserInputState == Enum.UserInputState.End
				or event.UserInputState == Enum.UserInputState.Cancel
			then
				task.defer(unfreeze)
			end
		end)
	end

	local function bindAction(
		control: TextButton,
		ownScope: Scope.Scope,
		action: string,
		id: (() -> (string?, string?))?,
		accept: (() -> boolean)?
	)
		local intent: Context.Intent? = nil

		return Action.bind(
			control,
			ownScope,
			menu.input,
			function()
				return { owner = menu.owner, epoch = menu.epoch, revision = 0, keyId = action }
			end,
			function()
				return if intent and menu.current(intent) then menu.generation else -1
			end,
			function()
				if
					(accept and not accept())
					or not menu.opened
					or (menu.busy and menu.jobKind ~= "Commit")
				then
					return false
				end

				local chosen: string? = nil
				local wire: string? = nil

				if id then
					chosen, wire = id()
				end

				intent = menu.capture(action, chosen, wire)
				return true
			end,
			function()
				return if intent then menu.submit(intent) else false
			end,
			nil,
			function(event)
				if event.UserInputType == Enum.UserInputType.Keyboard then
					return false -- Enter is routed once by key(), including focused native TextBoxes.
				end

				if not Input.isPress(event.UserInputType) or Input.isButton(event, "Middle") then
					return false
				end

				hold(event)
				return true
			end
		)
	end
	menu.bindAction = bindAction
end

return Buttons
