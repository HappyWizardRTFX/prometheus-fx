--!strict
local DesignColors = require(script.Parent.DesignTokens).colors
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Shape = require(script.Parent.Parent.editor.ShapeSelection)
local Shortcuts = require(script.Parent.Parent.editor.ShortcutNames)

local Bar = {}
function Bar.new(root: Frame, scope: Scope.Scope, dispatch: (string) -> (), hint: (TextButton, string) -> ())
	local buttons: { [string]: TextButton } = {}
	local icons: { [string]: Frame } = {}
	local labels: { [string]: TextLabel } = {}
	local indicators: { [string]: UIStroke } = {}

	local function choose(name: string)
		if buttons[name] and buttons[name].Active then
			dispatch(name)
		end
	end

	for i, name in Shape.names do
		local button = Gui.button(root, "", {
			Name = name,
			Position = UDim2.new((i - 1) / 5, 2, 0, 1),
			Size = UDim2.new(0.2, -4, 0, 24),
			TextSize = 10,
			ZIndex = 5,
		})
		local icon = Icons.mount(button, name, Gui.colors.muted, 18)
		icon.Size, icon.Position, icon.AnchorPoint =
			UDim2.fromOffset(18, 18), UDim2.fromOffset(12, 12), Vector2.new(0.5, 0.5)

		local label = Gui.label(button, {
			Text = Shape.labels[name],
			Position = UDim2.fromOffset(25, 0),
			Size = UDim2.new(1, -27, 1, 0),
			TextSize = 10,
			ZIndex = 6,
		})

		local indicator = Gui.stroke(button, Gui.tint("accent", Gui.colors.accent, nil, true))
		indicator.Name, indicator.Enabled = "MixedSelection", false
		buttons[name], icons[name], labels[name], indicators[name] = button, icon, label, indicator
		button:SetAttribute("PFXShortcutHint", true)
		hint(button, Shape.labels[name])

		scope:track(button.Activated:Connect(function()
			choose(name)
		end))
	end

	return {
		root = root,
		buttons = buttons,
		choose = choose,

		render = function(s: Session.Session?, panelWidth: number, bindings: { [string]: string })
			local state = Shape.read(s)

			for name, button in buttons do
				local selected, enabled = Shape.selection(state, name), Shape.enabled(state, name)
				button.Active, button.Interactable = enabled, enabled
				button:SetAttribute("SelectedState", selected)

				Gui.paint(
					button,
					"BackgroundColor3",
					if enabled and selected == "All"
						then Gui.tint("selection", DesignColors.selFill, nil, true)
						else Gui.tint("panel", Gui.colors.panel)
				)

				labels[name].Visible = panelWidth >= 420
				labels[name].TextColor3 = if enabled then Gui.colors.text else Gui.colors.dim
				Gui.textMinimum(labels[name], if enabled then 4.5 else 3)

				icons[name].Position = if panelWidth < 420
					then UDim2.fromScale(0.5, 0.5)
					else UDim2.fromOffset(12, 12)

				indicators[name].Enabled = enabled and selected == "Mixed"
				local tip = Shortcuts.display(bindings[name] or "")

				if not labels[name].Visible then
					tip = Shape.labels[name] .. " · " .. tip
				end

				if not enabled and name == "Weighted" and state.total > 0 and state.reason then
					tip ..= " · " .. state.reason
				elseif selected == "Mixed" then
					tip ..= " (mixed selection)"
				end

				button:SetAttribute("Hint", tip)
			end
		end,
	}
end

return Bar
