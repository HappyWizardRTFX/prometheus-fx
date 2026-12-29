--!strict
-- Places cards, headings and switches on the pages.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Cards = require(script.Parent.Parent.SettingsCards)
local NewButtonSettings = require(script.Parent.Parent.NewButtonSettings)
local PanelSizeCard = require(script.Parent.Parent.PanelSizeCard)
local Context = require(script.Parent.Context)

local CardList = {}

-- Creates the pages and the functions that put cards on them.
function CardList.create(window: Context.Context)
	local scope = window.scope
	local action = window.action
	local pages = window.pages

	-- Every content card participates in the same layout; hidden graph-only
	-- cards are removed from Color's content, not placed behind disabled rows.
	local content: { [string]: { { object: GuiObject, height: number, graphOnly: boolean } } } = {}
	window.content = content

	for _, name in { "Editor", "Theme", "Panel", "Keys", "Mouse", "Emitter", "Texture", "Diagnostics" } do
		pages[name] = Gui.scroller(window.frame, {
			Name = name,
			Position = UDim2.fromOffset(8, 96),
			Size = UDim2.new(1, -16, 1, -126),
			CanvasSize = UDim2.new(),
			Visible = name == window.page,
			ZIndex = 91,
		})

		local inset = Instance.new("UIPadding")
		inset.PaddingTop, inset.PaddingBottom = UDim.new(0, 2), UDim.new(0, 2)
		inset.PaddingLeft, inset.PaddingRight = UDim.new(0, 2), UDim.new(0, 2)
		inset.Parent = pages[name]
		pages[name].AutomaticCanvasSize = Enum.AutomaticSize.Y

		local flow = Instance.new("UIListLayout")
		flow.Name, flow.SortOrder = "Rows", Enum.SortOrder.LayoutOrder
		flow.Padding = UDim.new(0, if name == "Editor" or name == "Panel" or name == "Theme" then 6 else 8)
		flow.Parent = pages[name]
		content[name] = {}
	end

	window.buttons = {}

	local function add(name: string, object: GuiObject, height: number, graphOnly: boolean?)
		table.insert(content[name], { object = object, height = height, graphOnly = graphOnly == true })
	end
	window.add = add

	local function card(name: string, id: string, height: number, graphOnly: boolean?): Frame
		local object = Cards.new(pages[name], id, height)
		add(name, object, height, graphOnly)
		return object
	end
	window.card = card

	local function section(pageName: string, id: string, text: string, spacious: boolean?)
		local height = if spacious then 31 else 24
		local row = Gui.frame(
			pages[pageName],
			{ Name = id, Size = UDim2.new(1, -6, 0, height), BackgroundTransparency = 1, ZIndex = 92 }
		)
		local label = Cards.label(row, text, 0, 18)
		label.Position, label.Size, label.TextSize, label.Font =
			UDim2.fromOffset(0, 0),
			UDim2.new(1, 0, 0, height - (if spacious then 12 else 6)),
			if spacious then 14 else 13,
			Enum.Font.GothamMedium
		label.FontFace = Font.new(label.FontFace.Family, Enum.FontWeight.SemiBold)

		Gui.paint(label, "TextColor3", Gui.colors.muted)
		label.AutomaticSize, row.AutomaticSize = Enum.AutomaticSize.Y, Enum.AutomaticSize.Y
		local padding = Instance.new("UIPadding")
		padding.PaddingTop = UDim.new(0, if spacious then 6 else 0)
		padding.PaddingBottom, padding.Parent = UDim.new(0, 6), row
		add(pageName, row, height)
	end

	section("Editor", "CurveBehavior", "Behavior — how the curve moves")
	section("Editor", "CurveRecommended", "Recommended - keep these on", true)
	section("Editor", "CurveLook", "Look — what you see on the graph", true)
	section("Editor", "CurveGame", "In the game — how exactly the game copies your curve")
	section("Panel", "PanelHeading", "Panel — the editor itself")
	section("Panel", "PanelGame", "For the game")

	local panelSize = PanelSizeCard.new(pages.Panel, scope, window.input, function()
		return window.prefs.panelScale
	end, function()
		local owner = PanelScale.panelRoot(window.scaleOwner)
		return if owner then (owner:GetAttribute("PFXPanelScaleMaximum") :: number?) or 200 else 200
	end, function(value)
		return action("PanelSize", value) ~= false
	end, function(value)
		action("PreviewPanelSize", value)
	end)
	window.panelSize = panelSize
	add("Panel", panelSize.root, 98)

	local function invoke(name: string, value: any?): boolean
		if not window.settle() then
			return false
		end

		local accepted = action(name, value) ~= false
		window.render()
		return accepted
	end
	window.invoke = invoke

	for _, name in { "Editor", "Theme", "Panel", "Keys", "Mouse" } do
		local button = Gui.button(window.tabs, "", {
			Name = name,
			Size = UDim2.fromOffset(1, 40),
			ZIndex = 92,
		})

		local kind = if name == "Editor" then "CurveTab" else if name == "Theme" then "ThemeTab" else name
		local icon = Icons.mount(button, kind, Gui.colors.muted, 16)
		icon.Name = "TabIcon"
		icon.Position = UDim2.new(0.5, 0, 0, 13)

		local caption = Cards.label(button, name, 24)
		caption.Name = "Caption"
		caption.Position, caption.Size = UDim2.fromOffset(0, 24), UDim2.new(1, 0, 0, 14)
		caption.TextSize, caption.TextXAlignment = 10, Enum.TextXAlignment.Center
		window.tabButtons[name] = button

		scope:track(button.Activated:Connect(function()
			window.setPage(if name == "Editor" then window.context().page else name)
		end))
	end
end

-- Creates the function that adds a switch, and the first switches.
function CardList.createToggles(window: Context.Context)
	local scope = window.scope
	local pages = window.pages
	local add = window.add
	local invoke = window.invoke

	local toggles: { [string]: any } = {}
	window.toggles = toggles
	local curveRowIcons = {
		Crossing = true,
		KeepRange = true,
		RefitOnRelease = true,
		ShapeBar = true,
		LifeStrip = true,
		DragValues = true,
		SnapGlow = true,
		Bump = true,
		ModeFeedback = true,
	}

	local function toggle(
		pageName: string,
		name: string,
		titleText: string,
		help: string,
		icon: string,
		graphOnly: boolean?,
		parent: Instance?
	)
		local control = Cards.toggle(
			parent or pages[pageName],
			scope,
			name,
			titleText,
			help,
			icon,
			function()
				return invoke(name)
			end,
			function(event)
				return window.examples.hit(name, event)
			end,
			if pageName == "Editor" and curveRowIcons[name]
				then "compactIcon"
				elseif
					pageName == "Editor"
					or pageName == "Diagnostics"
					or name == "ShowTooltips"
					or name == "MutedInExplorer"
				then "compact"
				else nil
		)

		window.buttons[name], toggles[name] = control.button, control

		if not parent then
			add(pageName, control.button, control.button.Size.Y.Offset, graphOnly)
		end
	end
	window.toggle = toggle

	toggle(
		"Panel",
		"ShowTooltips",
		"Show tooltips",
		"Hover hints in the editor. Settings hints always stay.",
		"Example"
	)

	local newButton = NewButtonSettings.new(pages.Panel, scope, invoke)
	window.newButton = newButton
	add("Panel", newButton.root, 72)
end

return CardList
