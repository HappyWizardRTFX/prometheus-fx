--!strict
-- Everything the parts of the Texture page share. View.new creates one Context
-- and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change while the page is open, and a
-- copy kept in a local variable would go stale.
local Bounds = require(script.Parent.Parent.TextureBounds)
local ChannelBar = require(script.Parent.Parent.TextureChannelBar)
local Channels = require(script.Parent.Parent.TextureChannels)
local Dimensions = require(script.Parent.Parent.TextureDimensions)
local EmptyField = require(script.Parent.Parent.EmptyField)
local Flipbook = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local FlipbookView = require(script.Parent.Parent.FlipbookView)
local Gallery = require(script.Parent.Parent.Parent.studio.TextureGalleryStorage)
local Geometry = require(script.Parent.Parent.TextureGeometry)
local GridMemory = require(script.Parent.Parent.Parent.studio.TextureGridMemory)
local Import = require(script.Parent.Parent.Parent.studio.TextureImport)
local Input = require(script.Parent.Parent.InputAdapter)
local Platform = require(script.Parent.Parent.Parent.studio.TexturePlatform)
local Scope = require(script.Parent.Parent.Scope)
local TextureBadge = require(script.Parent.Parent.TextureBadge)
local TextureDrop = require(script.Parent.Parent.TextureDrop)
local TextureId = require(script.Parent.Parent.Parent.studio.TextureId)

local Context = {}

export type TextureRef = TextureId.TextureRef

export type RecentHistory = {
	record: (string, (boolean) -> (boolean, string?)) -> (boolean, string?),
	notice: (string, boolean) -> (),
}

