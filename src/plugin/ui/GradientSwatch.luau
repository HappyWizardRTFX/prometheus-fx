--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Gui = require(script.Parent.Gui)

local Swatch = {}
-- Separate intervals retain abrupt same-time Color stops in a GUI preview.
function Swatch.draw(parent: GuiObject, points: { Types.ColorPoint })
	parent:SetAttribute("PFXUserColor", true)

	for _, child in parent:GetChildren() do
		if child:IsA("Frame") and child.Name == "GradientInterval" then
			child:Destroy()
		end
	end

	if #points == 0 then
		return
	end

	for i = 1, #points + 1 do
		local left = if i == 1 then 0 else points[i - 1].t
		local right = if i > #points then 1 else points[i].t
		if right <= left then
			continue
		end

		local a, b = Gradient.sample(points, left, "right"), Gradient.sample(points, right, "left")
		local interval = Gui.frame(parent, {
			Name = "GradientInterval",
			Position = UDim2.fromScale(left, 0),
			Size = UDim2.fromScale(right - left, 1),
			BackgroundColor3 = Gui.colors.white,
			Interactable = false,
			ZIndex = parent.ZIndex + 1,
		})

		local gradient = Instance.new("UIGradient")
		gradient.Color = ColorSequence.new(Color3.new(a.r, a.g, a.b), Color3.new(b.r, b.g, b.b))
		gradient.Parent = interval
	end
end

return Swatch
