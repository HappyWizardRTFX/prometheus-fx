--!strict
local RunService = game:GetService("RunService")
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local PanelScale = require(script.Parent.PanelScale)
local EmptyField = require(script.Parent.EmptyField)
local Gui = require(script.Parent.Gui)
local FieldOutline = require(script.Parent.FieldOutline)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Icons = require(script.Parent.Icons)
local Import = require(script.Parent.Parent.studio.TextureImport)
local Gallery = require(script.Parent.Parent.studio.TextureGalleryStorage)
local Platform = require(script.Parent.Parent.studio.TexturePlatform)
local BatchEdit = require(script.Parent.Parent.studio.BatchEdit)
local TextureDrop = require(script.Parent.TextureDrop)
local TextureId = require(script.Parent.Parent.studio.TextureId)
local GridMemory = require(script.Parent.Parent.studio.TextureGridMemory)
local Action = require(script.Parent.ActionLease)
local Geometry = require(script.Parent.TextureGeometry)
local Bounds = require(script.Parent.TextureBounds)
local Dimensions = require(script.Parent.TextureDimensions)
local Channels = require(script.Parent.TextureChannels)
local ChannelBar = require(script.Parent.TextureChannelBar)
local TextureBadge = require(script.Parent.TextureBadge)
local Flipbook = require(script.Parent.Parent.studio.FlipbookProperties)
local FlipbookView = require(script.Parent.FlipbookView)
local ContentProvider = game:GetService("ContentProvider")
local TextService = game:GetService("TextService")
local Help = require(script.Parent.HelpContent)
local Names = require(script.Parent.Parent.editor.ShortcutNames)
local View = {}
type TextureRef = TextureId.TextureRef
type RecentHistory = {
	record: (string, (boolean) -> (boolean, string?)) -> (boolean, string?),
	notice: (string, boolean) -> (),
}
type RecentTile = {
	id: TextureRef,
	tile: TextButton,
	picture: ImageLabel,
	marker: TextLabel,
}
export type QuickTarget = {
	target: Instance,
	members: { Instance }?,
	allowed: ((Instance) -> boolean)?,
	current: () -> boolean,
}
type FlipbookOptions = {
	sync: () -> boolean,
	memory: GridMemory.Store,
	record: FlipbookView.Record?,
	quickTarget: (() -> QuickTarget?)?,
	quickOpen: ((Instance?) -> boolean)?,
}
local function actionWidth(text: string): number
	return math.ceil(TextService:GetTextSize(text, 12, Enum.Font.GothamMedium, Vector2.new(4096, 26)).X) + 24
