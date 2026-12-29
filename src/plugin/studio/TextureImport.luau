--!strict

local Platform = require(script.Parent.TexturePlatform)
local Gallery = require(script.Parent.TextureGalleryStorage)
local Player = require(script.Parent.Parent.Runtime.Player)
local Context = require(script.Parent.textureimport.Context)
local Helpers = require(script.Parent.textureimport.Helpers)
local State = require(script.Parent.textureimport.State)
local Entries = require(script.Parent.textureimport.Entries)
local Refreshing = require(script.Parent.textureimport.Refreshing)
local Availability = require(script.Parent.textureimport.Availability)
local Opening = require(script.Parent.textureimport.Opening)
local Selecting = require(script.Parent.textureimport.Selecting)
local Removing = require(script.Parent.textureimport.Removing)
local TryingOn = require(script.Parent.textureimport.TryingOn)
local Uploading = require(script.Parent.textureimport.Uploading)
local Interface = require(script.Parent.textureimport.Interface)

local Import = { maximumEntries = Gallery.maximumEntries, maximumBytes = Gallery.maximumBytes }

export type Entry = Context.Entry

export type UploadDestination = Context.UploadDestination

export type SelectMode = Context.SelectMode

function Import.content(entry: Entry): Content
	local source = Helpers.texture(entry)
	return if type(source) == "string" then Content.fromUri(source) else source
end

function Import.new(
	changed: () -> (),
	supplied: Platform.Ports?,
	previewOptions: Player.Options?,
	groupTargets: (() -> ({ Instance }?, ((Instance) -> boolean)?))?,
	captureUpload: (() -> UploadDestination?)?,
	storage: Gallery.Store?
)
	local images = Context.new({
		changed = changed,
		supplied = supplied,
		previewOptions = previewOptions,
		groupTargets = groupTargets,
		captureUpload = captureUpload,
		storage = storage,
	})

	-- The opened images
	State.create(images)
	Entries.create(images)
	Refreshing.create(images)

	-- What the buttons do
	Availability.create(images)
	Opening.create(images)
	Selecting.create(images)
	Removing.create(images)
	Removing.createRestore(images)
	TryingOn.create(images)
	Uploading.create(images)
	return Interface.create(images)
end

return Import
