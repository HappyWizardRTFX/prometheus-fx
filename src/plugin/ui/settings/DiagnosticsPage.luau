--!strict
-- Build and accuracy details for troubleshooting.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Parent.Gui)
local Cards = require(script.Parent.Parent.SettingsCards)
local Context = require(script.Parent.Context)

local DiagnosticsPage = {}

-- Creates the page and the way back from it.
function DiagnosticsPage.create(window: Context.Context)
	local scope = window.scope
	local card = window.card
	local footer = window.footer

	local diagnostics = card("Diagnostics", "BuildDiagnostics", 450)
	window.diagnostics = diagnostics
	local fitDiagnostics = card("Diagnostics", "FitDiagnostics", 64)
	local accuracyStats = Cards.label(fitDiagnostics, "", 6, 52)
	window.accuracyStats = accuracyStats
	accuracyStats.TextSize, accuracyStats.TextColor3, accuracyStats.TextWrapped = 10, Gui.colors.muted, true
	Gui.textMinimum(accuracyStats, 3)

	local details = Cards.label(diagnostics, "", 8, 430)
	window.details = details
	details.TextWrapped, details.TextYAlignment, details.TextSize = true, Enum.TextYAlignment.Top, 10
	details.AutomaticSize, diagnostics.AutomaticSize = Enum.AutomaticSize.None, Enum.AutomaticSize.None
	details.Size, diagnostics.Size = UDim2.new(1, -20, 0, 0), UDim2.new(1, -6, 0, 0)
	window.pages.Diagnostics.AutomaticCanvasSize = Enum.AutomaticSize.Y
	window.buttons.Details = footer

	local function toggleDiagnostics(): boolean
		return window.setPage(
			if window.page == "Diagnostics" then window.diagnosticsReturn else "Diagnostics"
		)
	end
	window.toggleDiagnostics = toggleDiagnostics

	scope:track(footer.Activated:Connect(toggleDiagnostics))

	local back = Gui.button(window.frame, "Back", {
		Name = "Back",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -8),
		Size = UDim2.fromOffset(48, 22),
		TextSize = 10,
		ZIndex = 92,
		Visible = false,
	})
	window.back = back
	Registry.control(back, scope, "Settings.Diagnostics.Back", back.Text, "Settings", nil, toggleDiagnostics)

	scope:track(back.Activated:Connect(toggleDiagnostics))
end

return DiagnosticsPage
