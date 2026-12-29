--!strict
-- The Texture page: its scrolling frame, title and address field.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local FieldOutline = require(script.Parent.Parent.FieldOutline)
local Context = require(script.Parent.Context)

local Page = {}

-- Creates the page, the title and the address field.
function Page.create(editor: Context.Context)
	local scope = editor.scope

	local container = Gui.frame(editor.parent, {
		Name = "TexturePreview",
		Position = UDim2.fromOffset(0, 36),
		Size = UDim2.new(1, 0, 1, -36),
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		Visible = false,
	})
	editor.container = container

	local page = Gui.scroller(container, {
		Name = "Page",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(),
		ClipsDescendants = true,
	})
	editor.page = page

	local root = Gui.frame(page, {
		Name = "Content",
		Size = UDim2.fromScale(1, 0),
		BackgroundTransparency = 1,
		Visible = false,
	})
	editor.root = root

	editor.minimumHeight = 0
	local function syncPage()
		local size = PanelScale.logicalSize(container)
		local overlay = math.max(0, (container:GetAttribute("BottomOverlayHeight") :: number?) or 0)
		local height = math.max(editor.minimumHeight, size.Y)
		root.Size = UDim2.new(1, 0, 0, height)
		root.Visible = container.Visible
		page.CanvasSize = UDim2.new(1, 0, 0, height + overlay)

		if not container.Visible then
			page.ScrollingEnabled = true
		end
	end
	editor.syncPage = syncPage

	scope:track(container:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncPage))
	scope:track(container:GetPropertyChangedSignal("Visible"):Connect(syncPage))
	scope:track(container:GetAttributeChangedSignal("BottomOverlayHeight"):Connect(syncPage))
	syncPage()

	editor.title = Gui.label(root, {
		Text = "Texture",
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -184, 0, 24),
		TextSize = 14,
	})

	-- The ID field always shows what is on the emitter; pasting applies.
	local uri = Gui.textbox(root, {
		Name = "TextureSource",
		TextEditable = true,
		ClearTextOnFocus = false,
		PlaceholderText = "Paste a Roblox ID or link",
		Position = UDim2.fromOffset(12, 40),
		Size = UDim2.new(1, -24, 0, 30),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	editor.uri = uri
	uri.TextTruncate = Enum.TextTruncate.AtEnd
	scope:track(uri.Focused:Connect(function()
		uri.TextTruncate = Enum.TextTruncate.None
	end))

	scope:track(uri.FocusLost:Connect(function()
		uri.TextTruncate = Enum.TextTruncate.AtEnd
	end))

	FieldOutline.attach(uri, editor.input, scope)
	local uriPad = Instance.new("UIPadding")
	uriPad.PaddingLeft, uriPad.PaddingRight, uriPad.Parent = UDim.new(0, 10), UDim.new(0, 10), uri

	-- The last IDs set in this place; click puts one back on the emitter.
	local recentRow = Gui.frame(root, {
		Name = "RecentTextures",
		Position = UDim2.fromOffset(12, 76),
		Size = UDim2.new(1, -24, 0, 31),
		BackgroundTransparency = 1,
		-- Narrow panels show as many tiles as fit instead of spilling outside.
		ClipsDescendants = true,
		Visible = false,
	})
	editor.recentRow = recentRow

	Gui.label(recentRow, {
		Name = "Caption",
		Text = "RECENT",
		Size = UDim2.fromOffset(52, 26),
		TextSize = 10,
		TextColor3 = Gui.colors.dim,
	})
end

return Page
