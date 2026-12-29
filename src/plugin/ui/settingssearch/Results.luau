--!strict
-- The list of results.
local Gui = require(script.Parent.Parent.Gui)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Results = {}

-- Creates the list.
function Results.create(search: Context.Context)
	local port = search.port
	local frame = search.frame

	-- Tabs stay visible but quiet; dots mark tabs that have matches.
	local overlay = Gui.frame(port.tabs, {
		Name = "SearchDim",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		BackgroundTransparency = 0.42,
		Interactable = false,
		Visible = false,
		ZIndex = 95,
	})
	search.overlay = overlay

	local dots: { [string]: Frame } = {}
	search.dots = dots

	for name in port.tabButtons do
		local dot = Gui.frame(overlay, {
			Name = "MatchDot" .. name,
			Size = UDim2.fromOffset(5, 5),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			Interactable = false,
			Visible = false,
			ZIndex = 96,
		})
		Gui.corner(dot, 3)

		dots[name] = dot
	end

	local subBar = Gui.frame(frame, {
		Name = "SearchStatus",
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 92,
	})
	search.subBar = subBar

	Gui.label(subBar, {
		Name = "Caption",
		Text = "Searching all sections " .. Helpers.MIDDOT .. " edit live",
		Position = UDim2.fromOffset(2, 0),
		Size = UDim2.new(1, -40, 1, 0),
		TextSize = 10,
		TextColor3 = Gui.colors.dim,
		ZIndex = 93,
	})

	local escPill = Gui.label(subBar, {
		Name = "Esc",
		Text = "Esc",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(28, 15),
		TextSize = 10,
		Font = Enum.Font.RobotoMono,
		TextColor3 = Gui.colors.dim,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		BackgroundTransparency = 0,
		ZIndex = 93,
	})

	Gui.corner(escPill, 3)
	Gui.stroke(escPill, Gui.tint("chipStroke", Tokens.colors.chipStroke))

	local results = Gui.scroller(frame, {
		Name = "Search",
		CanvasSize = UDim2.new(),
		Visible = false,
		ZIndex = 91,
	})
	search.results = results
	results.AutomaticCanvasSize = Enum.AutomaticSize.Y

	do
		local inset = Instance.new("UIPadding")
		inset.PaddingTop, inset.PaddingBottom = UDim.new(0, 2), UDim.new(0, 2)
		inset.PaddingLeft, inset.PaddingRight = UDim.new(0, 2), UDim.new(0, 2)
		inset.Parent = results

		local flow = Instance.new("UIListLayout")
		flow.Name, flow.SortOrder, flow.Padding = "Rows", Enum.SortOrder.LayoutOrder, UDim.new(0, 5)
		flow.Parent = results
	end

	local message = Gui.frame(results, {
		Name = "SearchMessage",
		Size = UDim2.new(1, -6, 0, 46),
		BackgroundTransparency = 1,
		LayoutOrder = 0,
		ZIndex = 92,
	})
	search.message = message

	search.messageTitle = Gui.label(message, {
		Name = "Title",
		Position = UDim2.fromOffset(4, 6),
		Size = UDim2.new(1, -8, 0, 18),
		TextSize = 13,
		Font = Enum.Font.GothamMedium,
		ZIndex = 93,
	})

	search.messageHint = Gui.label(message, {
		Name = "Hint",
		Position = UDim2.fromOffset(4, 25),
		Size = UDim2.new(1, -8, 0, 14),
		TextSize = 11,
		TextColor3 = Gui.colors.muted,
		ZIndex = 93,
	})

	search.footnote = Gui.label(frame, {
		Name = "SearchFootnote",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -8),
		Size = UDim2.new(1, -130, 0, 22),
		TextSize = 10,
		TextColor3 = Gui.colors.dim,
		Visible = false,
		ZIndex = 92,
	})
end

return Results
