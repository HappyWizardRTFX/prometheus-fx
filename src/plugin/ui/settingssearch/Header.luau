--!strict
-- The search field.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Tooltip = require(script.Parent.Parent.Tooltip)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Header = {}

-- Creates the search field.
function Header.create(search: Context.Context)
	local scope = search.scope

	-- Header: the field replaces the title, loupe and size buttons.
	local header = Gui.frame(search.frame, {
		Name = "SearchBox",
		Position = UDim2.fromOffset(26, 7),
		Size = UDim2.new(1, -92, 0, 26),
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		Visible = false,
		ZIndex = 98,
	})
	search.header = header
	Gui.corner(header, 5)

	local outline = Gui.stroke(header, Gui.tint("chipStroke", Tokens.colors.chipStroke))
	local glass = Icons.mount(header, "Search", Gui.colors.accent, 14)
	glass.Position = UDim2.new(0, 15, 0.5, 0)

	local box = Gui.textbox(header, {
		Name = "Query",
		Position = UDim2.fromOffset(26, 0),
		Size = UDim2.new(1, -78, 1, 0),
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		PlaceholderText = "Search all settings",
		PlaceholderColor3 = Gui.colors.dim,
		ZIndex = 99,
	})
	search.box = box

	local function syncHeaderOutline()
		local lit = box:IsFocused() or search.headerHovered
		Gui.paint(
			outline,
			"Color",
			if lit
				then Gui.tint("selectedStroke", Gui.colors.accent)
				else Gui.tint("chipStroke", Tokens.colors.chipStroke)
		)
	end
	search.syncHeaderOutline = syncHeaderOutline

	scope:track(header.MouseEnter:Connect(function()
		search.headerHovered = true
		syncHeaderOutline()
	end))

	scope:track(header.MouseLeave:Connect(function()
		search.headerHovered = false
		syncHeaderOutline()
	end))

	search.count = Gui.label(header, {
		Name = "Count",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -28, 0.5, 0),
		Size = UDim2.fromOffset(40, 16),
		Text = "",
		TextSize = 10,
		Font = Enum.Font.GothamMedium,
		TextColor3 = Gui.colors.muted,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 99,
	})

	local clear = Gui.button(header, "", {
		Name = "Clear",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 0.25,
		ZIndex = 100,
	})
	search.clear = clear
	Gui.corner(clear, 4)

	local clearIcon = Icons.mount(clear, "Close", Gui.colors.muted, 12)
	clearIcon.Position = UDim2.fromScale(0.5, 0.5)
	clear:SetAttribute("PFXCompactHint", true)
	Tooltip.attach(
		clear,
		"Clear " .. Helpers.EMDASH .. " Empty the search. When it is empty, close search.",
		scope
	)
end

return Header
