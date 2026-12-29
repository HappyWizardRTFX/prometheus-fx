--!strict
-- Shows the texture of the selected emitter, or the image chosen on the page.
local ContentProvider = game:GetService("ContentProvider")
local Flipbook = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Help = require(script.Parent.Parent.HelpContent)
local Import = require(script.Parent.Parent.Parent.studio.TextureImport)
local Names = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local Platform = require(script.Parent.Parent.Parent.studio.TexturePlatform)
local TextureId = require(script.Parent.Parent.Parent.studio.TextureId)
local Context = require(script.Parent.Context)

local Rendering = {}

-- The picture to show and where it comes from.
type Picture = { content: any, hasContent: boolean, source: string, object: Object? }

-- Roblox gives no answer for a blocked texture, so the page stops waiting by itself.
local LOADING_SECONDS = 15

local function renderFitHint(editor: Context.Context)
	local rows = { { combo = "Click", result = "Fit texture" } }

	local chords: { string } = if editor.fitChords then editor.fitChords() else {}

	for _, chord in chords do
		if chord ~= "" then
			table.insert(rows, { combo = Names.display(chord), result = "Fit texture" })
		end
	end

	Help.apply(editor.fitButtons[1], { title = "Fit texture", paragraphs = {}, rows = rows, width = 200 })
end

-- Forgets what belonged to the previous emitter: a lookup, a preview and a draft.
local function followTarget(editor: Context.Context, target: Instance?)
	local uri = editor.uri
	local switched = target ~= editor.contextTarget

	if switched or (editor.pendingLookup and not editor.pendingLookup.current()) then
		editor.idRequest += 1
		editor.pendingLookup = nil
		editor.idNote = ""
	end

	if switched then
		editor.clearRecentPreview()
	end

	editor.contextTarget = target

	if editor.localFlipbook and not editor.previewPatch(Flipbook.source(target)) then
		editor.localFlipbook = nil
	end

	uri.TextEditable = target ~= nil

	if switched or (editor.edit and not editor.contextIsCurrent(editor.edit.context)) then
		-- Discard before releasing focus; the callback can run immediately.
		editor.edit = nil

		if uri:IsFocused() then
			uri:ReleaseFocus()
		end
	end
end

local function pause(editor: Context.Context)
	editor.deactivateChannels()

	if editor.flipbook then
		editor.flipbook.deactivate()
	end

	editor.dimensions.pause()
end

local function hasNothingToShow(editor: Context.Context, target: Instance?, entry: Import.Entry?): boolean
	return not entry and editor.previewRecentId == nil and (not target or not target:IsDescendantOf(game))
end

local function bannerText(
	editor: Context.Context,
	entry: Import.Entry?,
	selected: number,
	tryingOn: boolean,
	tryingThis: boolean,
	available: boolean,
	reason: string?
): string
	if tryingThis or (tryingOn and editor.previewRecentId ~= nil) then
		return "Trying on · in place"
	end

	if not entry then
		return ""
	end

	if selected > 1 then
		return string.format("%s · %d selected", entry.name, selected)
	end

	if entry.assetId ~= nil then
		return entry.name .. " · uploaded"
	end

	return if available
		then entry.name .. " · preview only"
		else reason or "Temporary preview unavailable here."
end

-- Shows the buttons that make sense for the chosen image.
-- Returns whether the badge over the picture changed.
local function renderActions(
	editor: Context.Context,
	target: Instance?,
	entry: Import.Entry?,
	state: any
): boolean
	local busy, selected, waiting = state.busy, #state.selection, state.waiting
	local tryingOn, matching = editor.imports.selectionPreview(entry)
	local tryingThis = tryingOn and matching and editor.previewRecentId == nil
	local uploaded = entry ~= nil and entry.assetId ~= nil

	editor.open.Active = not busy
	editor.open.Text = if busy then "Working..." else "+  Open"
	local available, reason = editor.imports.availability()

	editor.tryOn:SetAttribute("Wanted", entry ~= nil and not uploaded and not tryingThis)
	editor.setUploadCount(waiting)
	editor.upload:SetAttribute("Wanted", waiting > 0)
	editor.use:SetAttribute("Wanted", uploaded)
	editor.remove:SetAttribute("Wanted", entry ~= nil)
	editor.restore:SetAttribute("Wanted", tryingOn)

	editor.tryOn.Active = entry ~= nil and available
	editor.upload.Active = not busy and entry ~= nil
	editor.use.Active = uploaded and target ~= nil
	editor.remove.Active = entry ~= nil and not busy

	editor.actionBar.Visible = entry ~= nil or tryingOn
	editor.layoutBar()
	editor.banner.Text = bannerText(editor, entry, selected, tryingOn, tryingThis, available, reason)

	return editor.badge.set(
		if tryingThis
			then "Trying"
			elseif uploaded then "Uploaded"
			elseif entry then "File"
			elseif editor.previewRecentId ~= nil then "Recent"
			elseif target and editor.emitterUri() ~= "" then "Emitter"
			else nil
	)
end

