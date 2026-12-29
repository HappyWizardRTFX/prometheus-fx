--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Icons = require(script.Parent.Icons)
local Tokens = require(script.Parent.DesignTokens)

local Launcher = {}
function Launcher.new(
	widget: DockWidgetPluginGui,
	scope: Scope.Scope,
	open: () -> (),
	hint: (TextButton, string) -> (),
	contextText: string
): (Frame, TextButton, Frame)
	local root = Gui.frame(widget, {
		Name = "CompactContext",
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		Size = UDim2.fromScale(1, 1),
		Visible = false,
	})

	local card = Gui.frame(root, {
		Name = "CompactCard",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(260, 168),
		BackgroundColor3 = Gui.tint("cardBg", Tokens.colors.cardBg),
	})
	Gui.corner(card, 10)
	Gui.stroke(card, Gui.tint("divider", Tokens.colors.divider), 1)

	local icon = Icons.mount(card, "Curves", Gui.colors.blue, 34)
	icon.Position = UDim2.new(0.5, 0, 0, 33)

	Gui.label(card, {
		Name = "ContextHint",
		Text = contextText,
		Position = UDim2.fromOffset(16, 56),
		Size = UDim2.new(1, -32, 0, 34),
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextWrapped = true,
	})

	local createButton = Gui.button(card, "", {
		Name = "CreateEffect",
		Position = UDim2.fromOffset(16, 130),
		Size = UDim2.new(0.5, -19, 0, 26),
	})
	createButton:SetAttribute("CompactAction", true)

	Gui.label(createButton, {
		Name = "Caption",
		Text = "New effect",
		Position = UDim2.fromOffset(34, 0),
		Size = UDim2.new(1, -38, 1, 0),
		TextSize = 10,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})

	createButton:SetAttribute("Hint", "Create effect")

	local button = Gui.button(card, "Open editor", {
		Name = "RestoreEditor",
		Position = UDim2.fromOffset(16, 96),
		Size = UDim2.new(1, -32, 0, 28),
		TextSize = 11,
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		TextColor3 = Tokens.colors.primaryText,
		Font = Enum.Font.GothamBold,
	})
	scope:track(button.Activated:Connect(open))

	hint(createButton, "Create effect")
	hint(button, "Open editor")

	local function layout()
		card.Size = UDim2.fromOffset(math.max(1, math.min(260, PanelScale.logicalSize(root).X - 32)), 168)
	end

	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	local panel = PanelScale.panelRoot(root)
	if panel then
		-- A compensated panel transform keeps AbsoluteSize unchanged. Its logical
		-- space still changes, so size the card from the new transform as well.
		scope:track(panel:GetAttributeChangedSignal(PanelScale.attribute):Connect(layout))
	end

	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(layout))
	layout()
	return root, createButton, card
end

return Launcher
