--!strict
-- Places the tabs and the list.
local DesignColors = require(script.Parent.Parent.DesignTokens).colors
local Gui = require(script.Parent.Parent.Gui)
local PresetLayout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local Context = require(script.Parent.Context)

local TabLayout = {}

-- Creates the functions that place the tabs and the list.
function TabLayout.create(shelf: Context.Context)
	local list = shelf.list
	local categories = shelf.categories

	local function styleTabs()
		for _, button in categories do
			local tabKey = button:GetAttribute("TabKey") :: string
			local selected = tabKey == shelf.category
			local customName = if shelf.layoutPrefs.categoryNames
				then shelf.layoutPrefs.categoryNames[tabKey]
				else nil
			button.Text = if customName and customName ~= "" then customName else button.Name
			Gui.paint(
				button,
				"BackgroundColor3",
				if selected
					then Gui.tint("selection", DesignColors.selFill)
					else Gui.tint("panel", Gui.colors.panel)
			)
		end
	end
	shelf.styleTabs = styleTabs

	local function layoutTabs()
		local position = 0

		for _, tabKey in shelf.layoutPrefs.categoryOrder or PresetLayout.tabs do
			for _, button in categories do
				if button:GetAttribute("TabKey") == tabKey then
					button.Position = UDim2.fromScale(position / 6, 0)
					position += 1
				end
			end
		end
	end
	shelf.layoutTabs = layoutTabs

	local function layout()
		local columns = 3
		local pitch = 30
		local i = 0

		for _, object in list:GetChildren() do
			if not object:IsA("GuiObject") then
				continue
			end

			object.Position = UDim2.new(i % columns / columns, 3, 0, math.floor(i / columns) * pitch)
			object.Size = UDim2.new(1 / columns, -6, 0, pitch - 4)
			i += 1
		end

		list.CanvasSize = UDim2.fromOffset(0, math.ceil(i / columns) * pitch)
	end
	shelf.layout = layout
end

return TabLayout