local function renderAddress(editor: Context.Context, entry: Import.Entry?)
	local uri = editor.uri

	-- Deferred FocusLost still needs the actual text of the current draft.
	if uri:IsFocused() or editor.edit then
		return
	end

	uri.Text = if entry and entry.assetId
		then TextureId.uri(entry.assetId)
		elseif entry then entry.name .. " · from disk"
		elseif editor.previewRecentId ~= nil then TextureId.uri(editor.previewRecentId)
		else editor.emitterUri()
	editor.uriBefore = uri.Text
end

local function clearPicture(editor: Context.Context, status: string)
	editor.deactivateChannels()

	local hadImage = editor.imageTarget ~= nil
		or editor.imageEntry ~= nil
		or editor.imageRecent ~= nil
		or editor.identity ~= ""
		or editor.sourceContent ~= nil

	if editor.input.activeSurface == editor.canvas then
		editor.input:finish(true)
	end

	editor.dimensions.pause()

	if editor.flipbook then
		editor.flipbook.sync(false, Flipbook.read(nil), Enum.ParticleFlipbookMode.Loop, hadImage)
	end

	editor.image.Image = ""
	editor.status.Text = status
	editor.identity = ""
	editor.imageTarget = nil
	editor.imageEntry = nil
	editor.imageRecent = nil
	editor.imageObject = nil
	editor.imageSource = ""
	editor.sourceContent = nil
	editor.sourceKnown = nil
	editor.intrinsic = nil

	if hadImage then
		editor.clearImageNotifications()
		editor.textureKey = {}
		editor.dimensions.set(editor.textureKey, nil, nil, false)
		editor.layoutPreview()
	end
end

local function readPicture(editor: Context.Context, target: Instance?, entry: Import.Entry?): Picture
	local content: any = nil
	local hasContent = false
	local source = ""

	if entry then
		content = Import.content(entry)
		hasContent, source = true, content.Uri or ""
	elseif editor.previewRecentId ~= nil then
		source = TextureId.uri(editor.previewRecentId)
		content = if source ~= "" then Content.fromUri(source) else nil
		hasContent = content ~= nil
	else
		pcall(function()
			content = (target :: any).TextureContent
			hasContent = content.SourceType ~= Enum.ContentSourceType.None
			source = content.Uri or ""
		end)
	end

	-- Older objects have only the Texture property.
	if source == "" and editor.previewRecentId == nil and target and not (hasContent and content.Object) then
		pcall(function()
			source = (target :: any).Texture
		end)
	end

	return {
		content = content,
		hasContent = hasContent,
		source = source,
		object = if hasContent then content.Object else nil,
	}
end

-- Changes whenever another picture must be shown.
local function pictureKey(editor: Context.Context, entry: Import.Entry?, source: string): string
	local recent = if not entry and editor.previewRecentId ~= nil then editor.previewRecentId else ""

	return table.concat({
		if entry then entry.id else "",
		if entry then tostring(entry.assetId) else "",
		tostring(recent),
		source,
	}, ":")
end

local function syncFlipbook(
	editor: Context.Context,
	target: Instance?,
	entry: Import.Entry?,
	picture: Picture,
	imageChanged: boolean
): boolean
	if not editor.flipbook then
		return false
	end

	local particle = Flipbook.source(target)
	local patch = if entry
		then entry.flipbook
		elseif editor.previewRecentId ~= nil then editor.recentPreviewFlipbook
		else editor.previewPatch(particle)

	return editor.flipbook.sync(
		picture.hasContent or picture.source ~= "",
		Flipbook.read(particle, patch),
		if particle then particle.FlipbookMode else Enum.ParticleFlipbookMode.Loop,
		imageChanged
	)
end

local function assignPicture(image: ImageLabel, picture: Picture)
	local ok = pcall(function()
		if picture.hasContent then
			(image :: any).ImageContent = picture.content
		else
			image.Image = picture.source
		end
	end)

	if not ok then
		image.Image = picture.source
	end
end

-- Draws again when the picture arrives, and once more when it takes too long.
local function watchLoading(editor: Context.Context, picture: Picture)
	local image, source, object = editor.image, picture.source, picture.object
	local assignedKey = editor.textureKey

	if source ~= "" then
		local observed, signal =
			pcall(ContentProvider.GetAssetFetchStatusChangedSignal, ContentProvider, source)
		if observed then
			editor.imageFetch = signal:Connect(function(fetchStatus)
				if editor.textureKey == assignedKey and fetchStatus == Enum.AssetFetchStatus.Success then
					editor.fetchedImageKey = assignedKey

					if editor.settledImageKey == assignedKey and editor.showingImage() then
						editor.repaint()
					end
				end
			end)
		end

		if Platform.cachedTextureStatus(source) == Enum.AssetFetchStatus.Success then
			editor.fetchedImageKey = assignedKey
		end
	end

	-- IsLoaded can still describe the previous image in the assignment frame.
	task.delay(0, function()
		if not editor.owner.closed and editor.textureKey == assignedKey then
			editor.settledImageKey = assignedKey

			if object and image.ImageContent.Object == object then
				editor.fetchedImageKey = assignedKey
			end

			if editor.showingImage() then
				editor.repaint()
			end
		end
	end)

	if editor.sourceContent then
		editor.imageTimeout = task.delay(LOADING_SECONDS + 0.1, function()
			editor.imageTimeout = nil

			if editor.textureKey == assignedKey and editor.showingImage() then
				editor.repaint()
			end
		end)
	end
