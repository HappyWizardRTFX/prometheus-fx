--!strict
-- What View.new returns.
local TextureId = require(script.Parent.Parent.Parent.studio.TextureId)
local Flipbook = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Context = require(script.Parent.Context)

local Interface = {}

-- Collects the returned table.
function Interface.create(editor: Context.Context)
	local input = editor.input
	local page = editor.page
	local canvas = editor.canvas
	local imports = editor.imports
	local authorFlipbook = editor.authorFlipbook
	local drop = editor.drop
	local offerSource = editor.offerSource
	local dimensions = editor.dimensions
	local deactivateChannels = editor.deactivateChannels

	return {
		root = editor.container,
		content = editor.root,
		title = editor.title,
		page = page,
		render = editor.render,
		image = editor.image,
		source = editor.uri,

		matchStarred = function(key: string?, label: string): boolean
			local context = editor.captureContext()
			local emitter = Flipbook.source(context.target)
			if
				not emitter
				or not context.members
				or imports.state().current
				or editor.previewRecentId ~= nil
			then
				return false
			end

			local function current()
				return editor.contextIsCurrent(context)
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
		fit = editor.fit,
		setZoom = editor.setZoom,
		beginPan = editor.beginPan,

		setPan = function(nextOffset: Vector2)
			editor.offset = nextOffset
			editor.place()
		end,

		transform = editor.project,
		dimensions = dimensions,
		channels = editor.channels,
		closeChannelMenu = editor.channelBar.close,
		setBlack = editor.setBlack,
		checker = editor.checker,
		background = editor.background,
		edges = editor.edges,
		toggleEdges = editor.toggleEdges,
		flipbook = editor.flipbook,
		controller = imports,
		controls = {
			status = editor.status,
			open = editor.open,
			tryOn = editor.tryOn,
			restore = editor.restore,
			upload = editor.upload,
			use = editor.use,
			remove = editor.remove,
			actionBar = editor.actionBar,
			banner = editor.banner,
			badge = editor.badge.frame,
			recentRow = editor.recentRow,
			gallery = editor.gallery,
			actions = editor.actions,
			applyId = editor.applyId,
			useRecent = editor.useRecent,
			previewRecent = editor.previewRecent,

			previewedRecent = function()
				return editor.previewRecentId
			end,

			editFlipbook = editor.editFlipbook,
			drop = drop,
			useSource = editor.useSource,
			permissionCard = editor.permissionCard,
			retryUpload = editor.retryUpload,
			offerSource = offerSource,
			pressRecent = editor.recentClick,
			selectAllId = editor.selectAllId,
		},

		deactivate = function()
			offerSource(nil)
			deactivateChannels()
			editor.idRequest += 1
			editor.pendingLookup, editor.edit = nil, nil
			page.ScrollingEnabled = true
			drop.leave()

			if input.activeSurface == canvas then
				input:finish(true)
			end

			imports.setContext(editor.contextTarget, false)

			if editor.flipbook then
				editor.flipbook.deactivate()
			end

			dimensions.pause()
		end,

		setContext = function(target: Instance?, active: boolean)
			if not active or target ~= editor.contextTarget then
				deactivateChannels()
			end

			imports.setContext(target, active)
			editor.observe(Flipbook.source(target))
		end,

		refreshRecent = function()
			editor.recentRevision += 1
			editor.readRecent()
		end,

		close = editor.close,
	}
end

return Interface
