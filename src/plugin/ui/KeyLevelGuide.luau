--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)

local Guide = {}
function Guide.new(plot: Frame)
	local root = Gui.frame(plot, {
		Name = "KeyLevelGuide",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Interactable = false,
		Visible = false,
		ZIndex = 10,
	})

	local label = Gui.label(root, {
		Name = "Level",
		Size = UDim2.fromOffset(98, 18),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		BackgroundTransparency = 0.1,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextSize = 11,
		ZIndex = 11,
	})

	local dashes: { Frame } = {}
	local function show(from: Vector2, to: Vector2, source: number, level: number, color: Color3)
		root.Visible = true
		local size = PanelScale.logicalSize(plot)
		local a, b =
			math.clamp(math.min(from.X, to.X), 0, size.X), math.clamp(math.max(from.X, to.X), 0, size.X)
		local count = math.min(128, math.ceil((b - a) / 8))
		local step = if count > 0 then (b - a) / count else 0

		for i = 1, math.max(#dashes, count) do
			local dash = dashes[i]
			if not dash then
				dash = Gui.frame(root, { Name = "Dash", Interactable = false, ZIndex = 10 })
				dashes[i] = dash
			end

			dash.Visible = i <= count
			if dash.Visible then
				dash.Position = UDim2.fromOffset(a + (i - 1) * step, from.Y)
				dash.Size = UDim2.fromOffset(math.min(4, step), 1)
				dash.BackgroundColor3 = color
			end
		end

		label.Position = UDim2.fromOffset(
			math.clamp(to.X + 6, 0, math.max(0, size.X - 98)),
			math.clamp(from.Y - 22, 0, math.max(0, size.Y - 18))
		)
		label.Text = string.format("%.2f = key %d", level, source)
	end

	return {
		show = show,

		hide = function()
			root.Visible = false
		end,

		root = root,
		label = label,
	}
end

return Guide
