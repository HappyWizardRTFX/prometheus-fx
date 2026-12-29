--!strict
-- The short message with an Undo button.
local Gui = require(script.Parent.Parent.Gui)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Pulse = require(script.Parent.Parent.CurvePulse)
local Context = require(script.Parent.Context)

local Toast = {}

-- Creates the message and its Undo button.
function Toast.create(shelf: Context.Context)
	local scope = shelf.scope
	local message = shelf.message
	local hint = shelf.hint
	local root = shelf.root

	shelf.mineEmpty = Gui.label(root, {
		Name = "MineEmpty",
		Position = UDim2.fromOffset(15, 50),
		Size = UDim2.new(1, -30, 0, 26),
		TextSize = 10,
		TextColor3 = Gui.colors.dim,
		TextXAlignment = Enum.TextXAlignment.Left,
		BackgroundTransparency = 1,
		Interactable = false,
		Visible = false,
	})

	local undoButton = Gui.button(message, "Undo", {
		Name = "UndoHiddenGradient",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, 40, 0, 0),
		Size = UDim2.fromOffset(36, 18),
		BackgroundTransparency = 1,
		Font = Enum.Font.GothamBold,
		TextColor3 = Gui.colors.white,
		TextSize = 10,
		Visible = false,
		ZIndex = 12,
	})
	shelf.undoButton = undoButton

	if hint then
		hint(undoButton, "Undo — Bring back the gradient you just hid.", scope)
	end

	local toastPadding = Instance.new("UIPadding")
	toastPadding.Parent = message
	shelf.toastId = nil
	local toastText: string? = nil
	shelf.undoOffer = nil
	shelf.toastGeneration = 0
	local toastDelay: thread? = nil
	local pulse = Pulse.new(root)
	shelf.pulse = pulse
	shelf.rename = nil
	shelf.consumedKeys = setmetatable({} :: { [InputObject]: boolean }, { __mode = "k" })

	shelf.settleName = function()
		return true
	end

	shelf.cancelName = function() end
	shelf.cancelRenameTask = function() end
	shelf.cancelTabs = function() end

	local function clearToast()
		toastText = nil
		shelf.toastId = nil
		shelf.undoOffer = nil
		undoButton.Visible = false
		toastPadding.PaddingRight = UDim.new()

		if toastDelay then
			pcall(task.cancel, toastDelay)
			toastDelay = nil
		end
	end
	shelf.clearToast = clearToast

	local function dismissToast()
		local ownsText = message.Text == toastText
		clearToast()

		if ownsText then
			message.Text = ""
		end
	end
	shelf.dismissToast = dismissToast

	local function showToast(id: string, text: string?, offer: any?)
		clearToast()
		shelf.toastId = id
		shelf.undoOffer = offer
		shelf.toastGeneration = shelf.generation
		undoButton.Visible = true
		toastPadding.PaddingRight = UDim.new(0, 40)

		local finalText = text or "Gradient hidden"
		toastText = finalText
		message.Text = finalText
		message.TextColor3 = Gui.colors.muted
		Gui.textMinimum(message, 3)

		toastDelay = task.delay(Tokens.timing.toast, function()
			if scope.destroyed then
				return
			end

			toastDelay = nil

			if message.Text == toastText then
				dismissToast()
			elseif shelf.toastGeneration == shelf.generation then
				clearToast()
			end
		end)
	end
	shelf.showToast = showToast

	scope:addCleanup(function()
		clearToast()
		pulse.stop()
	end)
end

return Toast