end

local function showPicture(
	editor: Context.Context,
	target: Instance?,
	entry: Import.Entry?,
	picture: Picture,
	key: string
)
	local source, object = picture.source, picture.object

	-- The same picture reached again (Recent tile to emitter) keeps its loaded state.
	local samePicture = target == editor.imageTarget
		and editor.imageReady()
		and source == editor.imageSource
		and object == editor.imageObject

	if not samePicture then
		editor.deactivateChannels()
	end

	if editor.input.activeSurface == editor.canvas then
		editor.input:finish(true)
	end

	editor.dimensions.pause()
	editor.clearImageNotifications()
	editor.imageTarget = target
	editor.imageObject = object
	editor.imageEntry = if entry then entry.id else nil
	editor.imageRecent = if entry then nil else editor.previewRecentId
	editor.imageSource = source

	editor.sourceContent = if picture.hasContent
		then picture.content
		elseif source ~= "" then Content.fromUri(source)
		else nil
	editor.sourceKnown = if entry then entry.size else nil
	editor.intrinsic = editor.sourceKnown or editor.dimensions.cached(editor.sourceContent)

	if samePicture then
		editor.fetchedImageKey, editor.settledImageKey = editor.textureKey, editor.textureKey
	else
		editor.textureKey = {}
	end

	editor.identity = key
	editor.started = os.clock()
	editor.fit()

	assignPicture(editor.image, picture)
	watchLoading(editor, picture)
end

local function statusText(editor: Context.Context, state: any, picture: Picture): string
	if state.permissionBlocked == true then
		return "" -- The permission card explains it.
	end

	if editor.idNote ~= "" then
		return editor.idNote
	end

	if state.status ~= "" or state.busy then
		return state.status
	end

	if picture.source == "" and not picture.hasContent then
		return "No texture"
	end

	if not editor.drawable then
		return "Resize the panel to preview this texture."
	end

	if editor.imageReady() then
		return ""
	end

	return if os.clock() - editor.started > LOADING_SECONDS
		then "Texture unavailable or access restricted"
		else "Loading texture..."
end

local function render(editor: Context.Context, target: Instance?)
	-- App changes the public container before rendering. With deferred signals,
	-- its visibility notification has not reached the content frame yet.
	editor.syncPage()
	renderFitHint(editor)
	followTarget(editor, target)

	local active = editor.root.Visible and editor.input.widget.Enabled
	editor.imports.setContext(target, active)
	editor.observe(Flipbook.source(target))

	if not active then
		pause(editor)
		return
	end

	local state = editor.imports.state()
	local entry = state.current
	local recentId = editor.previewRecentId

	if entry or (recentId ~= nil and not table.find(editor.recentList, recentId)) then
		editor.clearRecentPreview()
	end

	editor.empty.Visible = hasNothingToShow(editor, target, entry)
	editor.syncBackground()
	local badgeChanged = renderActions(editor, target, entry, state)
	renderAddress(editor, entry)

	editor.recentTarget, editor.recentId = target, TextureId.current(target)
	editor.rebuildRecent()
	editor.rebuildGallery()

	if hasNothingToShow(editor, target, entry) then
		clearPicture(editor, state.status)
		return
	end

	local picture = readPicture(editor, target, entry)
	local key = pictureKey(editor, entry, picture.source)
	local imageChanged = target ~= editor.imageTarget
		or key ~= editor.identity
		or picture.object ~= editor.imageObject
	local flipbookChanged = syncFlipbook(editor, target, entry, picture, imageChanged)

	if imageChanged then
		showPicture(editor, target, entry, picture, key)
	end

	if imageChanged or badgeChanged or flipbookChanged then
		editor.layoutPreview()
	else
		editor.syncDimensions()
	end

	editor.permissionCard.Visible = state.permissionBlocked == true
	editor.status.Text = statusText(editor, state, picture)
	editor.syncChannelSource()

	local channelMessage = editor.channels.message()
	if channelMessage ~= "" then
		editor.showChannelStatus(channelMessage)
	end
end

function Rendering.create(editor: Context.Context)
	editor.render = function(target: Instance?)
		render(editor, target)
	end

	editor.repaint = function()
		render(editor, editor.contextTarget)
	end
end

-- Draws again when the picture loads or the page appears.
function Rendering.connect(editor: Context.Context)
	local scope = editor.scope
	local root = editor.root

	scope:track(editor.image:GetPropertyChangedSignal("IsLoaded"):Connect(function()
		if editor.textureKey == editor.settledImageKey and editor.showingImage() then
			editor.repaint()
		end
	end))

	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(function()
		if not root.Visible then
			editor.deactivateChannels()
			editor.imports.setContext(editor.contextTarget, false)

			if editor.flipbook then
				editor.flipbook.deactivate()
			end

			editor.dimensions.pause()
		end
	end))
end

return Rendering