export type RecentTile = {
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

export type FlipbookOptions = {
	sync: () -> boolean,
	memory: GridMemory.Store,
	record: FlipbookView.Record?,
	quickTarget: (() -> QuickTarget?)?,
	quickOpen: ((Instance?) -> boolean)?,
}

export type Label = { full: string, wide: number, short: string, narrow: number }

export type TargetContext = {
	target: Instance?,
	selectionIsCurrent: (() -> boolean)?,
	members: { Instance }?,
	allowed: ((Instance) -> boolean)?,
}

-- What View.new received.
export type Ports = {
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
	channelPorts: Channels.Ports?,
}

export type Context = Ports & {
	-- The Texture page: its scrolling frame, title and address field.
	container: Frame,
	page: ScrollingFrame,
	root: Frame,
	minimumHeight: number,
	syncPage: () -> (),
	title: TextLabel,
	uri: TextBox,
	recentRow: Frame,

	-- The picture of the texture, with a checkerboard behind it.
	canvas: Frame,
	checker: Frame,
	image: ImageLabel,
	bounds: typeof(Bounds.new(nil :: any, nil :: any, nil :: any)),
	empty: typeof(EmptyField.new(nil :: any, nil :: any)),
	preferBlack: boolean,
	status: TextLabel,

	-- Images opened from this computer.
	repaint: () -> (),
	observedTarget: Flipbook.Source?,
	observedContent: Content?,
	captureUpload: (() -> Import.UploadDestination?)?,
	imports: typeof(Import.new(nil :: any, nil :: any, nil :: any, nil :: any, nil :: any, nil :: any)),
	removeGalleryEntry: (id: string) -> boolean,
	contextTarget: Instance?,
	owner: { closed: boolean, message: string, emit: () -> () },
	actions: { [TextButton]: any },
	action: (
		button: TextButton,
		run: () -> boolean?,
		right: (() -> boolean?)?,
		ownerScope: Scope.Scope?,
		pressed: ((InputObject) -> ())?
	) -> (),
	diskCaption: TextButton,

	-- The buttons for the chosen local image: Try on, Upload, Use and Remove.
	actionBar: Frame,
	banner: TextLabel,
	tryOn: TextButton,
	upload: TextButton,
	use: TextButton,
	restore: TextButton,
	remove: TextButton,
	layoutBar: () -> (),
	setUploadCount: (count: number) -> (),

	-- Cards of the images opened from this computer.
	open: TextButton,
	gallery: ScrollingFrame,
	galleryScope: Scope.Scope,
	rebuildGallery: () -> (),

	-- The list of recently used textures.
	recentList: { TextureRef },
	recentRevision: number,
	recentLoad: thread?,
	previewRecentId: TextureRef?,
	recentPreviewFlipbook: Flipbook.Patch?,
	clearRecentPreview: () -> (),
	idNote: string,
	layoutPreview: () -> (),
	recentScope: Scope.Scope,
	emitterUri: () -> string,
	rebuildRecent: () -> (),
	idRequest: number,
	pendingLookup: { id: TextureRef, current: () -> boolean }?,
	captureContext: () -> TargetContext,
	contextIsCurrent: (context: TargetContext) -> boolean,
	editRecent: (change: TextureId.RecentEdit) -> boolean,
	cancelRecentLoad: () -> (),
	readRecent: () -> (),
	recentTarget: Instance?,
	recentId: TextureRef?,
	observe: (target: Flipbook.Source?) -> (),

	-- Flipbook settings of a texture before it is written to the emitter.
	localFlipbook: { emitter: Flipbook.Source, texture: Content, patch: Flipbook.Patch }?,
	syncGrid: () -> boolean,
	previewPatch: (emitter: Flipbook.Source?) -> Flipbook.Patch?,
	setPreviewPatch: (emitter: Flipbook.Source?, patch: Flipbook.Patch?) -> (),
	rememberGrid: (id: TextureRef?, emitter: Flipbook.Source?, patch: Flipbook.Patch?) -> (),

	-- Writes a texture to the emitter as one Undo step.
	applyId: (
		id: TextureRef,
		uploaded: boolean?,
		captured: TargetContext?,
		flipbook: Flipbook.Patch?,
		fromRecent: boolean?
	) -> boolean,

	-- Writes flipbook settings to the emitter as one Undo step.
	authorFlipbook: (
		context: TargetContext,
		patch: Flipbook.Patch?,
		current: () -> boolean,
		imageId: TextureRef?,
		label: string?
	) -> (boolean, string?),
	editFlipbook: (patch: Flipbook.Patch, explicit: QuickTarget?) -> boolean,

	-- The tiles of recently used textures.
	useRecent: (id: TextureRef) -> boolean,
	previewRecent: (id: TextureRef) -> boolean,
	recentClick: (event: InputObject, tile: TextButton, id: TextureRef) -> boolean,
	previousRecent: string,
	checks: { RecentTile },
	checkTiles: () -> (),
	drop: typeof(TextureDrop.new(nil :: any, nil :: any, nil :: any, nil :: any, nil :: any)),

	-- Offers the texture of a selected decal or image.
	useSource: TextButton,
	offerSource: (offer: { label: string, uri: string, apply: () -> boolean }?) -> (),

	-- Typing or pasting a texture address.
	uriBefore: string,
	edit: { context: TargetContext, initial: string, changed: boolean }?,
	selectAllId: () -> boolean,

	-- Uploading an image to Roblox and asking for the permission it needs.
	permissionCard: Frame,
	retryUpload: TextButton,

	-- What the picture shows now and whether it has loaded.
	edgesOn: boolean,
	zoom: number,
	offset: Vector2,
	intrinsic: Vector2?,
	lastRendered: Vector2,
	textureKey: any,
	settledImageKey: any,
	fetchedImageKey: any,
	imageTimeout: thread?,
	imageFetch: RBXScriptConnection?,
	identity: string,
	started: number,
	imageTarget: Instance?,
	imageObject: Object?,
	imageEntry: string?,
	imageRecent: TextureRef?,
	imageSource: string,
	sourceContent: Content?,
	sourceKnown: Vector2?,
	clearImageNotifications: () -> (),
	showingImage: () -> boolean,
	flipbook: typeof(FlipbookView.new(nil :: any, nil :: any, nil :: any, nil :: any))?,
	imageReady: () -> boolean,
	badge: typeof(TextureBadge.new(nil :: any)),
	topControls: { GuiObject },
	fitButtons: { TextButton },
	fitButtonWidth: number,
	verticalInsets: (width: number) -> Vector2,
	project: () -> Geometry.Projection,
	ownsSource: () -> boolean,

	-- Zoom, position and size of the picture.
	drawable: boolean,
	channelBar: ChannelBar.Bar,
	syncChannelSource: () -> (),
	place: (preserveFocus: boolean?) -> (),
	dimensions: typeof(Dimensions.new(nil :: any, nil :: any, nil :: any, nil :: any)),
	syncDimensions: () -> (),
	setZoom: (n: number) -> (),
	fit: () -> (),

	-- The small buttons over the picture.
	ghost: (name: string, text: string, size: Vector2) -> TextButton,
	background: TextButton,
	checkerOn: Frame,
	checkerOff: Frame,
	edges: TextButton,
	toggleEdges: () -> (),
	syncBackground: () -> (),
	setBlack: (black: boolean) -> (),

	-- Plays the flipbook over the picture.
	preview: typeof(FlipbookView.new(nil :: any, nil :: any, nil :: any, nil :: any)),

	-- Shows one color channel of the picture.
	showChannelStatus: (text: string) -> (),
	channels: typeof(Channels.new(nil :: any, nil :: any, nil :: any, nil :: any, nil :: any)),
	deactivateChannels: () -> (),

	-- Moving and zooming the picture with the mouse.
	beginPan: (event: InputObject) -> boolean,

	-- Shows the texture of the selected emitter.
	render: (target: Instance?) -> (),

	-- Stops everything when the page closes.
	close: () -> (),
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order View.new calls them.
	return table.clone(ports) :: any
end

return Context
