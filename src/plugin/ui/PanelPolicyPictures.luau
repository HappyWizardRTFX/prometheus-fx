--!strict
local Gui = require(script.Parent.Gui)
local Raster = require(script.Parent.ExampleRaster)
local Master = require(script.Parent.PanelPolicyMaster)
local Palette = require(script.Parent.MasterPalette)
local Scope = require(script.Parent.Scope)
local Theme = require(script.Parent.ThemeRegistry)

local Pictures = {}
function Pictures.mount(buttons: { [string]: TextButton }, scope: Scope.Scope, prefs: any)
	local parent = buttons.Keep.Parent :: Frame
	local palette = Palette.new(parent, prefs)
	local names = { "Keep", "HideEmpty", "Hide" }
	local frames = { Master.Keep, Master.HideEmpty, Master.Hide }
	local ok, atlas = pcall(Raster.new, frames, palette.resolve)
	if not ok then
		return
	end

	scope:addCleanup(atlas.close)

	local observer = Theme.observe(parent, function()
		if not scope.destroyed then
			atlas.paint(frames, palette.resolve)
		end
	end)
	if observer then
		scope:track(observer)
	end

	for i, id in names do
		local button = buttons[id]
		local title = button.Text
		button.Text = ""
		button.Size = UDim2.new(1 / 3, -10, 0, 103)

		local art = Instance.new("ImageLabel")
		art.Name, art.BackgroundTransparency, art.ImageContent = "Preview", 1, Content.fromObject(atlas.image)
		art.ImageRectSize, art.ImageRectOffset = Vector2.new(240, 116), Vector2.new(0, (i - 1) * 116)
		art.Size, art.Position, art.ScaleType =
			UDim2.new(1, -8, 0, 58), UDim2.fromOffset(4, 3), Enum.ScaleType.Fit
		art.ZIndex, art.Parent = button.ZIndex + 1, button
		local caption = Gui.label(button, {
			Name = "Caption",
			Text = title,
			TextSize = 12,
			TextWrapped = true,
			TextXAlignment = Enum.TextXAlignment.Center,
			Position = UDim2.fromOffset(4, 62),
			Size = UDim2.new(1, -8, 0, if id == "HideEmpty" then 37 else 18),
			ZIndex = art.ZIndex,
		})

		if id ~= "HideEmpty" then
			Gui.label(button, {
				Name = "Detail",
				Text = if id == "Keep" then "shows the last emitter" else "only emitters open the editor",
				TextSize = 10,
				TextColor3 = Gui.colors.muted,
				TextWrapped = true,
				TextXAlignment = caption.TextXAlignment,
				Position = UDim2.fromOffset(3, 80),
				Size = UDim2.new(1, -6, 0, 23),
				ZIndex = art.ZIndex,
			})
		end
	end
end

return Pictures
