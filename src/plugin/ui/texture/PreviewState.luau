--!strict
-- What the picture shows now and whether it has loaded.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Geometry = require(script.Parent.Parent.TextureGeometry)
local TextureBadge = require(script.Parent.Parent.TextureBadge)
local Context = require(script.Parent.Context)

local PreviewState = {}

-- Creates the state of the picture.
function PreviewState.create(editor: Context.Context)
	local input = editor.input
	local root = editor.root
	local canvas = editor.canvas
	local image = editor.image
	local owner = editor.owner

	editor.edgesOn = true
	editor.zoom = 1
	editor.offset = Vector2.zero
	editor.intrinsic = nil
	editor.lastRendered = Vector2.zero
	editor.textureKey = {}
	editor.settledImageKey = nil
	editor.fetchedImageKey = nil
	editor.imageTimeout = nil
	editor.imageFetch = nil

	editor.identity, editor.started = "", 0
	editor.imageTarget = nil
	editor.imageObject = nil
	editor.imageEntry = nil
	editor.imageRecent = nil
	editor.imageSource = ""
	editor.sourceContent = nil
	editor.sourceKnown = nil

	local function clearImageNotifications()
		if editor.imageTimeout then
			task.cancel(editor.imageTimeout)
			editor.imageTimeout = nil
		end

		if editor.imageFetch then
			editor.imageFetch:Disconnect()
			editor.imageFetch = nil
		end
	end
	editor.clearImageNotifications = clearImageNotifications

	local function showingImage(): boolean
		return not owner.closed and root.Visible and input.widget.Enabled and editor.sourceContent ~= nil
	end
	editor.showingImage = showingImage

	editor.flipbook = nil
	local function imageReady(): boolean
		-- A hidden image under an active flipbook never reports IsLoaded; its sheet does.
		return editor.settledImageKey == editor.textureKey
			and (
				editor.fetchedImageKey == editor.textureKey
				or image.IsLoaded
				or (editor.flipbook ~= nil and editor.flipbook.sheet.IsLoaded)
			)
	end
	editor.imageReady = imageReady

	local badge = TextureBadge.new(canvas)
	editor.badge = badge
	local topControls: { GuiObject } = { badge.frame }
	editor.topControls = topControls
	local fitButtons: { TextButton } = {}
	editor.fitButtons = fitButtons
	local fitButtonWidth = 110
	editor.fitButtonWidth = fitButtonWidth
	local function verticalInsets(width: number): Vector2
		local top = 6

		for _, control in topControls do
			if control.Visible then
				top = math.max(top, control.Position.Y.Offset + control.Size.Y.Offset + 6)
			end
		end

		local button = fitButtons[1]
		local bottom = if width >= fitButtonWidth and button
			then button.Size.Y.Offset - button.Position.Y.Offset + 6
			else 6

		return Vector2.new(top, bottom)
	end
	editor.verticalInsets = verticalInsets

	local function project(): Geometry.Projection
		local viewport = PanelScale.logicalSize(canvas)
		local inset = badge.inset()

		return Geometry.project(
			viewport,
			if editor.flipbook then editor.flipbook.frameSize(editor.intrinsic) else editor.intrinsic,
			editor.zoom,
			editor.offset,
			editor.sourceContent ~= nil,
			inset,
			if editor.sourceContent and viewport.X <= 2 * inset then verticalInsets(viewport.X) else nil
		)
	end
	editor.project = project

	local function ownsSource(): boolean
		if
			owner.closed
			or not root.Visible
			or not input.widget.Enabled
			or not canvas.Visible
			or not Geometry.validSize(PanelScale.logicalSize(canvas))
			or image.Parent ~= canvas
		then
			return false
		end

		local entry = editor.imports.state().current

		if editor.imageEntry then
			return entry ~= nil and entry.id == editor.imageEntry
		elseif editor.imageRecent ~= nil then
			return entry == nil and editor.previewRecentId == editor.imageRecent
		elseif
			entry
			or editor.previewRecentId ~= nil
			or editor.imageTarget ~= editor.contextTarget
			or not editor.imageTarget
			or not editor.imageTarget:IsDescendantOf(game)
		then
			return false
		end

		local object: Object? = nil
		local address = ""
		pcall(function()
			local content = (editor.imageTarget :: any).TextureContent
			object, address = content.Object, content.Uri or ""
		end)

		if address == "" and not object then
			pcall(function()
				address = (editor.imageTarget :: any).Texture
			end)
		end

		return object == editor.imageObject and address == editor.imageSource
	end
	editor.ownsSource = ownsSource
end

return PreviewState
