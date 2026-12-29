--!strict
-- The frames, buttons and labels of the card.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Tokens = require(script.Parent.Parent.DesignTokens).colors
local Playing = require(script.Parent.Parent.PreviewPlaying)
local Feedback = require(script.Parent.Parent.ButtonFeedback)
local Context = require(script.Parent.Context)

local Parts = {}

-- Creates the title and the buttons.
function Parts.create(card: Context.Context)
	local root = Gui.frame(card.parent, {
		Name = "GroupPreview",
		Active = true,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		Visible = false,
	})
	card.root = root

	local viewport = Gui.scroller(root, {
		Name = "Card",
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		BackgroundTransparency = 0,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(),
		Size = UDim2.fromOffset(420, 160),
		ClipsDescendants = true,
	})
	card.viewport = viewport
	Gui.corner(viewport, 6)

	card.playing = Playing.new(viewport)
	card.title = Gui.label(viewport, {
		Name = "SelectionName",
		TextSize = 14,
		FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.SemiBold),
		RichText = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	local secondary = Gui.colors.groupSecondary
	card.secondary = secondary
	local count = Gui.label(viewport, {
		Name = "EmitterCount",
		TextSize = 11,
		TextColor3 = secondary,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	card.count = count
	Gui.textMinimum(count, 3)

	local buttons: { [string]: TextButton } = {}
	card.buttons = buttons

	for _, id in { "emit", "stop", "replay", "soloAll" } do
		buttons[id] = Gui.button(viewport, if id == "emit" then "Emit all" else "", {
			Name = if id == "soloAll" then "SoloAll" else id,
			TextSize = 11,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.fromOffset(if id == "emit" then 96 else 30, 30),
			AutoButtonColor = false,
		})

		Gui.corner(buttons[id], 6)
	end

	buttons.emit.Font = Enum.Font.GothamBold
	Gui.paint(buttons.emit, "BackgroundColor3", Gui.tint("accent", Gui.colors.accent))
	buttons.emit.TextColor3 = Tokens.primaryText

	local emitPad = Instance.new("UIPadding")
	emitPad.PaddingLeft, emitPad.Parent = UDim.new(0, 18), buttons.emit
	local emitIcon = Icons.mount(buttons.emit, "Emit", Tokens.primaryText, 16)
	card.emitFeedback = Feedback.emit(buttons.emit)
	local emitOutline = buttons.emit:FindFirstChild("Feedback") :: Frame

	-- UIPadding indents the text and icon. The pressed outline covers the whole button.
	emitOutline.Position, emitOutline.Size = UDim2.fromOffset(-18, 0), UDim2.new(1, 18, 1, 0)
	emitIcon.Position = UDim2.fromOffset(4, 15)
	card.stopIcon = Icons.mount(buttons.stop, "Stop", Gui.colors.dim, 16)
	card.loopIcon = Icons.mount(buttons.replay, "Repeat", Gui.colors.muted, 16)
	card.loopStroke = Gui.stroke(buttons.replay, Gui.tint("selStroke", Tokens.selStroke, nil, true))
	card.soloAllIcon = Icons.mount(buttons.soloAll, "EyesAll", Gui.colors.muted, 16)
	card.soloAllStroke = Gui.stroke(buttons.soloAll, Gui.tint("selStroke", Tokens.selStroke, nil, true))
end

-- Creates the timer, the messages and the list.
function Parts.createList(card: Context.Context)
	local viewport = card.viewport
	local secondary = card.secondary

	local timer =
		Gui.label(viewport, { Name = "Timer", TextSize = 10, TextColor3 = secondary, Font = Enum.Font.Code })
	card.timer = timer
	Gui.textMinimum(timer, 3)

	card.problem = Gui.button(viewport, "", {
		Name = "Skipped",
		TextSize = 10,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	card.message = Gui.label(
		viewport,
		{ Name = "Message", TextSize = 10, TextColor3 = Tokens.statusText, RichText = false }
	)

	local list = Gui.frame(viewport, { Name = "Emitters", BackgroundTransparency = 1, Visible = false })
	card.list = list
	card.more = Gui.label(list, { Name = "More", TextSize = 10, TextColor3 = secondary, Visible = false })
end

return Parts
