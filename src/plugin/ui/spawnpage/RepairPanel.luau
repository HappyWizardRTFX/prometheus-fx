--!strict
-- The message about settings that cannot be read.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Action = require(script.Parent.Parent.ActionLease)
local T = require(script.Parent.Parent.DesignTokens).colors
local PageContext = require(script.Parent.PageContext)

local RepairPanel = {}

-- Creates the message.
function RepairPanel.create(page: PageContext.Context)
	local binding = page.binding
	local body = page.body
	local oneTarget = page.oneTarget

	local recovery = Gui.frame(body, {
		Name = "SpawnRecovery",
		BackgroundColor3 = Gui.tint("insetField", T.insetField),
		Visible = false,
	})
	page.recovery = recovery
	Gui.corner(recovery, 5)

	local title = Gui.label(recovery, {
		Name = "Title",
		Text = "Spawn settings were edited outside PFX",
		Position = UDim2.fromOffset(8, 4),
		Size = UDim2.new(1, -16, 0, 20),
		TextSize = 13,
		TextWrapped = true,
	})

	local details = Gui.label(recovery, {
		Name = "Details",
		Text = "",
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		TextSize = 11,
	})

	local repair =
		Gui.button(recovery, "", { Name = "Repair", Size = UDim2.new(1, -96, 0, 24), TextSize = 11 })

	local reset = Gui.button(
		recovery,
		"Start over",
		{ Name = "StartOver", Size = UDim2.fromOffset(76, 24), TextSize = 11 }
	)
	for button, handler in
		{
			[repair] = function()
				return oneTarget() and binding:repair()
			end,

			[reset] = function()
				return oneTarget() and binding:startOver()
			end,
		}
	do
		Action.bind(button, page.scope, page.input, page.context, function()
			return page.generation
		end, page.settle, handler)
	end

	local function recoveryHeight(): number
		local proposal = binding.recovery
		if not proposal then
			return 0
		end

		local text = game:GetService("TextService")

		local bounds = Vector2.new(math.max(1, PanelScale.logicalSize(body).X - 16), 10000)
		local titleHeight =
			math.max(20, text:GetTextSize(title.Text, title.TextSize, title.Font, bounds).Y + 2)
		title.Size = UDim2.new(1, -16, 0, titleHeight)
		details.Text = proposal.details
		local h = text:GetTextSize(details.Text, details.TextSize, details.Font, bounds).Y + 6
		details.Position, details.Size = UDim2.fromOffset(8, titleHeight + 6), UDim2.new(1, -16, 0, h)

		local y = titleHeight + h + 10
		repair.Text = "Repair → " .. proposal.outcome
		local stacked = bounds.X < 164

		repair.Position = UDim2.fromOffset(8, y)
		reset.Position = if stacked then UDim2.fromOffset(8, y + 28) else UDim2.new(1, -84, 0, y)
		repair.Size = UDim2.new(1, if stacked then -16 else -96, 0, 24)
		reset.Size = if stacked then UDim2.new(1, -16, 0, 24) else UDim2.fromOffset(76, 24)

		local height = y + (if stacked then 58 else 30)
		recovery.Size = UDim2.new(1, 0, 0, height)
		return height
	end
	page.recoveryHeight = recoveryHeight
end

return RepairPanel
