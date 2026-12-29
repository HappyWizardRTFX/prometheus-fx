--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Tokens = require(script.Parent.DesignTokens).colors
local Tooltip = require(script.Parent.Tooltip)
local TextService = game:GetService("TextService")

local Row = {}

local function buttonWidth(text: string): number
	return math.ceil(TextService:GetTextSize(text, 12, Enum.Font.GothamMedium, Vector2.new(4096, 28)).X) + 20
end

function Row.new(parent: Frame)
	local root = Gui.frame(parent, { Name = "InGame", BackgroundTransparency = 1 })
	local heading = Gui.label(root, {
		Name = "Heading",
		Text = "In game",
		Size = UDim2.fromOffset(58, 28),
		TextSize = 12,
		TextColor3 = Gui.colors.muted,
	})

	local label = Gui.label(root, {
		Name = "State",
		Text = "",
		TextSize = 12,
		Font = Enum.Font.Gotham,
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
	})

	local add = Gui.button(root, "Add script", {
		Name = "AddScript",
		Size = UDim2.fromOffset(buttonWidth("Add script"), 28),
		TextSize = 12,
		BackgroundColor3 = Gui.tint("selection", Tokens.selFill),
	})

	local actionHints: { [string]: string } = {
		Missing = "Add script — Put the small PFX helper script into this place so bursts and Either work in game.",
		Outdated = "Update script — Upgrade the PFX game script in this place to match this plugin.",
		Incomplete = "Repair script — Restore the missing piece of the PFX game script.",
		Modified = "Review — Check edits made to the PFX game script before replacing it.",
		Conflict = "Show object — Select the object in Explorer that is blocking the PFX game script name.",
		Permission = "Try again — Retry adding the script after allowing Script Injection in Manage Plugins.",
	}
	Tooltip.attach(add, actionHints.Missing)

	local messages = {
		Missing = "Needs the PFX game script in this place",
		Current = "Plays with the PFX game script",
		Outdated = "Update the PFX game script in this place",
		Incomplete = "Repair the PFX game script in this place",
		Modified = "The PFX game script was edited in this place",
		Newer = "This place has a newer PFX game script",
		Conflict = "Another object uses the PFX game script name",
		Permission = "Script Injection permission required",
	}

	local actions = {
		Missing = "Add script",
		Outdated = "Update script",
		Incomplete = "Repair script",
		Modified = "Review",
		Conflict = "Show object",
		Permission = "Try again",
	}

	local function render(
		className: string,
		controlled: boolean,
		count: number?,
		state: string,
		readOnly: boolean,
		autoAdded: boolean?,
		paintLayout: boolean?,
		duration: number?,
		groupAutoPlay: boolean?
	): number
		label.Text = if groupAutoPlay ~= nil
			then (if groupAutoPlay then "Automatically" else "From my code")
			elseif count ~= nil then "Your script calls Emit(" .. tostring(count) .. ").\nNothing to install."
			elseif duration ~= nil then "Your script enables the emitter for "
				.. tostring(duration)
				.. " seconds.\nNothing to install."
			elseif not controlled then "Works like a normal " .. className
			elseif
				state == "Current" and autoAdded
			then "Plays with the PFX game script (added automatically)"
			else messages[state] or messages.Missing

		add.Visible = controlled
			and groupAutoPlay == nil
			and count == nil
			and duration == nil
			and actions[state] ~= nil
			and not readOnly
		add.Text = actions[state] or "Add script"
		add:SetAttribute("Hint", actionHints[state] or actionHints.Missing)
		add.Active = add.Visible and (state == "Conflict" or not game:GetService("RunService"):IsRunning())

		if paintLayout == false then
			return 0
		end

		local width = PanelScale.logicalSize(parent).X
		local addWidth = math.min(width, buttonWidth(add.Text))
		add.Size = UDim2.fromOffset(addWidth, 28)
		local actionsWidth = if add.Visible then addWidth else 0
		local stacked = width - 58 - actionsWidth - 8 < 150
		local compact = width < 150
		local left, textY = if compact then 0 else 58, if compact then 18 else 0
		local textWidth =
			math.max(1, width - left - (if stacked then 0 else actionsWidth) - (if compact then 0 else 8))
		local textHeight = TextService:GetTextSize(label.Text, 12, label.Font, Vector2.new(textWidth, 4096)).Y
		local lineHeight = math.max(28, math.ceil(textHeight) + 4)
		heading.Size = UDim2.fromOffset(58, if compact then 18 else lineHeight)

		label.Position, label.Size = UDim2.fromOffset(left, textY), UDim2.fromOffset(textWidth, lineHeight)
		local buttonY = if stacked then textY + lineHeight + 2 else (lineHeight - 28) / 2
		add.Position = UDim2.new(1, -actionsWidth, 0, buttonY)

		local height = textY + lineHeight + (if stacked and actionsWidth > 0 then 30 else 0)
		root.Size = UDim2.new(1, 0, 0, height)
		return height
	end

	return { root = root, heading = heading, label = label, add = add, render = render }
end

return Row
