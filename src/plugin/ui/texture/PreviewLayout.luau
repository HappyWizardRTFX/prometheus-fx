--!strict
-- Zoom, position and size of the picture.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Geometry = require(script.Parent.Parent.TextureGeometry)
local Dimensions = require(script.Parent.Parent.TextureDimensions)
local Context = require(script.Parent.Context)

local PreviewLayout = {}

-- Places the picture for the current zoom.
function PreviewLayout.create(editor: Context.Context)
	local canvas = editor.canvas
	local checker = editor.checker
	local image = editor.image
	local bounds = editor.bounds
	local project = editor.project
	local ownsSource = editor.ownsSource

	editor.drawable = false
	local function syncChannelSource()
		editor.channelBar.source(
			if editor.drawable
					and editor.showingImage()
					and editor.imageReady()
				then editor.textureKey
				else nil
		)
	end
	editor.syncChannelSource = syncChannelSource

	local function place(preserveFocus: boolean?)
		local hasSource = editor.sourceContent ~= nil
		local projection = project()
		editor.drawable = projection.drawable
		syncChannelSource()

		if not projection.drawable then
			image.Visible = false

			if editor.flipbook then
				editor.flipbook.project(projection, PanelScale.logicalSize(canvas))
			end

			bounds.render(false, not checker.Visible, editor.edgesOn)
			return
		end

		if preserveFocus and projection.known and projection.rendered ~= editor.lastRendered then
			editor.offset = Geometry.reframe(editor.offset, editor.lastRendered, projection.rendered)
			projection = project()
		end

		editor.offset, editor.lastRendered, editor.zoom =
			projection.offset, projection.rendered, projection.zoom
		local playing = editor.flipbook ~= nil and editor.flipbook.connections() > 0
		image.Visible = not playing

		if not playing then
			image.ScaleType = Enum.ScaleType.Fit
			image.Size = UDim2.fromOffset(projection.rendered.X, projection.rendered.Y)
			local position = editor.offset + projection.center
			image.Position = UDim2.new(0.5, position.X, 0.5, position.Y)
		end

		local window: Frame? = nil

		if editor.flipbook then
			editor.flipbook.project(projection, PanelScale.logicalSize(canvas))
			window = if playing then editor.flipbook.window else nil
		end

		bounds.render(hasSource, not checker.Visible, editor.edgesOn, window)
	end
	editor.place = place

	local dimensions = Dimensions.new(editor.scope, function(size)
		editor.intrinsic = size
		place(true)
	end, ownsSource, editor.dimensionPort)
	editor.dimensions = dimensions

	local function syncDimensions()
		dimensions.set(editor.textureKey, editor.sourceContent, editor.sourceKnown, ownsSource())
	end
	editor.syncDimensions = syncDimensions

	local function setZoom(n: number)
		if n ~= n or math.abs(n) == math.huge then
			return false
		end

		editor.zoom = math.clamp(n, 0.25, 8)
		place(true)
		return true
	end
	editor.setZoom = setZoom

	local function fit()
		editor.offset = Vector2.zero
		editor.lastRendered = Vector2.zero
		setZoom(1)
	end
	editor.fit = fit
end

-- Places everything when the size of the page changes.
function PreviewLayout.connect(editor: Context.Context)
	local scope = editor.scope
	local root = editor.root
	local canvas = editor.canvas
	local status = editor.status
	local diskCaption = editor.diskCaption
	local actionBar = editor.actionBar

	editor.layoutPreview = function()
		local top = if editor.recentRow.Visible then 108 else 76
		local reserve = if actionBar.Visible then Geometry.bottomReserve else 124
		local size = PanelScale.logicalSize(root)
		editor.channelBar.layout(size.X)

		local layout = Geometry.layout(size.X, size.Y, top, reserve)
		local width = layout.viewport.X
		local minimumCanvasHeight = 96

		if editor.sourceContent and width > 0 and width <= 2 * editor.badge.inset() then
			local margins = editor.verticalInsets(width)
			minimumCanvasHeight = math.max(minimumCanvasHeight, margins.X + margins.Y + 24)
		end

		local minimum = top + reserve + minimumCanvasHeight
		if editor.minimumHeight ~= minimum then
			editor.minimumHeight = minimum
			editor.syncPage()
		end

		local height = math.max(minimumCanvasHeight, layout.viewport.Y)
		canvas.Size = UDim2.fromOffset(width, height)
		canvas.Position = UDim2.fromOffset(12, layout.top)
		canvas.Visible = width > 0 and height > 0
		editor.background.Visible = width >= 38 and height >= 38
		editor.edges.Visible = width >= 68 and height >= 38

		for _, button in editor.fitButtons do
			-- Keep the existing short-canvas fallback: two overlay rows need their margins and4px gap.
			button.Visible = width >= editor.fitButtonWidth and height >= 64
		end

		-- Bottom reserve, top to bottom: caption, strip, action bar, status.
		diskCaption.Size = UDim2.fromOffset(math.min(110, math.max(0, size.X - 24)), 20)
		diskCaption.Position = UDim2.new(0, 12, 1, 6 - reserve)
		editor.open.Position = UDim2.new(0, 12, 1, 28 - reserve)
		editor.gallery.Position = UDim2.new(0, 78, 1, 28 - reserve)
		actionBar.Position = UDim2.new(0, 12, 1, -70)
		editor.layoutBar()

		status.Position, status.Size = UDim2.new(0, 12, 1, -30), UDim2.new(1, -24, 0, 26)
		editor.place(true)
		editor.syncDimensions()
	end

	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(editor.layoutPreview))
	scope:track(actionBar:GetPropertyChangedSignal("Visible"):Connect(editor.layoutPreview))
	editor.layoutPreview()
end

return PreviewLayout
