--!strict
-- The menu, the message with Undo and the dragged copy.
local SingleActionMenu = require(script.Parent.Parent.SingleActionMenu)
local Gui = require(script.Parent.Parent.Gui)
local Context = require(script.Parent.Context)

local Parts = {}

-- Creates the parts.
function Parts.create(library: Context.Context)
	local view = library.view
	local overlays = library.overlays
	local scope = library.scope

	local shield = Gui.frame(overlays, {
		Name = "CurveRowShield",
		Size = UDim2.fromScale(1, 1),
		InputSink = Enum.InputSink.All,
		BackgroundTransparency = 1,
		Active = true,
		Visible = false,
		ZIndex = 68,
	})
	library.shield = shield

	local menu = Gui.frame(shield, {
		Name = "CurveRowMenu",
		Size = UDim2.fromOffset(196, SingleActionMenu.height),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 69,
	})
	library.menu = menu
	Gui.corner(menu, 6)
	Gui.stroke(menu, Gui.tint("border", Gui.colors.border))

	local choice = Gui.button(menu, "", {
		Name = "Action",
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		TextSize = 12,
		ZIndex = 70,
	})
	library.choice = choice

	SingleActionMenu.bind(menu, choice, scope, function()
		return true
	end)

	choice:SetAttribute("HintOnly", true)
	view.hint(choice, "Curve library action")
	library.input:addModal(shield, menu)

	local toast = Gui.frame(view.noticeHost, {
		Name = "CurveRowToast",
		Visible = false,
		Size = UDim2.fromOffset(240, 24),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		ZIndex = 65,
	})
	library.toast = toast
	Gui.corner(toast, 5)

	library.toastText = Gui.label(toast, {
		Name = "Message",
		Size = UDim2.new(1, -58, 1, 0),
		TextSize = 11,
		TextColor3 = Gui.colors.onAccent,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 66,
	})

	local undoButton = Gui.button(toast, "Undo", {
		Name = "Undo",
		Size = UDim2.fromOffset(48, 18),
		Position = UDim2.fromOffset(188, 3),
		BackgroundColor3 = Gui.tint("onAccent", Gui.colors.onAccent),
		BackgroundTransparency = 0.82,
		TextColor3 = Gui.colors.onAccent,
		Font = Enum.Font.GothamBold,
		Feedback = false,
		TextSize = 11,
		ZIndex = 66,
	})
	library.undoButton = undoButton
	undoButton.TextSize = 11
	local undoCorner = undoButton:FindFirstChildOfClass("UICorner")

	if undoCorner then
		undoCorner.CornerRadius = UDim.new(0, 4)
	end

	require(script.Parent.Parent.ButtonFeedback).attach(undoButton, scope)

	library.ghost = Gui.frame(overlays, {
		Name = "CurveRowGhost",
		Visible = false,
		Size = UDim2.fromOffset(24, 24),
		BackgroundTransparency = 1,
		ZIndex = 63,
	})

	library.marker = Gui.frame(library.list, {
		Name = "InsertionMarker",
		Visible = false,
		Size = UDim2.fromOffset(2, 24),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		ZIndex = 64,
	})
end

return Parts
