--!strict
-- The button that opens the menu.
local Input = require(script.Parent.Parent.InputAdapter)
local Action = require(script.Parent.Parent.ActionLease)
local Context = require(script.Parent.Context)

local LauncherButton = {}

-- Connects the button.
function LauncherButton.create(menu: Context.Context)
	local scope = menu.scope
	local input = menu.input
	local config = menu.config
	local model = menu.model
	local host = menu.host
	local open = menu.open

	local spendLeftClick = false
	menu.newLease = Action.bind(menu.button, scope, input, function()
		return { owner = menu.owner, epoch = menu.epoch, revision = 0 }
	end, function()
		return menu.generation
	end, function()
		return not menu.busy
	end, function()
		-- Physical Left presses are handled on InputBegan (hold-drag-release or click-stay-open).
		if spendLeftClick then
			spendLeftClick = false
			return true
		end

		if menu.opened then
			menu.close()
		else
			open()
		end

		return true
	end, function()
		-- RMB opens on press for the hold-and-release gesture.
		return true
	end, function(event)
		return not input:matches("repeatNew", event, nil, menu.button)
	end)

	local function press(event: InputObject, anchorPoint: Vector2?)
		if input:matches("repeatNew", event, nil, menu.button) then
			if not input:isBlocked(event, menu.button) then
				menu.createLast()
			end

			return
		end

		-- Both List and Ring support hold-drag-release on whichever button opens them;
		-- a stationary click on List keeps it open, while a stationary click on Ring cancels.
		local leftMode, right = "List", "Ring"

		if config.newMenus then
			leftMode, right = config.newMenus()
		end

		local isLeft = Input.isButton(event, "Left")
		if
			not (isLeft or Input.isButton(event, "Right"))
			or input:isBlocked(event, menu.button)
			or event.UserInputState == Enum.UserInputState.End
			or event.UserInputState == Enum.UserInputState.Cancel
		then
			return
		end

		local mode = if isLeft then leftMode else right
		if mode == "Off" then
			return
		end

		if isLeft then
			spendLeftClick = true
		end

		if menu.opened then
			menu.close()
			return
		end

		local start = input:position(host)
		local targetAnchor = if mode == "Ring" then (anchorPoint or start) else anchorPoint
		open(nil, targetAnchor, mode, true, function()
			if
				event.UserInputState == Enum.UserInputState.End
				or event.UserInputState == Enum.UserInputState.Cancel
			then
				return false
			end

			local hasSignal, changedSignal = pcall(function()
				return (event :: any):GetPropertyChangedSignal("UserInputState")
			end)
			if not hasSignal or not changedSignal then
				if mode == "List" then
					menu.holdMode = false
					return true
				end

				return false
			end

			local ownEpoch = menu.epoch
			local ownConnection: RBXScriptConnection? = nil
			ownConnection = changedSignal:Connect(function()
				if not menu.opened or ownEpoch ~= menu.epoch or menu.held ~= ownConnection then
					return
				end

				local cancelled = event.UserInputState == Enum.UserInputState.Cancel
				if cancelled or event.UserInputState == Enum.UserInputState.End then
					if ownConnection then
						ownConnection:Disconnect()
					end

					menu.held = nil
					local point = input:position(host)
					local stationary = (point - start).Magnitude < 4
					if menu.presentation == "List" and not cancelled and stationary then
						menu.holdMode = false
						menu.holdBinder = nil
						menu.refresh()

						return
					end

					menu.releaseAt(point, cancelled or (menu.presentation == "Ring" and stationary))
				end
			end)

			menu.held = ownConnection
			return true
		end)
	end
	menu.press = press

	scope:track(menu.button.InputBegan:Connect(press))

	-- The MMB hint names the current preset and live button bindings; refresh on hover.
	scope:track(menu.button.MouseEnter:Connect(function()
		if not menu.destroyed and not menu.busy and not model.busy then
			if not model.view then
				model:refresh()
			end

			menu.refresh()
		end
	end))
end

return LauncherButton
