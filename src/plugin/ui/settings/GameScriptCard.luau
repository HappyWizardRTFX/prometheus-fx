--!strict
-- Adds, updates and removes the script that plays effects in the game.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Cards = require(script.Parent.Parent.SettingsCards)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Context = require(script.Parent.Context)

local GameScriptCard = {}

-- Creates the summary and its details.
function GameScriptCard.create(window: Context.Context)
	local scope = window.scope

	local runtimeCard = window.card("Panel", "GameScript", 98)
	window.runtimeCard = runtimeCard
	runtimeCard.BackgroundTransparency = 1
	local scriptSummary = Cards.new(runtimeCard, "Summary", 64)
	window.scriptSummary = scriptSummary
	scriptSummary.Size = UDim2.new(1, 0, 0, 64)
	Gui.stroke(scriptSummary, Gui.tint("border", Gui.colors.border))

	local scriptTitle = Cards.label(scriptSummary, "Game script", 2, 18)
	scriptTitle.TextSize, scriptTitle.Font = 11, Enum.Font.GothamMedium
	local runtimeLabel = Cards.label(scriptSummary, "", 18, 16)
	window.runtimeLabel = runtimeLabel
	runtimeLabel.Name = "Status"
	Cards.masterTextSize(runtimeLabel, 6.5)
	runtimeLabel.Font = Enum.Font.GothamMedium
	runtimeLabel.TextWrapped = true

	local description = Cards.label(scriptSummary, "", 34, 24)
	window.description = description
	description.Name = "Description"
	description.Size = UDim2.new(1, -130, 0, 24)
	Cards.masterTextSize(description, 6.5)
	description.TextColor3 = Gui.colors.dim
	description.TextWrapped = true

	window.keyHint(
		scriptSummary,
		"Game script\n\nA normal Roblox emitter can only do one thing: **Rate** - a stream that never stops.\n\nStart delays, **Burst**, **Once / Repeat** and **Either** are extra settings that Prometheus FX saves on the emitter. In Studio the plugin plays them for you. **In a running game the plugin is not there**, so a small script has to play them.\n\n**Without the script:** only plain Stream works. Bursts never fire, delays and repeats are ignored.\n\n**With the script:** the game looks like the Studio preview.\n\nAdd it once per place. It adds a ModuleScript to ReplicatedStorage and a LocalScript to StarterPlayerScripts."
	)

	window.expanded = false

	local TextService = game:GetService("TextService")
	window.TextService = TextService

	local function textWidth(text: string): number
		return math.ceil(TextService:GetTextSize(text, 12, Enum.Font.GothamMedium, Vector2.new(4096, 26)).X)
	end

	local function bordered(
		name: string,
		text: string,
		kind: string,
		iconSize: number,
		textX: number,
		centerX: number
	)
		local button = Gui.button(runtimeCard, "", {
			Name = name,
			Size = UDim2.fromOffset(textX + textWidth(text) + 10 + (if name == "Details" then 4 else 0), 26),
			BackgroundTransparency = 1,
			ZIndex = 93,
		})
		Gui.stroke(button, Gui.tint("border", Gui.colors.border))

		local icon = Icons.mount(button, kind, Gui.colors.muted, iconSize)
		icon.Position = UDim2.fromOffset(centerX, 13)

		local caption = Gui.label(button, {
			Name = "Caption",
			Text = text,
			TextTruncate = if name == "Details" then Enum.TextTruncate.None else Enum.TextTruncate.AtEnd,
			TextXAlignment = if name == "Details"
				then Enum.TextXAlignment.Center
				else Enum.TextXAlignment.Left,
			Position = UDim2.fromOffset(textX, 0),
			Size = UDim2.new(1, -textX - 10, 1, 0),
			TextSize = 12,
			Font = Enum.Font.GothamMedium,
			ZIndex = 94,
		})

		return button, icon, caption
	end
	window.bordered = bordered

	local detailToggle, detailRight = bordered("Details", "Details", "ChevronRight", 12, 26, 16)
	window.detailToggle, window.detailRight = detailToggle, detailRight
	local detailDown = Icons.mount(detailToggle, "ChevronDown", Gui.colors.muted, 12)
	window.detailDown = detailDown
	detailDown.Position = UDim2.fromOffset(16, 13)
	detailDown.Visible = false

	local function toggleDetails()
		window.expanded = not window.expanded
		window.render()
	end

	Registry.control(
		detailToggle,
		scope,
		"Settings.Runtime.Details",
		"Game script · Details",
		"Panel",
		nil,
		toggleDetails
	)

	scope:track(detailToggle.Activated:Connect(toggleDetails))
