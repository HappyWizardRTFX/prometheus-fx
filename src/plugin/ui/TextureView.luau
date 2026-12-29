--!strict
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Gallery = require(script.Parent.Parent.studio.TextureGalleryStorage)
local Platform = require(script.Parent.Parent.studio.TexturePlatform)
local TextureId = require(script.Parent.Parent.studio.TextureId)
local Dimensions = require(script.Parent.TextureDimensions)
local Channels = require(script.Parent.TextureChannels)
local Context = require(script.Parent.texture.Context)
local Page = require(script.Parent.texture.Page)
local Canvas = require(script.Parent.texture.Canvas)
local LocalFiles = require(script.Parent.texture.LocalFiles)
local ActionBar = require(script.Parent.texture.ActionBar)
local ImageGallery = require(script.Parent.texture.ImageGallery)
local Recent = require(script.Parent.texture.Recent)
local FlipbookState = require(script.Parent.texture.FlipbookState)
local Applying = require(script.Parent.texture.Applying)
local FlipbookEditing = require(script.Parent.texture.FlipbookEditing)
local Upload = require(script.Parent.texture.Upload)
local RecentTiles = require(script.Parent.texture.RecentTiles)
local SourceOffer = require(script.Parent.texture.SourceOffer)
local AddressField = require(script.Parent.texture.AddressField)
local PreviewState = require(script.Parent.texture.PreviewState)
local PreviewLayout = require(script.Parent.texture.PreviewLayout)
local PreviewButtons = require(script.Parent.texture.PreviewButtons)
local FlipbookPreview = require(script.Parent.texture.FlipbookPreview)
local ColorChannels = require(script.Parent.texture.ColorChannels)
local PreviewInput = require(script.Parent.texture.PreviewInput)
local Rendering = require(script.Parent.texture.Rendering)
local Closing = require(script.Parent.texture.Closing)
local Interface = require(script.Parent.texture.Interface)

local View = {}

type TextureRef = Context.TextureRef

type RecentHistory = Context.RecentHistory

export type QuickTarget = Context.QuickTarget

type FlipbookOptions = Context.FlipbookOptions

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
	local editor = Context.new({
		parent = parent,
		scope = scope,
		input = input,
		hint = hint,
		openSettings = openSettings,
		ports = ports,
		dimensionPort = dimensionPort,
		recent = recent,
		fitChords = fitChords,
		recentHistory = recentHistory,
		captureSelection = captureSelection,
		groupTargets = groupTargets,
		flipbookOptions = flipbookOptions,
		galleryStorage = galleryStorage,
		acknowledgeRecent = acknowledgeRecent,
		channelPorts = channelPorts,
	})

	-- The page and the picture
	Page.create(editor)
	Canvas.create(editor)

	-- Images from this computer
	LocalFiles.create(editor)
	ActionBar.create(editor)
	ImageGallery.create(editor)

	-- Choosing and applying a texture
	Recent.create(editor)
	FlipbookState.create(editor)
	Applying.create(editor)
	FlipbookEditing.create(editor)
	Upload.create(editor)
	RecentTiles.create(editor)
	RecentTiles.createRebuild(editor)
	SourceOffer.create(editor)
	AddressField.create(editor)
	ActionBar.connect(editor)
	Upload.createPermissionCard(editor)
	ActionBar.connectUse(editor)

	-- The picture and its controls
	PreviewState.create(editor)
	PreviewLayout.create(editor)
	PreviewButtons.create(editor)
	FlipbookPreview.create(editor)
	ColorChannels.create(editor)
	PreviewButtons.createSettings(editor)
	PreviewInput.create(editor)
	PreviewLayout.connect(editor)

	-- Drawing and closing
	Recent.load(editor)
	Recent.observe(editor)
	Rendering.create(editor)
	Rendering.connect(editor)
	Closing.create(editor)
	return Interface.create(editor)
end

return View