end
function View.new(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	hint: ((TextButton, string) -> ())?,
	openSettings: (() -> boolean)?,
	ports: Platform.Ports?,
	dimensionPort: Dimensions.Port?,
	recent: TextureId.Recent?,
	fitChords: (() -> { string })?,
	recentHistory: RecentHistory?,
	captureSelection: (() -> () -> boolean)?,
	groupTargets: (() -> ({ Instance }?, ((Instance) -> boolean)?))?,
	flipbookOptions: FlipbookOptions?,
	galleryStorage: Gallery.Store?,
	acknowledgeRecent: ((Instance?, TextureRef) -> ())?,
	channelPorts: Channels.Ports?
)
	local container = Gui.frame(parent, {
		Name = "TexturePreview",
		Position = UDim2.fromOffset(0, 36),
		Size = UDim2.new(1, 0, 1, -36),
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		Visible = false,
	})
	local page = Gui.scroller(container, {
		Name = "Page",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(),
		ClipsDescendants = true,
	})
	local root = Gui.frame(page, {
		Name = "Content",
		Size = UDim2.fromScale(1, 0),
		BackgroundTransparency = 1,
		Visible = false,
	})
	local minimumHeight = 0
	local function syncPage()
		local size = PanelScale.logicalSize(container)
		local overlay = math.max(0, (container:GetAttribute("BottomOverlayHeight") :: number?) or 0)
		local height = math.max(minimumHeight, size.Y)
		root.Size = UDim2.new(1, 0, 0, height)
		root.Visible = container.Visible
		page.CanvasSize = UDim2.new(1, 0, 0, height + overlay)
		if not container.Visible then
			page.ScrollingEnabled = true
		end
	end
	scope:track(container:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncPage))
	scope:track(container:GetPropertyChangedSignal("Visible"):Connect(syncPage))
	scope:track(container:GetAttributeChangedSignal("BottomOverlayHeight"):Connect(syncPage))
	syncPage()
	local title = Gui.label(root, {
		Text = "Texture",
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -184, 0, 24),
		TextSize = 14,
	})
	-- T1: the ID field always shows what is on the emitter; pasting applies.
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
	uri.TextTruncate = Enum.TextTruncate.AtEnd
	scope:track(uri.Focused:Connect(function()
		uri.TextTruncate = Enum.TextTruncate.None
	end))
	scope:track(uri.FocusLost:Connect(function()
		uri.TextTruncate = Enum.TextTruncate.AtEnd
	end))
	FieldOutline.attach(uri, input, scope)
	local uriPad = Instance.new("UIPadding")
	uriPad.PaddingLeft, uriPad.PaddingRight, uriPad.Parent = UDim.new(0, 10), UDim.new(0, 10), uri
	-- T2: last IDs set in this place; click puts one back on the emitter.
	local recentRow = Gui.frame(root, {
		Name = "RecentTextures",
		Position = UDim2.fromOffset(12, 76),
		Size = UDim2.new(1, -24, 0, 31),
		BackgroundTransparency = 1,
		-- Narrow panels show as many tiles as fit instead of spilling outside.
		ClipsDescendants = true,
		Visible = false,
	})
	Gui.label(recentRow, {
		Name = "Caption",
		Text = "RECENT",
		Size = UDim2.fromOffset(52, 26),
		TextSize = 10,
		TextColor3 = Gui.colors.dim,
	})
	local canvas = Gui.frame(root, {
		Name = "ImageCanvas",
		Position = UDim2.fromOffset(12, 148),
		Size = UDim2.new(1, -24, 1, -320),
		BackgroundColor3 = Gui.colors.black,
		BackgroundTransparency = 0,
		ClipsDescendants = true,
		Active = true,
	})
	-- Keep native texture zoom exclusive; the page scrolls over its other
	-- controls/blank space and via its scrollbar, not over the zoom canvas.
	scope:track(canvas.MouseEnter:Connect(function()
		page.ScrollingEnabled = false
	end))
	scope:track(canvas.MouseLeave:Connect(function()
		page.ScrollingEnabled = true
	end))
	local checker =
		Gui.frame(canvas, { Name = "Checkerboard", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })
	for y = 0, 11 do
		for x = 0, 11 do
			Gui.frame(checker, {
				Size = UDim2.fromScale(1 / 12, 1 / 12),
				Position = UDim2.fromScale(x / 12, y / 12),
				BackgroundColor3 = if (x + y) % 2 == 0
					then Gui.tint("checkerLight", Gui.colors.checkerLight)
					else Gui.tint("checkerDark", Gui.colors.checkerDark),
			})
		end
	end
	local image = Instance.new("ImageLabel")
	image.Name = "Texture"
	image:SetAttribute("PFXUserColor", true)
	image.BackgroundTransparency = 1
	image.ImageColor3 = Gui.colors.white
	image.ScaleType = Enum.ScaleType.Fit
	image.Size = UDim2.fromScale(1, 1)
	image.AnchorPoint = Vector2.new(0.5, 0.5)
	image.Position = UDim2.fromScale(0.5, 0.5)
	image.ZIndex = 2
	image.Parent = canvas
	local bounds = Bounds.new(canvas, image, scope)
	local empty = EmptyField.new(canvas, { variant = "Texture" })
	local preferBlack = false
	local status = Gui.label(root, {
		Text = "",
		Position = UDim2.new(0, 12, 1, -78),
		Size = UDim2.new(1, -24, 0, 40),
		TextSize = 10,
		TextWrapped = true,
	})
	local repaint: () -> () = function() end
	local observedTarget: Flipbook.Source? = nil
	local observedContent: Content? = nil
	local captureUpload: (() -> Import.UploadDestination?)? = nil
	local imports = Import.new(
		function()
			repaint()
		end,
		ports,
		nil,
		groupTargets,
		function()
			return if captureUpload then captureUpload() else nil
		end,
		galleryStorage
	)
	local function removeGalleryEntry(id: string): boolean
		if imports.state().busy then
			return false
		end
		local record = flipbookOptions and flipbookOptions.record
		local entry = imports.findEntry(id)
		if not entry or not imports.remove(id, record ~= nil) then
			return false
		end
		if record then
			record("Remove From Disk image", function()
				return imports.restoreEntry(id)
			end, function()
				return imports.remove(id, true)
			end, function(redo)
				return imports.canReplayRemoval(entry, redo)
			end)
		end
		return true
	end
	local contextTarget: Instance? = nil
	local owner = { closed = false, message = "", emit = function() end }
	local actions: { [TextButton]: any } = {}
	local function action(
		button: TextButton,
		run: () -> boolean?,
		right: (() -> boolean?)?,
		ownerScope: Scope.Scope?
	)
		actions[button] = Action.bind(
			button,
			ownerScope or scope,
			input,
			function()
				return { owner = owner, epoch = imports.generation(), revision = imports.generation() }
			end,
			imports.generation,
			function()
				return root.Visible
			end,
			run,
			right,
			nil,
			if right then "galleryRemove" else nil
		)
	end
	-- T4: everything about files from disk lives in one strip and one bar.
	local diskCaption = Gui.button(root, "FROM DISK", {
		Name = "DiskCaption",
		Size = UDim2.fromOffset(110, 20),
		BackgroundTransparency = 1,
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutoButtonColor = false,
	})
	Gui.label(diskCaption, {
		Name = "Caption",
		Text = diskCaption.Text,
		TextSize = 12,
		Font = diskCaption.Font,
		Position = UDim2.fromOffset(0, 2),
		Size = UDim2.new(1, 0, 0, 16),
		TextColor3 = diskCaption.TextColor3,
		TextXAlignment = Enum.TextXAlignment.Left,
	})
	diskCaption.Text = ""
	diskCaption:SetAttribute("HintOnly", true)
	local actionBar = Gui.frame(root, {
		Name = "DiskActions",
		Size = UDim2.new(1, -24, 0, 34),
		BackgroundColor3 = Gui.tint("noticeSurface", Gui.colors.textureNotice),
		-- Even on an extremely narrow panel nothing draws outside the bar.
		ClipsDescendants = true,
		Visible = false,
	})
	Gui.corner(actionBar, 7)
	Gui.frame(actionBar, {
		Name = "TemporaryAccent",
		Position = UDim2.fromOffset(1, 3),
		Size = UDim2.new(0, 2, 1, -6),
		BackgroundColor3 = Gui.tint("curve", Gui.colors.curve),
		Interactable = false,
	})
	local banner = Gui.label(actionBar, {
		Name = "TemporaryNotice",
		Text = "",
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(1, -16, 1, 0),
		TextSize = 10,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = Gui.colors.noticeText,
	})
	local function barButton(name: string, text: string, _width: number, primary: boolean?): TextButton
		local button = Gui.button(actionBar, text, {
			Name = name,
			AnchorPoint = Vector2.new(1, 0.5),
			Size = UDim2.fromOffset(actionWidth(text), 26),
			TextSize = 12,
			BackgroundColor3 = if primary
				then Gui.tint("accent", Gui.colors.accent)
				else Gui.tint("buttonFill", Gui.colors.textureButton),
			TextColor3 = if primary then Gui.colors.onAccent else Gui.colors.text,
			Font = Enum.Font.GothamMedium,
		})
		Gui.corner(button, 5)
		return button
	end
	local tryOn = barButton("TryOnEmitter", "Try on", 58)
	tryOn.BackgroundTransparency = 1
	Gui.stroke(tryOn, Gui.tint("border", Gui.colors.border))
	local upload = barButton("UploadTexture", "Upload", 62, true)
	local use = barButton("UseOnEmitter", "Use on emitter", 100)
	local restore = barButton("RestoreTexturePreview", "Stop try-on", 78)
	restore.BackgroundTransparency = 1
	Gui.stroke(restore, Gui.tint("border", Gui.colors.border))
	local remove = barButton("RemoveSessionImage", "Remove", 62)
	remove.BackgroundTransparency = 1
	-- Left to right inside the bar; the visible ones are packed to the right.
	local barOrder = { restore, remove, tryOn, upload, use }
	type Label = { full: string, wide: number, short: string, narrow: number }
	local labels: { [TextButton]: Label } = {
		[tryOn] = {
			full = "Try on",
			wide = actionWidth("Try on"),
			short = "Try on",
			narrow = actionWidth("Try on"),
		},
		[upload] = {
			full = "Upload",
			wide = actionWidth("Upload"),
			short = "Upload",
			narrow = actionWidth("Upload"),
		},
		[use] = {
			full = "Use on emitter",
			wide = actionWidth("Use on emitter"),
			short = "Use",
			narrow = actionWidth("Use"),
		},
		[restore] = {
			full = "Stop try-on",
			wide = actionWidth("Stop try-on"),
			short = "Stop try-on",
			narrow = actionWidth("Stop try-on"),
		},
		[remove] = {
			full = "Remove",
			wide = actionWidth("Remove"),
			short = "Remove",
			narrow = actionWidth("Remove"),
		},
	}
	-- Right-anchored, so a resize never needs a render. Narrow bars use short
	-- labels, then drop Remove (RMB on the gallery tile still removes).
	local function layoutBar()
		local available = math.max(0, PanelScale.logicalSize(root).X - 24 - 12)
		local wanted: { TextButton } = {}
		for _, button in barOrder do
			if button:GetAttribute("Wanted") then
				table.insert(wanted, button)
			end
		end
		local function total(compact: boolean): number
			local sum = 0
			for _, button in wanted do
				sum += (if compact then labels[button].narrow else labels[button].wide) + 4
			end
			return sum
		end
		local compact = total(false) > available
		if compact and total(true) > available then
			local index = table.find(wanted, remove)
			if index then
				table.remove(wanted, index)
			end
		end
		local right = 4
		for _, button in barOrder do
			button.Visible = table.find(wanted, button) ~= nil
		end
		for index = #wanted, 1, -1 do
			local button = wanted[index]
			local label = labels[button]
			button.Text = if compact then label.short else label.full
			button.Size = UDim2.fromOffset(if compact then label.narrow else label.wide, 26)
			button.Position = UDim2.new(1, -right, 0.5, 0)
			right += button.Size.X.Offset + 4
		end
		banner.Size = UDim2.new(1, -(right + 8), 1, 0)
	end
	local open = Gui.button(root, "+  Open", {
		Name = "OpenFromDisk",
		Size = UDim2.fromOffset(60, 58),
		TextSize = 10,
		BackgroundTransparency = 1,
		TextColor3 = Gui.colors.muted,
	})
	Gui.corner(open, 7)
	require(script.Parent.ButtonFeedback).attach(open).diskHover(Gui.stroke(open, Gui.colors.textureStroke))
	local gallery = Instance.new("ScrollingFrame")
	gallery.Name, gallery.BackgroundTransparency, gallery.BorderSizePixel = "SessionGallery", 1, 0
	gallery.Position, gallery.Size = UDim2.new(0, 78, 1, -134), UDim2.new(1, -90, 0, 67)
	gallery.ScrollBarThickness, gallery.ScrollingDirection = 3, Enum.ScrollingDirection.X
	gallery.Parent = root
	local galleryScope = Scope.new()
	local gallerySignature = ""
	local function rebuildGallery()
		local state = imports.state()
		local signature = tostring(state.selected)
		for _, entry in state.entries do
			signature ..= ":" .. entry.id .. "=" .. tostring(entry.assetId)
		end
		if signature == gallerySignature then
			return
		end
		gallerySignature = signature
		galleryScope:destroy()
		galleryScope = Scope.new()
		for _, child in gallery:GetChildren() do
			if child:IsA("TextButton") then
				actions[child] = nil
			end
			child:Destroy()
		end
		for index, entry in state.entries do
			local button = Gui.button(gallery, "", {
				Name = "Image_" .. entry.id,
				Position = UDim2.fromOffset(3 + (index - 1) * 66, 3),
				Size = UDim2.fromOffset(60, 58),
				BackgroundColor3 = Gui.tint("canvas", Gui.colors.canvas),
			})
			local thumbnail = Instance.new("ImageLabel")
			thumbnail.BackgroundTransparency, thumbnail.ImageContent, thumbnail.ScaleType =
				1, Import.content(entry), Enum.ScaleType.Fit
			thumbnail.Position, thumbnail.Size, thumbnail.Parent =
				UDim2.fromOffset(2, 2), UDim2.new(1, -4, 1, -18), button
			Gui.label(button, {
				Text = entry.name,
				Position = UDim2.new(0, 2, 1, -16),
				Size = UDim2.new(1, -4, 0, 14),
				TextSize = 10,
				TextTruncate = Enum.TextTruncate.AtEnd,
			})
			Gui.corner(button, 7)
			Gui.stroke(
				button,
				if state.selected ~= entry.id
					then Gui.tint("border", Gui.colors.border)
					elseif entry.assetId then Gui.tint("accent", Gui.colors.accent, nil, true)
					else Gui.colors.curve,
				if state.selected == entry.id then 2 else 1
			)
			if entry.assetId then
				local tag = Gui.label(button, {
					Name = "Uploaded",
					Text = "ID",
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -3, 0, 3),
					Size = UDim2.fromOffset(18, 12),
					TextSize = 10,
					Font = Enum.Font.GothamBold,
					TextColor3 = Gui.colors.textureOk,
					BackgroundColor3 = Gui.tint("selection", Gui.colors.textureSelection),
					BackgroundTransparency = 0,
					TextXAlignment = Enum.TextXAlignment.Center,
				})
				Gui.corner(tag, 6)
			end
			action(button, function()
				return imports.select(entry.id)
			end, function()
				return removeGalleryEntry(entry.id)
			end, galleryScope)
		end
		gallery.CanvasSize = UDim2.fromOffset(#state.entries * 66, 0)
	end
	-- T1/T2: the ID field and Recent write the emitter's Texture (one Undo each).
	local recentList: { TextureRef } = {}
	local recentRevision = 0
	local recentLoad: thread? = nil
	local previewRecentId: TextureRef? = nil
	local recentPreviewFlipbook: Flipbook.Patch? = nil
	local function clearRecentPreview()
		previewRecentId = nil
		recentPreviewFlipbook = nil
	end
	local idNote = ""
	local layoutPreview: () -> () = function() end
	local recentScope = Scope.new()
	local function emitterUri(): string
		local id = TextureId.current(contextTarget)
		return if id then TextureId.uri(id) else TextureId.address(contextTarget)
	end
	local rebuildRecent: () -> () = function() end
	local idRequest = 0
	local pendingLookup: { id: TextureRef, current: () -> boolean }? = nil
	type TargetContext = {
		target: Instance?,
		selectionIsCurrent: (() -> boolean)?,
		members: { Instance }?,
		allowed: ((Instance) -> boolean)?,
	}
	local function captureContext(): TargetContext
		local target = contextTarget
		local selectionIsCurrent = if captureSelection then captureSelection() else nil
		local members, allowed
		if groupTargets then
			members, allowed = groupTargets()
		end
		return {
			target = target,
			selectionIsCurrent = selectionIsCurrent,
			members = members,
			allowed = allowed,
		}
	end
	local function contextIsCurrent(context: TargetContext): boolean
		return not scope.destroyed
			and context.target ~= nil
			and context.target == contextTarget
			and container.Visible
			and input.widget.Enabled
			and (not context.selectionIsCurrent or context.selectionIsCurrent())
	end
	local function editRecent(change: TextureId.RecentEdit): boolean
		local values = if recent then recent.edit(change) else change(table.clone(recentList))
		if not values then
			return false
		end
		recentRevision += 1
		recentList = values
		if previewRecentId ~= nil and not table.find(recentList, previewRecentId) then
			clearRecentPreview()
		end
		return true
	end
	local localFlipbook: { emitter: Flipbook.Source, texture: Content, patch: Flipbook.Patch }? = nil
	local function syncGrid(): boolean
		return not flipbookOptions or flipbookOptions.sync()
	end
	local function previewPatch(emitter: Flipbook.Source?): Flipbook.Patch?
		local current = localFlipbook
		if
			emitter
			and current
			and current.emitter == emitter
			and current.texture == emitter.TextureContent
		then
			return current.patch
		end
		return nil
	end
	local function setPreviewPatch(emitter: Flipbook.Source?, patch: Flipbook.Patch?)
		localFlipbook = if emitter and patch
			then { emitter = emitter, texture = emitter.TextureContent, patch = patch }
			else nil
	end
	local function rememberGrid(id: TextureRef?, emitter: Flipbook.Source?, patch: Flipbook.Patch?)
		if not id or not flipbookOptions or not patch or patch.layout == nil then
			return
		end
		local state = Flipbook.read(emitter, patch)
		flipbookOptions.memory.write(id, state)
	end
	local function applyId(
		id: TextureRef,
		uploaded: boolean?,
		captured: TargetContext?,
		flipbook: Flipbook.Patch?,
		fromRecent: boolean?
	): boolean
		local context = captured or captureContext()
		local target = context.target
		if RunService:IsRunning() or not target or not contextIsCurrent(context) then
			return false
		end
		if pendingLookup and pendingLookup.id == id and pendingLookup.current() then
			return false
		end
		idRequest += 1
		pendingLookup = nil
		local request = idRequest
		local members, allowed = context.members, context.allowed
		local galleryGeneration, gallerySelection = imports.generation(), imports.state().selected
		local previewAtStart = recentPreviewFlipbook
		local function current(): boolean
			return request == idRequest and contextIsCurrent(context)
		end
		local restored = flipbook
		local function resolvePatch(imageId: TextureRef): Flipbook.Patch?
			if fromRecent and flipbookOptions then
				restored = flipbookOptions.memory.read(imageId)
			end
			return if syncGrid() then restored else nil
		end
		local ok, failure, resolvedId
		if uploaded and not members then
			ok, failure = TextureId.apply(target, id, nil, current, resolvePatch(id))
			resolvedId = if ok then id else nil
		else
			local lookup = { id = id, current = current }
			pendingLookup = lookup
			local timeout = task.delay(5, function()
				if pendingLookup == lookup then
					local valid = current()
					idRequest += 1
					pendingLookup = nil
					if valid then
						idNote = "Could not verify this image. Try again."
						repaint()
					end
				end
			end)
			local plans, issue, resolved = TextureId.resolvePlans(
				members or { target },
				id,
				if uploaded
					then function(requested)
						return requested, nil
					end
					else Platform.resolveImage,
				current,
				allowed,
				resolvePatch
			)
			pcall(task.cancel, timeout)
			if plans and current() then
				local changed, problem = BatchEdit.apply(plans, "Set texture", current)
				ok, failure, resolvedId = changed ~= nil, problem, resolved
			else
				ok, failure = false, issue
			end
		end
		if not current() then
			if request == idRequest then
				pendingLookup = nil
			end
			return false
		end
		pendingLookup = nil
		if ok and resolvedId then
			local appliedImageId = resolvedId
			if acknowledgeRecent then
				acknowledgeRecent(target, appliedImageId)
			end
			local emitter = Flipbook.source(target)
			if emitter and TextureId.current(emitter) == appliedImageId then
				if observedTarget == emitter then
					observedContent = emitter.TextureContent
				end
				idNote = ""
				-- Publish before settings I/O can yield to a newer Texture action.
				setPreviewPatch(emitter, if syncGrid() then nil else restored)
				if recentPreviewFlipbook == previewAtStart or previewRecentId == appliedImageId then
					clearRecentPreview()
				end
				if
					imports.generation() == galleryGeneration
					and imports.state().selected == gallerySelection
				then
					imports.deselect()
				end
				repaint()
			end
			if uploaded then
				rememberGrid(appliedImageId, emitter, flipbook)
			end
			editRecent(function(latest)
				return TextureId.push(latest, appliedImageId)
			end)
		else
			idNote = failure or "The texture could not be set."
		end
		rebuildRecent()
		repaint()
		return ok == true
	end
	local function authorFlipbook(
		context: TargetContext,
		patch: Flipbook.Patch?,
		current: () -> boolean,
		imageId: TextureRef?,
		label: string?
	): (boolean, string?)
		local plans: { BatchEdit.Plan } = {}
		local sources: { Instance } = context.members or (if context.target then { context.target } else {})
		if #sources == 0 or not current() then
			return false, "Select an emitter first."
		end
		local allowed = context.allowed
		for _, member in ipairs(sources) do
			local plan, issue = TextureId.prepare(member, imageId, patch)
			if not plan then
				return false, issue
			end
			if allowed then
				local guard = plan.guard
				plan.guard = function()
					return guard() and allowed(member)
				end
			end
			table.insert(plans, plan)
		end
		local count, issue = BatchEdit.apply(
			plans,
			label or (if patch and patch.speed ~= nil then "Flipbook speed" else "Flipbook layout"),
			current
		)
		return count ~= nil, issue
	end
	local function editFlipbook(patch: Flipbook.Patch, explicit: QuickTarget?): boolean
		local ok, issue = false, nil :: string?
		local entry = if explicit then nil else imports.state().current
		local record = flipbookOptions and flipbookOptions.record
		local actionName = if patch.speed ~= nil then "Flipbook speed" else "Flipbook layout"
		if entry then
			local before = entry.flipbook
			ok, issue = imports.editFlipbook(patch)
			local after = entry.flipbook
			if ok and record and after ~= before then
				record(actionName, function()
					return imports.replaceFlipbook(entry, after, before)
				end, function()
					return imports.replaceFlipbook(entry, before, after)
				end, function(redo)
					return not scope.destroyed
						and imports.canReplayFlipbook(entry, if redo then before else after)
				end)
			end
		elseif not explicit and previewRecentId ~= nil then
			local previewed = previewRecentId
			local emitter = Flipbook.source(contextTarget)
			local before = recentPreviewFlipbook
			local merged = table.clone(before or {} :: Flipbook.Patch)
			for key, value in patch do
				(merged :: any)[key] = value
			end
			local state, problem = Flipbook.read(emitter, merged)
			if state and state.FlipbookLayout == Enum.ParticleFlipbookLayout.None then
				merged.speed = nil
			end
			ok, issue = problem == nil, problem
			if ok then
				recentPreviewFlipbook = merged
				if record then
					local function current(): boolean
						return not scope.destroyed and previewRecentId == previewed
					end
					local function replay(from: Flipbook.Patch?, to: Flipbook.Patch?): boolean
						if not current() or recentPreviewFlipbook ~= from then
							return false
						end
						recentPreviewFlipbook = to
						if container.Visible then
							repaint()
						end
						return true
					end
					record(actionName, function()
						return replay(merged, before)
					end, function()
						return replay(before, merged)
					end, current)
				end
			end
		else
			local context: TargetContext = if explicit
				then { target = explicit.target, members = explicit.members, allowed = explicit.allowed }
				else captureContext()
			local function ownsTarget(): boolean
				return if explicit then explicit.current() else contextIsCurrent(context)
			end
			local emitter = Flipbook.source(context.target)
			local before = previewPatch(emitter)
			local merged = table.clone(before or {} :: Flipbook.Patch)
			for key, value in patch do
				(merged :: any)[key] = value
			end
			if syncGrid() then
				ok, issue = authorFlipbook(context, merged, ownsTarget)
				if ok then
					if before then
						setPreviewPatch(emitter, nil)
					end
					rememberGrid(TextureId.current(emitter), emitter, merged)
				end
			elseif emitter and ownsTarget() then
				local _, problem = Flipbook.read(emitter, merged)
				ok, issue = problem == nil, problem
				if ok then
					setPreviewPatch(emitter, merged)
					if record then
						local texture = emitter.TextureContent
						local function current()
							return ownsTarget() and emitter.TextureContent == texture
						end
						local function replay(from: Flipbook.Patch?, to: Flipbook.Patch?): boolean
							if not current() or previewPatch(emitter) ~= from then
								return false
							end
							setPreviewPatch(emitter, to)
							if container.Visible and contextTarget == emitter then
								repaint()
							end
							return true
						end
						record(actionName, function()
							return replay(merged, before)
						end, function()
							return replay(before, merged)
						end, current)
					end
					if patch.layout then
						rememberGrid(TextureId.current(emitter), emitter, merged)
					end
				end
			end
		end
		idNote = if ok then "" else issue or "The flipbook could not be changed."
		if not explicit or (container.Visible and contextTarget == explicit.target) then
			repaint()
		end
		return ok
	end
	captureUpload = function(): Import.UploadDestination?
		local context = captureContext()
		local target = context.target
		if not target or not contextIsCurrent(context) then
			return nil
		end
		local originals: { TextureId.Snapshot } = {}
		local sources: { Instance } = context.members or { target }
		for _, object in ipairs(sources) do
			local source = Flipbook.source(object)
			if source then
				table.insert(originals, TextureId.snapshot(source))
			end
		end
		return function(id, patch, ownsUpload)
			local function current(): boolean
				return ownsUpload() and contextIsCurrent(context)
			end
			local appliedPatch = if syncGrid() then patch else nil
			for _, before in originals do
				local conflict = TextureId.conflict(before, appliedPatch)
				if conflict then
					return false, conflict
				end
			end
			local plans, issue = TextureId.resolvePlans(context.members or { target }, id, function(requested)
				return requested
			end, current, context.allowed, appliedPatch)
			if not plans then
				return false, issue
			end
			local count, problem = BatchEdit.apply(plans, "Upload texture", current)
			if count ~= nil then
				if acknowledgeRecent then
					acknowledgeRecent(target, id)
				end
				local emitter = Flipbook.source(target)
				-- Acknowledge the owned write before Recent or grid settings can yield.
				if emitter and observedTarget == emitter and TextureId.current(emitter) == id then
					observedContent = emitter.TextureContent
					idNote = ""
				end
				setPreviewPatch(emitter, if syncGrid() then nil else patch)
				clearRecentPreview()
				rememberGrid(id, emitter, patch)
				editRecent(function(latest)
					return TextureId.push(latest, id)
				end)
				return true, nil
			end
			return false, problem
		end
	end
	local function useRecent(id: TextureRef): boolean
		return applyId(id, nil, nil, nil, true)
	end
	local function previewRecent(id: TextureRef): boolean
		if scope.destroyed or owner.closed or not table.find(recentList, id) then
			return false
		end
		idNote = ""
		if previewRecentId == id then
			clearRecentPreview()
		elseif id == TextureId.current(contextTarget) then
			clearRecentPreview()
			imports.deselect()
		else
			imports.deselect()
			previewRecentId = id
			recentPreviewFlipbook = (if flipbookOptions then flipbookOptions.memory.read(id) else nil)
				or { layout = Enum.ParticleFlipbookLayout.None }
		end
		rebuildRecent()
		repaint()
		return true
	end
	local function recentClick(event: InputObject, tile: TextButton, id: TextureRef): boolean
		if not container.Visible or input.active or input:isBlocked(event, tile) then
			return false
		end
		if recentHistory and recent and input:matches("removeRecent", event, "click", tile) then
			if not input:claimPress(event) then
				return false
			end
			input:blockPress(event)
			local oldIndex = table.find(recentList, id)
			if not oldIndex then
				return false
			end
			local history = recentHistory
			local originalIndex = oldIndex
			local function replay(removed: boolean): (boolean, string?)
				local edited = false
				local hadPreview = previewRecentId == id
				local confirmed = editRecent(function(list)
					local already = table.find(list, id)
					if not removed and not already then
						edited = true
						table.insert(list, math.min(originalIndex, #list + 1), id)
						if #list > TextureId.recentLimit then
							table.remove(list)
						end
					elseif removed and already then
						edited = true
						table.remove(list, already)
					end
					return list
				end)
				if not confirmed then
					return false, "Could not update Recent."
				end
				rebuildRecent()
				if hadPreview and previewRecentId ~= id then
					repaint()
				end
				if edited and container.Visible then
					history.notice(
						if removed then "Removed from Recent · Ctrl+Z" else "Restored to Recent",
						true
					)
				end
				return true, nil
			end
			local removed, failure = history.record("PFX: Remove from Recent", replay)
			if not removed and failure then
				history.notice(failure, false)
			end
			return removed
		elseif input:matches("previewRecent", event, "click", tile) then
			if not input:claimPress(event) then
				return false
			end
			input:blockPress(event)
			return previewRecent(id)
		end
		return false
	end
	local previousRecent = ""
	local checks: { RecentTile } = {}
	local checking = false
	local function checkTiles()
		if checking then
			return
		end
		checking = true
		task.defer(function()
			while not scope.destroyed and #checks > 0 do
				local item = table.remove(checks, 1)
				if not item then
					break
				end
				local kind = if type(item.id) == "number" then Platform.classify(item.id) else nil
				if
					not scope.destroyed
					and item.tile.Parent == recentRow
					and kind
					and kind ~= Enum.AssetType.Image.Value
				then
					item.picture.Visible, item.marker.Visible = false, true
					item.tile:SetAttribute(
						"Hint",
						TextureId.uri(item.id)
							.. (if kind == Enum.AssetType.Decal.Value
								then " · Decal ID — use Copy Texture ID · "
								else " · not an image (" .. Platform.assetTypeName(kind) .. ") · ")
							.. Help.combo("removeRecent", input.mouseSettings)
							.. ": remove"
					)
				end
			end
			checking = false
		end)
	end
	rebuildRecent = function()
		if scope.destroyed or owner.closed then
			return
		end
		local current = TextureId.current(contextTarget)
		local removeCombo = Help.combo("removeRecent", input.mouseSettings)
		local previewCombo = Help.combo("previewRecent", input.mouseSettings)
		local signature = tostring(current)
			.. ":"
			.. tostring(previewRecentId)
			.. ":"
			.. removeCombo
			.. ":"
			.. previewCombo
			.. ":"
			.. table.concat(recentList, ",")
		if signature == previousRecent then
			return
		end
		previousRecent = signature
		table.clear(checks)
		recentScope:destroy()
		recentScope = Scope.new()
		for _, child in recentRow:GetChildren() do
			if child:IsA("TextButton") then
				child:Destroy()
			end
		end
		for index, id in recentList do
			local tile = Gui.button(recentRow, "", {
				Name = "Recent_" .. TextureId.storageKey(id),
				Position = UDim2.fromOffset(56 + (index - 1) * 30, 0),
				Size = UDim2.fromOffset(26, 26),
				BackgroundTransparency = 1,
				AutoButtonColor = false,
				ClipsDescendants = false,
			})
			local corner = tile:FindFirstChildOfClass("UICorner")
			if corner then
				corner:Destroy()
			end
			if type(id) == "number" then
				Registry.tag(tile, "Texture.Asset:" .. TextureId.storageKey(id))
			end
			local active = id == current
			local previewed = id == previewRecentId
			local picture = Instance.new("ImageLabel")
			picture.BackgroundTransparency, picture.ScaleType = 1, Enum.ScaleType.Fit
			picture.Name = "Picture"
			picture.Position, picture.Size = UDim2.fromOffset(0, 0), UDim2.fromScale(1, 1)
			picture.Interactable = false
			picture.Image, picture.Parent = TextureId.uri(id), tile
			picture.ImageTransparency = if active or previewed then 0 else 0.3
			if active then
				local bar = Gui.frame(tile, {
					Name = "SelectedBar",
					Position = UDim2.fromOffset(0, 28),
					Size = UDim2.fromOffset(26, 3),
					BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
					Interactable = false,
				})
				local radius = Instance.new("UICorner")
				radius.CornerRadius = UDim.new(0.5, 0)
				radius.Parent = bar
			end
			if previewed then
				Gui.corner(picture, 3)
				local frame = Gui.frame(tile, {
					Name = "PreviewOutline",
					Size = UDim2.fromScale(1, 1),
					BackgroundTransparency = 1,
					Interactable = false,
					ZIndex = picture.ZIndex + 2,
				})
				Gui.corner(frame, 3)
				local outline = Gui.stroke(frame, Gui.tint("selectedStroke", Gui.colors.accent), 2)
				outline.Name = "PreviewStroke"
				outline.BorderStrokePosition = Enum.BorderStrokePosition.Inner
				outline.Transparency = 0
			end
			if not active and not previewed then
				recentScope:track(tile.MouseEnter:Connect(function()
					picture.ImageTransparency = 0
				end))
				recentScope:track(tile.MouseLeave:Connect(function()
					picture.ImageTransparency = 0.3
				end))
			end
			local marker = Gui.label(tile, {
				Name = "UnknownTexture",
				Text = "?",
				Size = UDim2.fromScale(1, 1),
				TextSize = 12,
				TextColor3 = Gui.colors.dim,
				TextXAlignment = Enum.TextXAlignment.Center,
				Visible = false,
			})
			table.insert(checks, { id = id, tile = tile, picture = picture, marker = marker })
			if hint then
				local previewTip = if previewCombo ~= "" and previewCombo ~= "Off"
					then " · " .. previewCombo .. (if previewed then ": stop preview" else ": preview only")
					else ""
				hint(
					tile,
					TextureId.uri(id)
						.. " · Click: use on emitter"
						.. previewTip
						.. " · "
						.. removeCombo
						.. ": remove from Recent"
				)
			end
			recentScope:track(tile.InputBegan:Connect(function(event)
				recentClick(event, tile, id)
			end))
			recentScope:track(tile.Activated:Connect(function(event)
				if not input:isBlocked(event, tile) then
					useRecent(id)
				end
			end))
		end
		checkTiles()
		local shown = #recentList > 0
		if recentRow.Visible ~= shown then
			recentRow.Visible = shown
			layoutPreview()
		end
	end
	local drop = TextureDrop.new(container, scope, input, applyId, function()
		return contextTarget ~= nil and contextTarget:IsDescendantOf(game)
	end)
	-- A texture-bearing object picked in Explorer is offered in one click while
	-- the emitter stays pinned. The port is abstract: { label, uri, apply }.
	local sourceOffer: { label: string, uri: string, apply: () -> boolean }? = nil
	local useSource = Gui.button(canvas, "", {
		Name = "UseExplorerTexture",
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.new(1, -16, 0, 22),
		TextSize = 10,
		TextTruncate = Enum.TextTruncate.AtEnd,
		Visible = false,
		ZIndex = 20,
	})
	Gui.corner(useSource, 5)
	action(useSource, function()
		local offer = sourceOffer
		return offer ~= nil and offer.apply()
	end)
	do
		local registry = Registry.of(useSource)
		if registry then
			registry:exclude(useSource, "Use Explorer texture", "Helper")
		end
	end
	local function offerSource(offer: { label: string, uri: string, apply: () -> boolean }?)
		sourceOffer = offer
		useSource.Text = if offer then "Use texture from " .. offer.label else ""
		useSource.Visible = offer ~= nil
	end
	local uriBefore = ""
	local edit: { context: TargetContext, initial: string, changed: boolean }? = nil
	local function beginEdit()
		idRequest += 1
		pendingLookup, edit, idNote = nil, nil, ""
		local context = captureContext()
		imports.deselect()
		local shown = if previewRecentId ~= nil then TextureId.uri(previewRecentId) else emitterUri()
		uriBefore = shown
		if uri.Text ~= shown then
			uri.Text = shown
		end
		edit = { context = context, initial = shown, changed = false }
	end
	local function explicitId(id: TextureRef, context: TargetContext): boolean
		return context.members ~= nil or id ~= TextureId.current(context.target)
	end
	scope:track(uri.Focused:Connect(function()
		if not edit and uri:IsFocused() then
			beginEdit()
		end
	end))
	scope:track(uri:GetPropertyChangedSignal("Text"):Connect(function()
		local before, text = uriBefore, uri.Text
		uriBefore = text
		local draft = edit
		if before == text or not draft or not uri:IsFocused() or not contextIsCurrent(draft.context) then
			return
		end
		draft.changed = true
		-- A paste applies at once. Typing and deleting wait for focus loss.
		local id = TextureId.pasted(before, text)
		if id and explicitId(id, draft.context) then
			edit = nil
			uri:ReleaseFocus(false)
			applyId(id, nil, draft.context)
		end
	end))
	scope:track(uri.FocusLost:Connect(function(enterPressed: boolean, cause: InputObject?)
		if uri:IsFocused() then
			return
		end
		local draft = edit
		edit = nil
		if
			not draft
			or not contextIsCurrent(draft.context)
			or (cause and cause.KeyCode == Enum.KeyCode.Escape)
		then
			repaint()
			return
		end
		local text = uri.Text
		if draft.changed or text ~= draft.initial or (enterPressed and previewRecentId ~= nil) then
			local id = TextureId.parse(text)
			if id then
				if explicitId(id, draft.context) then
					applyId(id, nil, draft.context)
				end
			elseif text ~= "" and text ~= emitterUri() then
				idNote = "Not a Roblox image ID or link."
			end
		end
		repaint()
	end))
	-- RMB: select the whole ID. Prepare the text first, so a late Focused event
	-- cannot reset the selection; while already editing, keep what was typed.
	local function selectAllId(): boolean
		if not contextTarget then
			return false
		end
		if not uri:IsFocused() or not edit or not contextIsCurrent(edit.context) then
			beginEdit()
		end
		uri:CaptureFocus()
		uri.SelectionStart, uri.CursorPosition = 1, #uri.Text + 1
		return true
	end
	scope:track(uri.InputBegan:Connect(function(event)
		if input:matches("textureID", event, nil, uri) and not input:isBlocked(event, uri) then
			selectAllId()
		end
	end))
	Registry.tag(open, "Texture.OpenFromDisk")
	action(open, imports.importFiles)
	action(tryOn, imports.tryOn)
	action(restore, function()
		imports.restore()
		return true
	end)
	action(upload, imports.upload)
	-- P498 item 10: Studio's own setting blocks local-plugin uploads; the plugin cannot
	-- change it, so this card shows the exact path, a copyable name and a retry.
	local permissionCard = Gui.frame(root, {
		Name = "UploadPermissionHelp",
		Position = UDim2.new(0, 12, 1, -134),
		Size = UDim2.new(1, -24, 0, 96),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Visible = false,
		ZIndex = 30,
	})
	Gui.corner(permissionCard, 7)
	Gui.stroke(permissionCard, Gui.tint("accent", Gui.colors.accent))
	Gui.label(permissionCard, {
		Name = "Title",
		Text = "Fix in Studio Settings",
		Position = UDim2.fromOffset(10, 6),
		Size = UDim2.new(1, -20, 0, 14),
		TextSize = 11,
		Font = Enum.Font.GothamMedium,
		ZIndex = 31,
	})
	Gui.label(permissionCard, {
		Name = "Path",
		Text = "File > Studio Settings (Alt+S) > Studio, then turn on:",
		Position = UDim2.fromOffset(10, 22),
		Size = UDim2.new(1, -20, 0, 14),
		TextSize = 10,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 31,
	})
	local settingName = Gui.textbox(permissionCard, {
		Name = "SettingName",
		Text = "Allow Local Plugins To Create Assets",
		TextEditable = false,
		Position = UDim2.fromOffset(10, 40),
		Size = UDim2.new(1, -20, 0, 20),
		TextSize = 10,
		Font = Enum.Font.Code,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 31,
	})
	settingName:SetAttribute("Hint", "Select and copy, then paste into the Studio Settings search")
	local retryUpload = Gui.button(permissionCard, "Turned on — Retry Upload", {
		Name = "RetryUpload",
		Position = UDim2.fromOffset(10, 66),
		Size = UDim2.new(1, -20, 0, 22),
		TextSize = 11,
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		TextColor3 = Gui.colors.onAccent,
		Font = Enum.Font.GothamMedium,
		ZIndex = 31,
	})
	Gui.corner(retryUpload, 5)
	action(retryUpload, imports.upload)
	do
		local registry = Registry.of(retryUpload)
		if registry then
			registry:exclude(retryUpload, "Retry upload", "Helper")
		end
	end
	action(use, function()
		local entry = imports.state().current
		return entry ~= nil
			and entry.assetId ~= nil
			and applyId(entry.assetId :: number, true, nil, entry.flipbook)
	end)
	action(remove, function()
		local entry = imports.state().current
		return entry ~= nil and removeGalleryEntry(entry.id)
	end)
	if hint then
		hint(
			open,
			"Open up to 16 PNG or JPG files totaling 64 MiB. Images over the saved gallery limit stay for this session."
		)
		hint(tryOn, "Try this image on the selected emitters. You can keep editing them in any tab.")
		hint(
			upload,
			"Upload explicitly from a locally loaded plugin when supported. Otherwise use Asset Manager."
		)
		hint(remove, "Remove the selected From Disk image. Ctrl+Z restores it.")
		hint(use, "Put the uploaded image on the emitter (one Ctrl+Z).")
		hint(diskCaption, "The saved gallery holds up to 2 MiB of encoded image data across Studio restarts.")
		hint(restore, "Stop trying on. The emitter shows its own texture again.")
	end
	local edgesOn = true
	local zoom = 1
	local offset = Vector2.zero
	local intrinsic: Vector2? = nil
	local lastRendered = Vector2.zero
	local textureKey: any = {}
	local settledImageKey: any = nil
	local fetchedImageKey: any = nil
	local imageTimeout: thread? = nil
	local imageFetch: RBXScriptConnection? = nil
	local identity, started = "", 0
	local imageTarget: Instance? = nil
	local imageObject: Object? = nil
	local imageEntry: string? = nil
	local imageRecent: TextureRef? = nil
	local imageSource = ""
	local sourceContent: Content? = nil
	local sourceKnown: Vector2? = nil
	local function clearImageNotifications()
		if imageTimeout then
			task.cancel(imageTimeout)
			imageTimeout = nil
		end
		if imageFetch then
			imageFetch:Disconnect()
			imageFetch = nil
		end
	end
	local function showingImage(): boolean
		return not owner.closed and root.Visible and input.widget.Enabled and sourceContent ~= nil
	end
	local flipbook: typeof(FlipbookView.new(nil :: any, nil :: any, nil :: any, nil :: any))? = nil
	local function imageReady(): boolean
		-- A hidden image under an active flipbook never reports IsLoaded; its sheet does.
		return settledImageKey == textureKey
			and (
				fetchedImageKey == textureKey
				or image.IsLoaded
				or (flipbook ~= nil and flipbook.sheet.IsLoaded)
			)
	end
	local badge = TextureBadge.new(canvas)
	local topControls: { GuiObject } = { badge.frame }
	local fitButtons: { TextButton } = {}
	local fitButtonWidth = 110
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
	local function project(): Geometry.Projection
		local viewport = PanelScale.logicalSize(canvas)
		local inset = badge.inset()
		return Geometry.project(
			viewport,
			if flipbook then flipbook.frameSize(intrinsic) else intrinsic,
			zoom,
			offset,
			sourceContent ~= nil,
			inset,
			if sourceContent and viewport.X <= 2 * inset then verticalInsets(viewport.X) else nil
		)
	end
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
		local entry = imports.state().current
		if imageEntry then
			return entry ~= nil and entry.id == imageEntry
		elseif imageRecent ~= nil then
			return entry == nil and previewRecentId == imageRecent
		elseif
			entry
			or previewRecentId ~= nil
			or imageTarget ~= contextTarget
			or not imageTarget
			or not imageTarget:IsDescendantOf(game)
		then
			return false
		end
		local object: Object? = nil
		local address = ""
		pcall(function()
			local content = (imageTarget :: any).TextureContent
			object, address = content.Object, content.Uri or ""
		end)
		if address == "" and not object then
			pcall(function()
				address = (imageTarget :: any).Texture
			end)
		end
		return object == imageObject and address == imageSource
	end
	local drawable = false
	local channelBar: ChannelBar.Bar
	local function syncChannelSource()
		channelBar.source(if drawable and showingImage() and imageReady() then textureKey else nil)
	end
	local function place(preserveFocus: boolean?)
		local hasSource = sourceContent ~= nil
		local projection = project()
		drawable = projection.drawable
		syncChannelSource()
		if not projection.drawable then
			image.Visible = false
			if flipbook then
				flipbook.project(projection, PanelScale.logicalSize(canvas))
			end
			bounds.render(false, not checker.Visible, edgesOn)
			return
		end
		if preserveFocus and projection.known and projection.rendered ~= lastRendered then
			offset = Geometry.reframe(offset, lastRendered, projection.rendered)
			projection = project()
		end
		offset, lastRendered, zoom = projection.offset, projection.rendered, projection.zoom
		local playing = flipbook ~= nil and flipbook.connections() > 0
		image.Visible = not playing
		if not playing then
			image.ScaleType = Enum.ScaleType.Fit
			image.Size = UDim2.fromOffset(projection.rendered.X, projection.rendered.Y)
			local position = offset + projection.center
			image.Position = UDim2.new(0.5, position.X, 0.5, position.Y)
		end
		local window: Frame? = nil
		if flipbook then
			flipbook.project(projection, PanelScale.logicalSize(canvas))
			window = if playing then flipbook.window else nil
		end
		bounds.render(hasSource, not checker.Visible, edgesOn, window)
	end
	local dimensions = Dimensions.new(scope, function(size)
		intrinsic = size
		place(true)
	end, ownsSource, dimensionPort)
	local function syncDimensions()
		dimensions.set(textureKey, sourceContent, sourceKnown, ownsSource())
	end
	local function setZoom(n: number)
		if n ~= n or math.abs(n) == math.huge then
			return false
		end
		zoom = math.clamp(n, 0.25, 8)
		place(true)
		return true
	end
	local function fit()
		offset = Vector2.zero
		lastRendered = Vector2.zero
		setZoom(1)
	end
	-- T3: calm canvas overlays. Background is an icon toggle, not a label.
	local function ghost(name: string, text: string, size: Vector2): TextButton
		local button = Gui.button(canvas, text, {
			Name = name,
			Size = UDim2.fromOffset(size.X, size.Y),
			TextSize = 11,
			BackgroundColor3 = Gui.tint("textureWell", Gui.colors.textureWell),
			BackgroundTransparency = 0.25,
			TextColor3 = Gui.colors.muted,
			ZIndex = 4,
		})
		Gui.corner(button, 5)
		return button
	end
	local background = ghost("PreviewBackground", "", Vector2.new(26, 26))
	background.AnchorPoint, background.Position = Vector2.new(1, 0), UDim2.new(1, -6, 0, 6)
	local checkerOn = Icons.mount(background, "CheckerOn", Gui.colors.muted, 16)
	local checkerOff = Icons.mount(background, "CheckerOff", Gui.colors.muted, 16)
	checkerOff.Visible = false
	local edges = ghost("PreviewEdges", "", Vector2.new(26, 26))
	edges.AnchorPoint, edges.Position = Vector2.new(1, 0), UDim2.new(1, -36, 0, 6)
	local edgesIcon = Icons.mount(edges, "TextureEdges", Gui.colors.muted, 16)
	local noEdgesIcon = Icons.mount(edges, "TextureEdgesOff", Gui.colors.muted, 16)
	noEdgesIcon.Visible = false
	edges:SetAttribute("Hint", "Texture edges: on")
	if hint then
		hint(edges, "Texture edges: on")
	end
	local function toggleEdges()
		edgesOn = not edgesOn
		edgesIcon.Visible, noEdgesIcon.Visible = edgesOn, not edgesOn
		edges:SetAttribute("Hint", if edgesOn then "Texture edges: on" else "Texture edges: off")
		place()
	end
	Registry.control(edges, scope, "Texture.Edges", "Texture edges", "Texture", "TextureEdges", toggleEdges)
	scope:track(edges.Activated:Connect(toggleEdges))
	local function quickSource(): (QuickTarget?, Flipbook.State?, string?)
		local disk = if container.Visible then imports.state().current else nil
		if disk and ((disk.uri and disk.uri ~= "") or disk.image) then
			return nil, Flipbook.read(Flipbook.source(contextTarget), disk.flipbook), nil
		end
		if container.Visible and previewRecentId ~= nil then
			return nil, Flipbook.read(Flipbook.source(contextTarget), recentPreviewFlipbook), nil
		end
		local target = if flipbookOptions and flipbookOptions.quickTarget
			then flipbookOptions.quickTarget()
			else nil
		local emitter = if target then Flipbook.source(target.target) else nil
		if not emitter then
			return nil, nil, "Select a particle emitter."
		end
		if emitter.TextureContent == Content.none then
			return nil, nil, "Assign a texture first."
		end
		return target, Flipbook.read(emitter, previewPatch(emitter)), nil
	end
	local function captureQuick(): (Flipbook.State?, ((Flipbook.Patch) -> (boolean, string?))?)
		local target, state = quickSource()
		if not state then
			return nil, nil
		end
		local disk = if target then nil else imports.state().current
		local recentPreview = if target or disk then nil else previewRecentId
		local emitter = Flipbook.source(if target then target.target else nil)
		local content = if emitter then emitter.TextureContent else nil
		local sync = syncGrid()
		local function apply(patch: Flipbook.Patch): (boolean, string?)
			local nextTarget, latest = quickSource()
			local changed = "The flipbook changed. Reopen this favorite."
			if
				scope.destroyed
				or not input.widget.Enabled
				or not latest
				or syncGrid() ~= sync
				or (target and (not nextTarget or nextTarget.target ~= target.target or not target.current()))
				or (emitter and emitter.TextureContent ~= content)
				or (disk and (not container.Visible or imports.state().current ~= disk))
				or (recentPreview ~= nil and (not container.Visible or previewRecentId ~= recentPreview))
			then
				return false, changed
			end
			for _, field in Flipbook.fields do
				if (state :: any)[field] ~= (latest :: any)[field] then
					return false, changed
				end
			end
			local ok = editFlipbook(patch, target)
			return ok, if ok then nil else idNote
		end
		return state, apply
	end
	local preview = FlipbookView.new(canvas, scope, input, {
		ghost = ghost,
		hint = hint,
		apply = editFlipbook,
		record = if flipbookOptions then flipbookOptions.record else nil,
		smallParent = container,
		quick = if flipbookOptions
				and flipbookOptions.quickTarget
				and flipbookOptions.quickOpen
			then {
				poll = function(command)
					local _, state, reason = quickSource()
					if not state then
						return false, reason
					end
					local x, y = Flipbook.grid(state)
					if command == "Play" and x * y <= 1 then
						return false, "Choose a layout with more than one frame."
					end
					return true, nil
				end,
				open = function()
					local target, state = quickSource()
					local quickOpen = flipbookOptions.quickOpen
					return state ~= nil
						and quickOpen ~= nil
						and quickOpen(if target then target.target else nil)
				end,
				apply = function(patch)
					local target, state = quickSource()
					return state ~= nil and editFlipbook(patch, target)
				end,
				current = function()
					local _, state = quickSource()
					return if state then state.FlipbookLayout.Name else nil
				end,
				capture = captureQuick,
			}
			else nil,
		notice = function(message)
			idNote = message
			repaint()
		end,
		place = function()
			place(true)
		end,
		source = function()
			return if ownsSource() then sourceContent else nil, Geometry.validSize(intrinsic) or imageReady()
		end,
	})
	flipbook = preview
	local function showChannelStatus(text: string)
		if showingImage() and drawable and imageReady() and idNote == "" and not permissionCard.Visible then
			local state = imports.state()
			if not state.busy then
				status.Text = if text ~= "" then text else state.status
			end
		end
	end
	local channels = Channels.new(image, preview.sheet, function()
		if not sourceContent or scope.destroyed or not ownsSource() then
			return nil, nil, false
		end
		if imageEntry then
			local entry = imports.state().current
			if not entry or Import.content(entry) ~= sourceContent then
				return nil, nil, false
			end
		end
		return textureKey, sourceContent, imageReady()
	end, function(text, mask)
		channelBar.paint(mask)
		showChannelStatus(text)
	end, channelPorts)
	channelBar = ChannelBar.new(root, title, scope, input, hint, actions, channels)
	scope:track(page:GetPropertyChangedSignal("CanvasPosition"):Connect(channelBar.close))
	local function deactivateChannels()
		channelBar.source(nil)
		channels.invalidate()
	end
	for _, control in { background, edges, preview.layout, preview.play } do
		table.insert(topControls, control)
	end
	table.insert(topControls, preview.caption)
	bounds.watch(preview.window)
	local settings = Gui.button(
		root,
		"",
		{ Name = "Settings", Position = UDim2.new(1, -38, 0, 8), Size = UDim2.fromOffset(26, 26) }
	)
	Icons.mount(settings, "Settings", Gui.colors.muted)
	settings:SetAttribute("PFXLongHintDelay", true)
	if hint then
		hint(settings, "Settings — Change how the editor looks and works.")
	end
	settings.Visible = openSettings ~= nil
	scope:track(settings.Activated:Connect(function()
		if openSettings then
			openSettings()
		end
	end))
	Registry.tag(settings, "OpenSettings")
	local function syncBackground()
		checker.Visible = empty.Visible or not preferBlack
		checkerOn.Visible, checkerOff.Visible = not preferBlack, preferBlack
		background:SetAttribute(
			"Hint",
			if preferBlack
				then "Background: dark — Switch back to the checkerboard behind the texture."
				else "Background: checker — Switch to a dark background behind the texture."
		)
	end
	local function setBlack(black: boolean)
		preferBlack = black
		syncBackground()
		place()
	end
	if hint then
		hint(background, "Background: checker — Switch to a dark background behind the texture.")
	end
	Registry.control(
		background,
		scope,
		"Texture.Background",
		"Preview background",
		"Texture",
		"CheckerOn",
		function()
			setBlack(not preferBlack)
		end
	)
	local registry = Registry.of(diskCaption)
	if registry then
		registry:exclude(diskCaption, "FROM DISK", "Label")
	end
	scope:track(background.Activated:Connect(function()
		setBlack(not preferBlack)
	end))
	scope:track(canvas:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		place(true)
		syncDimensions()
	end))
	canvas:SetAttribute("PFXWheelOwner", "Texture")
	scope:track(canvas.InputChanged:Connect(function(event)
		if
			event.UserInputType == Enum.UserInputType.MouseWheel
			and not input.active
			and ownsSource()
			and not input:modalBlocked(canvas)
		then
			setZoom(zoom * (if Input.wheelDelta(event) > 0 then 1.25 else 1 / 1.25))
		end
	end))
	local function beginPan(event: InputObject): boolean
		local projection = project()
		if
			not input:matches("panTexture", event, "drag", canvas)
			or event.UserInputState ~= Enum.UserInputState.Begin
			or input.active
			or input:modalBlocked(canvas)
			or input.blockedButton == event.UserInputType
			or not ownsSource()
			or not projection.known
			or projection.limit == Vector2.zero
			or not input:claimPress(event)
		then
			return false
		end
		local before = offset
		local captured = textureKey
		input:begin(event, canvas, function(_, delta)
			if captured ~= textureKey or not ownsSource() then
				input:finish(true)
				return
			end
			offset = before + delta
			place()
		end, function(cancel)
			if cancel and captured == textureKey then
				offset = before
				place()
			end
		end, true)
		return true
	end
	scope:track(canvas.InputBegan:Connect(beginPan))
	for i, label in { "Fit", "-", "+" } do
		local button = ghost(
			if i == 1 then "FitTexture" else if i == 2 then "ZoomOut" else "ZoomIn",
			label,
			Vector2.new(30, 22)
		)
		button.AnchorPoint, button.Position = Vector2.new(1, 1), UDim2.new(1, -6 - (3 - i) * 34, 1, -6)
		table.insert(fitButtons, button)
		if hint then
			hint(button, if i == 1 then "Fit texture" else if i == 2 then "Zoom out" else "Zoom in")
		end
		local function zoomAction()
			if i == 1 then
				fit()
			else
				setZoom(zoom * (if i == 2 then 1 / 1.25 else 1.25))
			end
		end
		Registry.control(
			button,
			scope,
			"Texture." .. button.Name,
			if i == 1 then "Fit texture" elseif i == 2 then "Zoom out" else "Zoom in",
			"Texture",
			nil,
			zoomAction
		)
		scope:track(button.Activated:Connect(zoomAction))
	end
	layoutPreview = function()
		local top = if recentRow.Visible then 108 else 76
		local reserve = if actionBar.Visible then Geometry.bottomReserve else 124
		local size = PanelScale.logicalSize(root)
		channelBar.layout(size.X)
		local layout = Geometry.layout(size.X, size.Y, top, reserve)
		local width = layout.viewport.X
		local minimumCanvasHeight = 96
		if sourceContent and width > 0 and width <= 2 * badge.inset() then
			local margins = verticalInsets(width)
			minimumCanvasHeight = math.max(minimumCanvasHeight, margins.X + margins.Y + 24)
		end
		local minimum = top + reserve + minimumCanvasHeight
		if minimumHeight ~= minimum then
			minimumHeight = minimum
			syncPage()
		end
		local height = math.max(minimumCanvasHeight, layout.viewport.Y)
		canvas.Size = UDim2.fromOffset(width, height)
		canvas.Position = UDim2.fromOffset(12, layout.top)
		canvas.Visible = width > 0 and height > 0
		background.Visible = width >= 38 and height >= 38
		edges.Visible = width >= 68 and height >= 38
		for _, button in fitButtons do
			-- Keep the existing short-canvas fallback: two overlay rows need their margins and4px gap.
			button.Visible = width >= fitButtonWidth and height >= 64
		end
		-- Bottom reserve, top to bottom: caption, strip, action bar, status.
		diskCaption.Size = UDim2.fromOffset(math.min(110, math.max(0, size.X - 24)), 20)
		diskCaption.Position = UDim2.new(0, 12, 1, 6 - reserve)
		open.Position = UDim2.new(0, 12, 1, 28 - reserve)
		gallery.Position = UDim2.new(0, 78, 1, 28 - reserve)
		actionBar.Position = UDim2.new(0, 12, 1, -70)
		layoutBar()
		status.Position, status.Size = UDim2.new(0, 12, 1, -30), UDim2.new(1, -24, 0, 26)
		place(true)
		syncDimensions()
	end
	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(layoutPreview))
	scope:track(actionBar:GetPropertyChangedSignal("Visible"):Connect(layoutPreview))
	layoutPreview()
	local function cancelRecentLoad()
		local worker = recentLoad
		recentLoad = nil
		if worker and worker ~= coroutine.running() then
			pcall(task.cancel, worker)
		end
	end
	local function readRecent()
		if not recent or owner.closed or scope.destroyed then
			return
		end
		cancelRecentLoad()
		local revision, placeId = recentRevision, game.PlaceId
		local ids, available, provisional = recent.read(true)
		if scope.destroyed or owner.closed or recentRevision ~= revision or game.PlaceId ~= placeId then
			return
		end
		if available ~= false or provisional then
			recentList = ids
			local droppedPreview = previewRecentId ~= nil and not table.find(recentList, previewRecentId)
			if droppedPreview then
				clearRecentPreview()
			end
			rebuildRecent()
			if droppedPreview then
				repaint()
			end
		end
		if available ~= false then
			return
		end
		recentLoad = task.defer(function()
			local loaded, ready = recent.read()
			if recentLoad ~= coroutine.running() then
				return
			end
			recentLoad = nil
			if
				ready ~= false
				and not scope.destroyed
				and not owner.closed
				and recentRevision == revision
				and game.PlaceId == placeId
			then
				recentList = loaded
				local droppedPreview = previewRecentId ~= nil and not table.find(recentList, previewRecentId)
				if droppedPreview then
					clearRecentPreview()
				end
				rebuildRecent()
				if droppedPreview then
					repaint()
				end
			end
		end)
	end
	if recent then
		scope:track(game:GetPropertyChangedSignal("PlaceId"):Connect(function()
			recentRevision += 1
			recentList = {}
			local droppedPreview = previewRecentId ~= nil
			clearRecentPreview()
			rebuildRecent()
			if droppedPreview then
				repaint()
			end
			readRecent()
		end))
	end
	readRecent()
	-- Identity, not the Name: two emitters can share a name.
	local recentTarget: Instance? = nil
	local recentId: TextureRef? = nil
	local observer: RBXScriptConnection? = nil
	local function observe(target: Flipbook.Source?)
		if observedTarget == target then
			return
		end
		if observer then
			observer:Disconnect()
		end
		observedTarget = target
		observedContent = if target then target.TextureContent else nil
		local repaintQueued = false
		observer = if target
			then target.Changed:Connect(function(name)
				if
					repaintQueued
					or (
						not Flipbook.managed[name]
						and name ~= "FlipbookMode"
						and name ~= "Texture"
						and name ~= "TextureContent"
					)
				then
					return
				end
				repaintQueued = true
				task.defer(function()
					repaintQueued = false
					if not owner.closed and observedTarget == target then
						local content = target.TextureContent
						if content ~= observedContent then
							observedContent = content
							clearRecentPreview()
							if imports.preview.texture(target) == nil then
								imports.deselect()
							end
						end
					end
					if not owner.closed and observedTarget == target and root.Visible then
						repaint()
					end
				end)
			end)
			else nil
	end
	local function render(target: Instance?)
		-- App changes the public container before rendering. With deferred signals,
		-- its visibility notification has not reached the content frame yet.
		syncPage()
		local rows = { { combo = "Click", result = "Fit texture" } }
		local chords: { string } = if fitChords then fitChords() else {}
		for _, chord in chords do
			if chord ~= "" then
				table.insert(rows, { combo = Names.display(chord), result = "Fit texture" })
			end
		end
		Help.apply(fitButtons[1], { title = "Fit texture", paragraphs = {}, rows = rows, width = 200 })
		local switched = target ~= contextTarget
		if switched or (pendingLookup and not pendingLookup.current()) then
			idRequest += 1
			pendingLookup = nil
			idNote = ""
		end
		if switched then
			clearRecentPreview()
		end
		contextTarget = target
		if localFlipbook and not previewPatch(Flipbook.source(target)) then
			localFlipbook = nil
		end
		uri.TextEditable = target ~= nil
		if switched or (edit and not contextIsCurrent(edit.context)) then
			-- Discard before releasing focus; the callback can run immediately.
			edit = nil
			if uri:IsFocused() then
				uri:ReleaseFocus()
			end
		end
		local active = root.Visible and input.widget.Enabled
		local particle = Flipbook.source(target)
		imports.setContext(target, active)
		observe(particle)
		if not active then
			deactivateChannels()
			if flipbook then
				flipbook.deactivate()
			end
			dimensions.pause()
			return
		end
		local state = imports.state()
		local entry = state.current
		if entry then
			clearRecentPreview()
		end
		if previewRecentId ~= nil and not table.find(recentList, previewRecentId) then
			clearRecentPreview()
		end
		empty.Visible = not entry
			and previewRecentId == nil
			and (not target or not target:IsDescendantOf(game))
		syncBackground()
		local anyCopy, matching = imports.selectionPreview(entry)
		local copy = anyCopy and matching and previewRecentId == nil
		local uploaded = entry ~= nil and entry.assetId ~= nil
		open.Active = not state.busy
		open.Text = if state.busy then "Working..." else "+  Open"
		local isolated, reason = imports.availability()
		tryOn:SetAttribute("Wanted", entry ~= nil and not uploaded and not copy)
		upload:SetAttribute("Wanted", entry ~= nil and not uploaded)
		use:SetAttribute("Wanted", uploaded)
		remove:SetAttribute("Wanted", entry ~= nil)
		restore:SetAttribute("Wanted", anyCopy)
		tryOn.Active, upload.Active = entry ~= nil and isolated, not state.busy and entry ~= nil
		use.Active, remove.Active = uploaded and target ~= nil, entry ~= nil and not state.busy
		actionBar.Visible = entry ~= nil or anyCopy
		layoutBar()
		banner.Text = if copy or (anyCopy and previewRecentId ~= nil)
			then "Trying on · in place"
			else if entry
					and not isolated
					and not uploaded
				then reason or "Temporary preview unavailable here."
				else if entry
					then entry.name .. (if uploaded then " · uploaded" else " · preview only")
					else ""
		local badgeChanged = badge.set(
			if copy
				then "Trying"
				elseif uploaded then "Uploaded"
				elseif entry then "File"
				elseif previewRecentId ~= nil then "Recent"
				elseif target and emitterUri() ~= "" then "Emitter"
				else nil
		)
		-- Deferred FocusLost still needs the actual text of the current draft.
		if not uri:IsFocused() and not edit then
			uri.Text = if entry and entry.assetId
				then TextureId.uri(entry.assetId)
				elseif entry then entry.name .. " · from disk"
				elseif previewRecentId ~= nil then TextureId.uri(previewRecentId)
				else emitterUri()
			uriBefore = uri.Text
		end
		local currentId = TextureId.current(target)
		if target ~= recentTarget or currentId ~= recentId then
			recentTarget, recentId = target, currentId
		end
		rebuildRecent()
		rebuildGallery()
		if not entry and previewRecentId == nil and (not target or not target:IsDescendantOf(game)) then
			deactivateChannels()
			local hadImage = imageTarget ~= nil
				or imageEntry ~= nil
				or imageRecent ~= nil
				or identity ~= ""
				or sourceContent ~= nil
			if input.activeSurface == canvas then
				input:finish(true)
			end
			dimensions.pause()
			if flipbook then
				flipbook.sync(false, Flipbook.read(nil), Enum.ParticleFlipbookMode.Loop, hadImage)
			end
			image.Image = ""
			status.Text = state.status
			identity = ""
			imageTarget = nil
			imageEntry, imageRecent, imageObject, imageSource, sourceContent, sourceKnown, intrinsic =
				nil, nil, nil, "", nil, nil, nil
			if hadImage then
				clearImageNotifications()
				textureKey = {}
				dimensions.set(textureKey, nil, nil, false)
				layoutPreview()
			end
			return
		end
		local content: any = nil
		local hasContent = false
		local source = ""
		if entry then
			content = Import.content(entry)
			hasContent, source = true, content.Uri or ""
		elseif previewRecentId ~= nil then
			source = TextureId.uri(previewRecentId)
			content = if source ~= "" then Content.fromUri(source) else nil
			hasContent = content ~= nil
		else
			pcall(function()
				content = (target :: any).TextureContent
				hasContent = content.SourceType ~= Enum.ContentSourceType.None
				source = content.Uri or ""
			end)
		end
		if source == "" and previewRecentId == nil and target and not (hasContent and content.Object) then
			pcall(function()
				source = (target :: any).Texture
			end)
		end
		local object: Object? = if hasContent then content.Object else nil
		local key = (if entry then entry.id else "")
			.. ":"
			.. (if entry then tostring(entry.assetId) else "")
			.. ":"
			.. (if not entry and previewRecentId ~= nil then tostring(previewRecentId) else "")
			.. ":"
			.. source
		local imageChanged = target ~= imageTarget or key ~= identity or object ~= imageObject
		local flipbookChanged = false
		if flipbook then
			local flipbookState = Flipbook.read(
				particle,
				if entry
					then entry.flipbook
					elseif previewRecentId ~= nil then recentPreviewFlipbook
					else previewPatch(particle)
			)
			flipbookChanged = flipbook.sync(
				hasContent or source ~= "",
				flipbookState,
				if particle then particle.FlipbookMode else Enum.ParticleFlipbookMode.Loop,
				imageChanged
			)
		end
		-- The same picture reached again (Recent tile to emitter) keeps its loaded state.
		local sameImage = imageChanged
			and target == imageTarget
			and imageReady()
			and source == imageSource
			and object == imageObject
		if imageChanged then
			if not sameImage then
				deactivateChannels()
			end
			if input.activeSurface == canvas then
				input:finish(true)
			end
			dimensions.pause()
			clearImageNotifications()
			imageTarget = target
			imageObject, imageEntry, imageRecent, imageSource =
				object, if entry then entry.id else nil, if entry then nil else previewRecentId, source
			sourceContent = if hasContent
				then content
				else if source ~= "" then Content.fromUri(source) else nil
			sourceKnown = if entry then entry.size else nil
			intrinsic = sourceKnown or dimensions.cached(sourceContent)
			if sameImage then
				fetchedImageKey, settledImageKey = textureKey, textureKey
			else
				textureKey = {}
			end
			identity = key
			started = os.clock()
			fit()
			local ok = pcall(function()
				if hasContent then
					(image :: any).ImageContent = content
				else
					image.Image = source
				end
			end)
			if not ok then
				image.Image = source
			end
			-- IsLoaded can still describe the previous image in the assignment frame.
			local assignedKey = textureKey
			if source ~= "" then
				local observed, signal =
					pcall(ContentProvider.GetAssetFetchStatusChangedSignal, ContentProvider, source)
				if observed then
					imageFetch = signal:Connect(function(fetchStatus)
						if textureKey == assignedKey and fetchStatus == Enum.AssetFetchStatus.Success then
							fetchedImageKey = assignedKey
							if settledImageKey == assignedKey and showingImage() then
								repaint()
							end
						end
					end)
				end
				if Platform.cachedTextureStatus(source) == Enum.AssetFetchStatus.Success then
					fetchedImageKey = assignedKey
				end
			end
			task.delay(0, function()
				if not owner.closed and textureKey == assignedKey then
					settledImageKey = assignedKey
					if object and image.ImageContent.Object == object then
						fetchedImageKey = assignedKey
					end
					if showingImage() then
						repaint()
					end
				end
			end)
			if sourceContent then
				imageTimeout = task.delay(15.1, function()
					imageTimeout = nil
					if textureKey == assignedKey and showingImage() then
						repaint()
					end
				end)
			end
		end
		if imageChanged or badgeChanged or flipbookChanged then
			layoutPreview()
		else
			syncDimensions()
		end
		status.Text = if idNote ~= ""
			then idNote
			elseif state.status ~= "" or state.busy then state.status
			else if source == "" and not hasContent
				then "No texture"
				else if not drawable
					then "Resize the panel to preview this texture."
					else if imageReady()
						then ""
						else if os.clock() - started > 15
							then "Texture unavailable or access restricted"
							else "Loading texture..."
		permissionCard.Visible = state.permissionBlocked == true
		if permissionCard.Visible then
			status.Text = ""
		end
		syncChannelSource()
		if channels.message() ~= "" then
			showChannelStatus(channels.message())
		end
	end
	repaint = function()
		render(contextTarget)
	end
	scope:track(image:GetPropertyChangedSignal("IsLoaded"):Connect(function()
		if textureKey == settledImageKey and showingImage() then
			repaint()
		end
	end))
	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(function()
		if not root.Visible then
			deactivateChannels()
			imports.setContext(contextTarget, false)
			if flipbook then
				flipbook.deactivate()
			end
			dimensions.pause()
		end
	end))
	local function close()
		if owner.closed then
			return
		end
		if input.activeSurface == canvas then
			input:finish(true)
		end
		owner.closed = true
		channels.close()
		clearImageNotifications()
		observe(nil)
		if flipbook then
			flipbook.deactivate()
		end
		cancelRecentLoad()
		dimensions.close()
		pcall(function()
			image.Image = ""
		end)
		sourceContent, imageObject, imageTarget, contextTarget = nil, nil, nil, nil
		edit, recentTarget = nil, nil
		clearRecentPreview()
		sourceKnown, intrinsic, textureKey, identity = nil, nil, nil, ""
		imageEntry, imageRecent, imageSource = nil, nil, ""
		galleryScope:destroy()
		recentScope:destroy()
		imports.close()
	end
	scope:addCleanup(close)
	scope:track(root.Destroying:Connect(close))
	return {
		root = container,
		content = root,
		title = title,
		page = page,
		render = render,
		image = image,
		source = uri,
		matchStarred = function(key: string?, label: string): boolean
			local context = captureContext()
			local emitter = Flipbook.source(context.target)
			if not emitter or not context.members or imports.state().current or previewRecentId ~= nil then
				return false
			end
			local function current()
				return contextIsCurrent(context)
			end
			if key == "Texture" then
				local id = TextureId.current(emitter)
				return id ~= nil and authorFlipbook(context, nil, current, id, label)
			end
			local custom = Enum.ParticleFlipbookLayout.Custom
			local patch: Flipbook.Patch
			if key == "FlipbookLayout" then
				local layout = emitter.FlipbookLayout
				patch = {
					layout = layout,
					columns = if layout == custom then emitter.FlipbookSizeX else nil,
					rows = if layout == custom then emitter.FlipbookSizeY else nil,
					preserveFramerate = true,
				}
			elseif key == "FlipbookSizeX" then
				patch = { layout = custom, columns = emitter.FlipbookSizeX, preserveFramerate = true }
			elseif key == "FlipbookSizeY" then
				patch = { layout = custom, rows = emitter.FlipbookSizeY, preserveFramerate = true }
			elseif key == "FlipbookFramerate" then
				patch = { framerate = emitter.FlipbookFramerate }
			elseif key == "FlipbookMode" then
				patch = { mode = emitter.FlipbookMode }
			else
				return false
			end
			return authorFlipbook(context, patch, current, nil, label)
		end,
		canvas = canvas,
		fit = fit,
		setZoom = setZoom,
		beginPan = beginPan,
		setPan = function(nextOffset: Vector2)
			offset = nextOffset
			place()
		end,
		transform = project,
		dimensions = dimensions,
		channels = channels,
		closeChannelMenu = channelBar.close,
		setBlack = setBlack,
		checker = checker,
		background = background,
		edges = edges,
		toggleEdges = toggleEdges,
		flipbook = flipbook,
		controller = imports,
		controls = {
			status = status,
			open = open,
			tryOn = tryOn,
			restore = restore,
			upload = upload,
			use = use,
			remove = remove,
			actionBar = actionBar,
			banner = banner,
			badge = badge.frame,
			recentRow = recentRow,
			gallery = gallery,
			actions = actions,
			applyId = applyId,
			useRecent = useRecent,
			previewRecent = previewRecent,
			previewedRecent = function()
				return previewRecentId
			end,
			editFlipbook = editFlipbook,
			drop = drop,
			useSource = useSource,
			permissionCard = permissionCard,
			retryUpload = retryUpload,
			offerSource = offerSource,
			pressRecent = recentClick,
			selectAllId = selectAllId,
		},
		deactivate = function()
			offerSource(nil)
			deactivateChannels()
			idRequest += 1
			pendingLookup, edit = nil, nil
			page.ScrollingEnabled = true
			drop.leave()
			if input.activeSurface == canvas then
				input:finish(true)
			end
			imports.setContext(contextTarget, false)
			if flipbook then
				flipbook.deactivate()
			end
			dimensions.pause()
		end,
		setContext = function(target: Instance?, active: boolean)
			if not active or target ~= contextTarget then
				deactivateChannels()
			end
			imports.setContext(target, active)
			observe(Flipbook.source(target))
		end,
		refreshRecent = function()
			recentRevision += 1
			readRecent()
		end,
		close = close,
	}
end
return View