end

-- Connects the buttons and the automatic mode.
function GameScriptCard.connect(window: Context.Context)
	local scope = window.scope
	local runtimePort = window.runtimePort
	local runtimeCard = window.runtimeCard

	local runtimeAction = Gui.button(window.scriptSummary, "Add script", {
		Name = "RuntimeAction",
		Position = UDim2.new(1, -110, 0, 34),
		Size = UDim2.fromOffset(100, 22),
		TextSize = 10,
		Font = Enum.Font.GothamMedium,
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		TextColor3 = Gui.colors.onAccent,
		ZIndex = 93,
	})
	window.runtimeAction = runtimeAction
	runtimeAction.TextSize = 10

	local removeScript = window.bordered("RemoveScript", "Remove script", "Trash", 14, 28, 17)
	window.removeScript = removeScript
	removeScript.AnchorPoint = Vector2.new(1, 0)
	removeScript.Visible = false

	local function removeRuntime(): boolean
		if not runtimePort or not runtimePort.remove or not removeScript.Active or not window.settle() then
			return false
		end

		runtimePort.remove()
		window.render()
		return true
	end

	Registry.control(
		removeScript,
		scope,
		"Settings.Runtime.Remove",
		"Remove script",
		"Panel",
		"Trash",
		removeRuntime
	)

	scope:track(removeScript.Activated:Connect(removeRuntime))

	window.runtimeDetails = Gui.textbox(runtimeCard, {
		Name = "RuntimeDetails",
		Visible = false,
		Position = UDim2.fromOffset(10, 126),
		Size = UDim2.new(1, -20, 0, 64),
		TextEditable = false,
		MultiLine = true,
		TextWrapped = true,
		TextSize = 11,
		ZIndex = 93,
	})

	local function activateRuntime(): boolean
		if not runtimePort or not runtimeAction.Active or not window.settle() then
			return false
		end

		runtimePort.activate()
		window.render()
		return true
	end

	Registry.control(
		runtimeAction,
		scope,
		"Settings.Runtime.Activate",
		"Game script",
		"Panel",
		nil,
		activateRuntime
	)

	scope:track(runtimeAction.Activated:Connect(activateRuntime))

	window.autoDivider = Gui.frame(runtimeCard, {
		Name = "AutoDivider",
		Position = UDim2.fromOffset(10, 110),
		Size = UDim2.new(1, -20, 0, 1),
		BackgroundColor3 = Gui.tint("divider", Gui.colors.border),
		ZIndex = 93,
	})

	local autoSwitch = Gui.button(runtimeCard, "", {
		Name = "AutoGameScript",
		Position = UDim2.fromOffset(10, 120),
		Size = UDim2.new(1, -20, 0, 24),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		ZIndex = 93,
	})
	window.autoSwitch = autoSwitch
	local autoIcon = Icons.mount(autoSwitch, "GameScriptAuto", Gui.colors.muted, 16)
	autoIcon.Position = UDim2.fromOffset(10, 12)

	Gui.label(autoSwitch, {
		Name = "Caption",
		Text = "Add and remove automatically",
		Position = UDim2.fromOffset(26, 0),
		Size = UDim2.new(1, -70, 1, 0),
		TextSize = 12,
		ZIndex = 94,
	})

	local autoControl = Cards.switch(autoSwitch)
	window.autoControl = autoControl
	autoControl.frame.Position = UDim2.fromScale(1, 0.5)

	local autoHint = Cards.label(
		runtimeCard,
		"Adds the script when an effect needs it. Removes it when nothing uses it.",
		146
	)
	window.autoHint = autoHint
	autoHint.Name = "AutoHint"
	autoHint.TextSize = 10
	autoHint.TextColor3 = Gui.colors.dim
	autoHint.TextWrapped = true

	local autoReason = Cards.label(runtimeCard, "", 176)
	window.autoReason = autoReason
	autoReason.Name = "AutoReason"
	autoReason.TextSize = 10
	autoReason.TextColor3 = Tokens.colors.statusText
	autoReason.TextWrapped = true

	scope:track(autoSwitch.Activated:Connect(function()
		if runtimePort and runtimePort.toggleAuto then
			runtimePort.toggleAuto()
			window.render()
		end
	end))
end

