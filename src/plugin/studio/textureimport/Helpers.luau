--!strict
-- Small functions that several of these parts use.
local Assets = game:GetService("AssetService")
local Platform = require(script.Parent.Parent.TexturePlatform)
local Preview = require(script.Parent.Parent.TexturePreview)
local Gallery = require(script.Parent.Parent.TextureGalleryStorage)
local Context = require(script.Parent.Context)

local Helpers = {}

-- Studio refuses CreateAssetAsync from local plugins until the owner turns this on.
Helpers.LOCAL_UPLOAD_SETTING = "Allow Local Plugins To Create Assets"

Helpers.PERMISSION_BLOCKED = 'Studio blocks uploads from local plugins. Open File > Studio Settings (Alt+S) > Advanced, turn on "'
	.. Helpers.LOCAL_UPLOAD_SETTING
	.. '", then click Upload again.'

Helpers.Import = { maximumEntries = Gallery.maximumEntries, maximumBytes = Gallery.maximumBytes }

function Helpers.destroy(object: any)
	if object then
		pcall(function()
			object:Destroy()
		end)
	end
end

function Helpers.texture(entry: Context.Entry): Preview.Texture
	if entry.uri and entry.uri ~= "" then
		return entry.uri
	end

	local image = assert(entry.image, "From Disk image is unavailable")
	return Content.fromObject(image)
end

function Helpers.decode(entry: Context.Entry, ports: Platform.Ports): EditableImage?
	if entry.uri and entry.uri ~= "" then
		return ports.decode(entry.uri)
	end

	local image = entry.image
	if not image then
		return nil
	end

	local size = image.Size
	local pixels = image:ReadPixelsBuffer(Vector2.zero, size)
	local copy = Assets:CreateEditableImage({ Size = size })
	if copy then
		local written, issue = pcall(copy.WritePixelsBuffer, copy, Vector2.zero, size, pixels)
		if not written then
			copy:Destroy()
			error(issue)
		end
	end

	return copy
end

function Helpers.releaseEntry(entry: Context.Entry)
	Helpers.destroy(entry.file)
	Helpers.destroy(entry.image)
	entry.file, entry.image, entry.uri = nil, nil, nil
end

function Helpers.retainedBytes(entry: Context.Entry): number
	return if entry.image then math.max(entry.bytes, entry.size.X * entry.size.Y * 4) else entry.bytes
end

return Helpers
