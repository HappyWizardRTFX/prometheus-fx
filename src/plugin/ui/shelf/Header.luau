--!strict
-- The row above the gradients: hidden ones, their number and Save.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Context = require(script.Parent.Context)

local Header = {}

-- Creates the row.
function Header.create(shelf: Context.Context)
	local scope = shelf.scope
	local hint = shelf.hint

	local header = Gui.frame(shelf.root, {
		Name = "MineHeader",
		BackgroundTransparency = 1,
		-- Start right of the "Presets" title so a narrow 200% shelf never overlaps it.
		Position = UDim2.fromOffset(76, -2),
		Size = UDim2.new(1, -88, 0, 20),
	})
	shelf.header = header

	local mineCountProps = {
		Name = "MineCount",
		Text = "Mine 0",
		TextXAlignment = Enum.TextXAlignment.Right,
		Size = UDim2.fromScale(1, 1),
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
	}
	local mineCount = Gui.label(header, mineCountProps)
	shelf.mineCount = mineCount

	local showHidden = Gui.button(header, "", {
		Name = "HiddenChip",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(0, 18),
		AutomaticSize = Enum.AutomaticSize.X,
		BackgroundTransparency = 1,
		TextSize = 10,
	})
	shelf.showHidden = showHidden
	Gui.corner(showHidden, 9)
	Gui.stroke(showHidden, Gui.tint("chipStroke", Tokens.colors.chipStroke))

	local chipPadding = Instance.new("UIPadding")
	chipPadding.PaddingLeft, chipPadding.PaddingRight = UDim.new(0, 6), UDim.new(0, 8)
	chipPadding.Parent = showHidden

	local hiddenIcon = Icons.mount(showHidden, "EyeOff", Tokens.colors.chipText, 12)
	hiddenIcon.Position = UDim2.new(0, 5.5, 0.5, 0)

	shelf.hiddenCountText = Gui.label(showHidden, {
		Name = "HiddenCount",
		Text = "0 hidden",
		Position = UDim2.fromOffset(16, 0),
		Size = UDim2.fromOffset(0, 18),
		AutomaticSize = Enum.AutomaticSize.X,
		TextSize = 10,
		TextColor3 = Tokens.colors.chipText,
	})

	if hint then
		hint(showHidden, "Hidden gradients — Show or hide built-in gradients you hid earlier.", scope)
	end

	local saveButton = Gui.button(header, "", {
		Name = "SaveCurrent",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.fromScale(1, 0.5),
		Size = UDim2.fromOffset(20, 20),
		BackgroundColor3 = Gui.tint("canvas", Gui.colors.canvas),
		BackgroundTransparency = 1,
		Visible = false,
	})
	shelf.saveButton = saveButton
	local saveCorner = saveButton:FindFirstChildOfClass("UICorner") :: UICorner
	saveCorner.CornerRadius = UDim.new(0, 4)

	shelf.saveIcon = Icons.mount(saveButton, "Plus", Gui.colors.dim, 12)
	saveButton:SetAttribute("PFXCompactHint", true)

	if hint then
		hint(saveButton, "Save gradient — Add the current color gradient to Mine.", scope)
	end

	local function layoutHeader()
		local reserved = (if saveButton.Visible then 26 else 0)
			+ (if showHidden.Visible then PanelScale.logicalSize(showHidden).X + 8 else 0)
		mineCount.Size = UDim2.new(1, -reserved, 1, 0)
		showHidden.Position = UDim2.new(1, if saveButton.Visible then -26 else -4, 0.5, 0)
	end

	scope:track(showHidden:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutHeader))
	scope:track(showHidden:GetPropertyChangedSignal("Visible"):Connect(layoutHeader))
	scope:track(saveButton:GetPropertyChangedSignal("Visible"):Connect(layoutHeader))
end

return Header