-- Places the parts of the card.
function GameScriptCard.createLayout(window: Context.Context)
	local runtimePort = window.runtimePort
	local frame = window.frame
	local runtimeLabel = window.runtimeLabel
	local description = window.description
	local runtimeAction = window.runtimeAction
	local removeScript = window.removeScript
	local runtimeDetails = window.runtimeDetails
	local autoDivider = window.autoDivider
	local autoSwitch = window.autoSwitch
	local autoHint = window.autoHint
	local autoReason = window.autoReason

	local function runtimeCardLayout()
		if not (frame.Visible and window.page == "Panel" and runtimePort) then
			return
		end

		local label, button, detailsText, enabled, removable, presentation = runtimePort.read()
		local state = if presentation then presentation.state else "Missing"
		runtimeLabel.Text = if state == "Missing"
			then "Not in this place - bursts, delays, repeats and Either won't play in the game."
			elseif presentation then presentation.text
			else label

		description.Text = if state == "Missing"
			then "Hover for the full explanation."
			elseif presentation then presentation.hint
			else ""

		Gui.paint(
			runtimeLabel,
			"TextColor3",
			if state == "Current" then Gui.colors.text else Tokens.colors.statusText
		)

		runtimeAction.Active = enabled
		runtimeAction.Visible = state ~= "Current"
			and (not presentation or presentation.action ~= "")
			and enabled

		runtimeAction.Text = if button == "Confirm Replace" or button == "Replace"
			then button
			elseif presentation then presentation.action
			else button

		removeScript.Visible = removable == true
			and (state == "Current" or state == "Outdated" or state == "Modified" or state == "Incomplete")
		removeScript.Active = removeScript.Visible

		local width = math.max(1, PanelScale.logicalSize(frame).X - 22)
		local function sizeText(object: TextLabel, y: number, minimum: number)
			local h = math.max(
				minimum,
				math.ceil(
					window.TextService:GetTextSize(
						object.Text,
						object.TextSize,
						object.Font,
						Vector2.new(math.max(1, width - 46), 4096)
					).Y
				)
			)
			object.Position, object.Size = UDim2.fromOffset(36, y), UDim2.new(1, -46, 0, h)

			return y + h
		end

		local statusHeight = Cards.fitText(runtimeLabel, 0)
		local actionY = math.max(34, runtimeLabel.Position.Y.Offset + statusHeight + 4)
		local actionHeight = Cards.fitText(runtimeAction, 22)

		description.Position =
			UDim2.new(description.Position.X.Scale, description.Position.X.Offset, 0, actionY)

		runtimeAction.Position =
			UDim2.new(runtimeAction.Position.X.Scale, runtimeAction.Position.X.Offset, 0, actionY)

		local descriptionHeight = Cards.fitText(description, 24)
		local summaryHeight = math.max(64, actionY + math.max(actionHeight, descriptionHeight) + 8)
		window.scriptSummary.Size = UDim2.new(1, 0, 0, summaryHeight)

		local rowY = summaryHeight + 8
		window.detailToggle.Position = UDim2.fromOffset(10, rowY)
		removeScript.Position = UDim2.new(1, -10, 0, rowY)
		window.detailRight.Visible, window.detailDown.Visible = not window.expanded, window.expanded
		runtimeDetails.Visible = window.expanded
		runtimeDetails.Text = if detailsText ~= ""
			then detailsText
			else "Installs once in this place for AutoPlay and scheduled effects."

		local cardBottom = rowY + 26

		if window.expanded then
			runtimeDetails.Position = UDim2.fromOffset(10, cardBottom + 8)
			cardBottom += 72
		end

		autoDivider.Position = UDim2.fromOffset(10, cardBottom + 10)
		autoDivider.Visible, autoSwitch.Visible, autoHint.Visible =
			window.expanded, window.expanded, window.expanded
		local autoY = cardBottom + 20
		autoSwitch.Position = UDim2.fromOffset(10, autoY)

		local on, why = false, ""

		if runtimePort.auto then
			on, why = runtimePort.auto()
		end

		autoSwitch:SetAttribute("Selected", on)
		window.autoControl.render(on)

		if window.expanded then
			cardBottom = sizeText(autoHint, autoY + 26, 14)
		end

		autoReason.Text, autoReason.Visible = why, window.expanded and why ~= ""
		if autoReason.Visible then
			cardBottom = sizeText(autoReason, cardBottom + 4, 14)
		end

		window.runtimeCard.Size = UDim2.new(1, -6, 0, cardBottom + (if window.expanded then 10 else 0))
	end
	window.runtimeCardLayout = runtimeCardLayout
end

return GameScriptCard
