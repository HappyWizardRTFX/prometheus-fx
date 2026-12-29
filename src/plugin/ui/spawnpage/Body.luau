--!strict
-- The scrolling page.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local RowFlow = require(script.Parent.Parent.RowFlow)
local ScrollFieldClip = require(script.Parent.Parent.ScrollFieldClip)
local PageContext = require(script.Parent.PageContext)

local Body = {}

-- Creates the page.
function Body.create(page: PageContext.Context)
	local scope = page.scope

	local root = Gui.frame(page.parent, {
		Name = "EmitterEditor",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		Visible = false,
		ClipsDescendants = true,
	})
	page.root = root

	local scroll = Gui.scroller(root, {
		Name = "Content",
		ClipsDescendants = true,
		Size = UDim2.fromScale(1, 1),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.None,
	})
	page.scroll = scroll
	page.clipFields = ScrollFieldClip.new(scroll, scope)

	local body = Gui.frame(scroll, {
		Name = "Body",
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -24, 0, 0),
		BackgroundTransparency = 1,
	})
	page.body = body
	RowFlow.attach(body, 6)

	local tail = Instance.new("UIPadding")
	tail.PaddingBottom, tail.Parent = UDim.new(0, 6), body

	local function syncCanvas()
		local overlay = math.max(0, (root:GetAttribute("BottomOverlayHeight") :: number?) or 0)
		scroll.CanvasSize =
			UDim2.fromOffset(0, PanelScale.logicalSize(body).Y + body.Position.Y.Offset + overlay)
	end

	scope:track(body:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncCanvas))
	scope:track(root:GetAttributeChangedSignal("BottomOverlayHeight"):Connect(syncCanvas))

	page.small = Gui.label(root, {
		Name = "SmallWindow",
		Text = "Enlarge the panel",
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
end

return Body
