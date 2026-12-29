--!strict
-- The windows of Quick Favorites.
local Gui = require(script.Parent.Parent.Gui)
local Tokens = require(script.Parent.Parent.ThemeTokens)
local Scope = require(script.Parent.Parent.Scope)
local PopupScale = require(script.Parent.Parent.PopupScale)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Parts = {}

-- Creates the layer and sets the starting state.
function Parts.create(quick: Context.Context)
	local scope = quick.scope

	quick.registry = quick.model.registry
	local shield = Gui.frame(quick.parent, {
		Name = "QuickMenuShield",
		Size = UDim2.fromScale(1, 1),
		Active = true,
		BackgroundTransparency = 1,
		Visible = false,
		InputSink = Enum.InputSink.All,
		ZIndex = 130,
	})
	quick.shield = shield

	local layer = Gui.frame(
		shield,
		{ Name = "QuickMenuLayer", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1, ZIndex = 131 }
	)
	quick.layer = layer

	scope:own(shield)
	quick.input:addModal(shield, layer, scope)
	quick.handlers = {}
	quick.opened, quick.applying = false, false
	quick.live = {}
	quick.anchor = Vector2.zero
	quick.rows = {}
	quick.selected = 0
	quick.titleWidths = {}
	quick.timings = { storage = 0, poll = 0, layout = 0, rows = 0 }

	quick.windowFirst, quick.windowLast = -1, -1
	quick.contextScope, quick.choiceScope = Scope.new(), Scope.new()
	local window: { [number]: Context.CachedRow } = {}
	quick.window = window

	quick.windowCache = Gui.frame(layer, {
		Name = "CachedFavoriteRows",
		Visible = false,
		Interactable = false,
		BackgroundTransparency = 1,
	})

	quick.openEpoch = 0

	scope:addCleanup(function()
		for _, row in window do
			row.scope:destroy()
		end

		table.clear(window)
	end)
end

-- Creates the windows.
function Parts.createPanels(quick: Context.Context)
	local function panel(name: string, heading: string?, depth: number)
		local root = Gui.frame(quick.layer, {
			Name = name,
			Visible = false,
			Active = true,
			InputSink = Enum.InputSink.All,
			ZIndex = depth,
			BackgroundTransparency = 0,
			BackgroundColor3 = Gui.tint("panel", Tokens.quickFavorites.surface),
			ClipsDescendants = true,
		})
		Gui.corner(root, 8)
		Gui.stroke(root, Gui.tint("border", Tokens.quickFavorites.border))

		local title = Gui.label(root, {
			Name = "Title",
			TextTruncate = Enum.TextTruncate.AtEnd,
			Text = heading or "",
			Font = Enum.Font.GothamMedium,
			TextSize = 13,
			TextColor3 = Tokens.quickFavorites.title,
			Size = UDim2.new(1, -20, 0, 28),
			Position = UDim2.fromOffset(10, 0),
			ZIndex = depth + 1,
		})

		Gui.frame(root, {
			Name = "Divider",
			Position = UDim2.fromOffset(4, 28),
			Size = UDim2.new(1, -8, 0, 1),
			BackgroundColor3 = Gui.tint("border", Tokens.actionNotice.quietFill),
			Interactable = false,
			ZIndex = depth + 1,
		})

		local factor = PopupScale.attach(root, quick.parent, quick.scope, function()
			quick.windowFirst = -1

			if quick.opened and quick.redraw then
				quick.redraw()
			end
		end, Vector2.new(200, 72), true)

		table.insert(quick.live, root)

		return {
			root = root,
			title = title,
			factor = factor,
			entries = {},
			buttons = {},
			active = 0,
			scroll = nil,
		} :: any
	end

	local main = panel("QuickMenu", "Quick Favorites", 133)
	quick.main = main
	quick.source = panel("QuickAddContext", nil, 141)
	quick.item = panel("QuickContext", nil, 141)
	quick.choices = panel("QuickChoices", nil, 147)

	quick.body = Gui.scroller(main.root, {
		Name = "Rows",
		Position = UDim2.fromOffset(4, Helpers.headerHeight),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ZIndex = 134,
	})

	quick.empty = Gui.label(main.root, {
		Name = "Empty",
		Text = "",
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		Position = UDim2.fromOffset(10, 36),
		Size = UDim2.new(1, -20, 0, 50),
		TextSize = 13,
		ZIndex = 134,
		Font = Enum.Font.GothamMedium,
	})

	-- An empty menu with the add gesture off offers a one-click Turn on.
	local turnOn = Gui.button(main.root, "Turn on", {
		Name = "TurnOnQuickAdd",
		Position = UDim2.new(0.5, 0, 0, 92),
		AnchorPoint = Vector2.new(0.5, 0),
		Size = UDim2.fromOffset(96, 24),
		TextSize = 12,
		Visible = false,
		ZIndex = 135,
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		TextColor3 = Gui.colors.onAccent,
		Font = Enum.Font.GothamMedium,
	})
	quick.turnOn = turnOn
	Gui.corner(turnOn, 5)
end

return Parts
