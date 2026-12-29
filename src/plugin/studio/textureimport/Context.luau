--!strict
-- Everything the parts of the images from this computer share. Import.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change later, and a copy kept in a
-- local variable would go stale.
local Flipbook = require(script.Parent.Parent.FlipbookProperties)
local Gallery = require(script.Parent.Parent.TextureGalleryStorage)
local Platform = require(script.Parent.Parent.TexturePlatform)
local Player = require(script.Parent.Parent.Parent.Runtime.Player)
local Preview = require(script.Parent.Parent.TexturePreview)

local Context = {}

export type Entry = {
	id: string,
	name: string,
	bytes: number,
	uri: string?,
	file: any,
	image: EditableImage?,
	saved: Gallery.SavedMetadata?,
	missing: boolean?,
	size: Vector2,
	createdAssetId: number?,
	assetId: number?,
	flipbook: Flipbook.Patch?,
}

export type UploadDestination = (number, Flipbook.Patch?, () -> boolean) -> (boolean, string?)

export type Removed = { entry: Entry, index: number, diskIndex: number?, selected: boolean }

-- How a click on a card changes the selection: only this card, every card up to it, or
-- this card added to or taken out of the others.
export type SelectMode = "Only" | "Range" | "Toggle"

export type SkippedFile = { name: string, reason: string }

-- What Import.new received.
export type Ports = {
	changed: () -> (),
	supplied: Platform.Ports?,
	previewOptions: Player.Options?,
	groupTargets: (() -> ({ Instance }?, ((Instance) -> boolean)?))?,
	captureUpload: (() -> UploadDestination?)?,
	storage: Gallery.Store?,
}

export type Context = Ports & {
	-- The opened images and the messages about them.
	ports: Platform.Ports,
	entries: { Entry },
	removed: { Removed },
	pending: { [any]: boolean },
	-- The last selected image. The page shows it, and Upload puts it on the emitter.
	selected: string?,
	-- Every selected image, and the card a Shift selection starts from.
	selection: { [string]: boolean },
	anchor: string?,
	target: Instance?,
	bytes: number,
	removedBytes: number,
	generation: number,
	active: boolean,
	closed: boolean,
	busy: boolean,
	loading: boolean,
	restoring: boolean,
	refreshAgain: boolean,
	galleryRevision: number,
	status: string,
	statusExpiry: thread?,
	notify: () -> (),
	preview: typeof(Preview.new(nil :: any, nil :: any, nil :: any)),

	-- Finds, updates and forgets opened images.
	findEntry: (id: string?) -> Entry?,
	dropRemoved: (index: number, releaseImage: boolean) -> (),
	adoptMetadata: (entry: Entry, record: Gallery.Record) -> (),
	refresh: (boolean?) -> { Gallery.Record }?,
	resumeRefresh: () -> (),
	updateGallery: (edit: ({ Gallery.Record }) -> (boolean, string?)) -> (boolean, string?),
	updateRecord: (
		entry: Entry,
		created: number?,
		uploaded: number?,
		patch: Flipbook.Patch?
	) -> (boolean, string?),
	current: () -> Entry?,
	release: (file: any) -> (),
	invalidate: () -> (),
	live: (token: number) -> boolean,

	-- Whether an image can be tried on now.
	members: () -> { Instance },
	selectionPreview: (entry: Entry?) -> (boolean, boolean),
	availability: () -> (boolean, string?),

	-- Opens files from this computer.
	importFiles: () -> boolean,

	-- Chooses an image and changes its flipbook settings.
	restore: () -> (),
	selectEntry: (id: string, mode: SelectMode?) -> boolean,
	selectedEntries: () -> { Entry },
	waitingEntries: () -> { Entry },
	canReplayFlipbook: (entry: Entry, expected: Flipbook.Patch?) -> boolean,
	replaceFlipbook: (entry: Entry, expected: Flipbook.Patch?, patch: Flipbook.Patch?) -> boolean,
	editFlipbook: (change: Flipbook.Patch) -> (boolean, string?),

	-- Removes an image and brings it back.
	remove: (id: string, retainForUndo: boolean?) -> boolean,
	hasRoom: (entry: Entry) -> boolean,
	restoreEntry: (id: string) -> boolean,

	-- Shows an image on the emitter without changing the emitter.
	tryOn: () -> boolean,

	-- Uploads the selected images to Roblox.
	upload: () -> boolean,
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order Import.new calls them.
	return table.clone(ports) :: any
end

return Context
