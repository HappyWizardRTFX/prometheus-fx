--!strict
-- The opened images and the messages about them.
local Platform = require(script.Parent.Parent.TexturePlatform)
local Preview = require(script.Parent.Parent.TexturePreview)
local Context = require(script.Parent.Context)

local State = {}

-- Sets the starting state.
function State.create(images: Context.Context)
	local changed = images.changed

	local ports = images.supplied or Platform.new()
	images.ports = ports
	images.entries = {}
	images.removed = {}
	images.pending = {}
	images.selected = nil
	images.selection = {}
	images.anchor = nil
	images.target = nil
	images.bytes, images.removedBytes, images.generation = 0, 0, 0
	images.active, images.closed, images.busy = false, false, false
	images.loading, images.restoring, images.refreshAgain = false, false, false
	images.galleryRevision = 0

	images.status = ""
	images.statusExpiry = nil
	local function notify()
		if images.closed then
			return
		end

		if images.statusExpiry then
			task.cancel(images.statusExpiry)
			images.statusExpiry = nil
		end

		if not images.busy and not images.selected and images.status ~= "" then
			images.statusExpiry = task.delay(4, function()
				images.statusExpiry = nil

				if not images.closed and not images.busy and not images.selected then
					images.status = ""
					changed()
				end
			end)
		end

		changed()
	end
	images.notify = notify

	images.preview = Preview.new(ports.isolated, function(message)
		images.status = message
		notify()
	end, images.previewOptions)
end

return State
