--!strict
-- Shows an image on the emitter without changing the emitter.
local Preview = require(script.Parent.Parent.TexturePreview)
local Flipbook = require(script.Parent.Parent.FlipbookProperties)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local TryingOn = {}

-- Creates tryOn.
function TryingOn.create(images: Context.Context)
	local notify = images.notify
	local preview = images.preview

	local function tryOn(): boolean
		local entry = images.current()
		if not images.active or images.closed or not entry then
			images.status = "Select a From Disk image first."
			notify()
			return false
		end

		local sources = images.members()
		if #sources == 0 then
			images.status = "Select a working emitter in Workspace."
			notify()
			return false
		end

		local function failed(source: Instance, reason: string): boolean
			images.status = if #sources > 1 then source.Name .. ": " .. reason else reason
			notify()
			return false
		end

		for _, source in sources do
			local valid, why = preview.validate(source)
			if not valid then
				return failed(source, why or "The emitter is unavailable.")
			end
		end

		local sourceTexture = Helpers.texture(entry)
		local previous: { [Instance]: { texture: Preview.Texture?, patch: Flipbook.Patch? } } = {}

		for i, source in sources do
			previous[source] = { texture = preview.texture(source), patch = preview.flipbook(source) }
			local ok, message = preview.start(source, sourceTexture, entry.flipbook)
			if not ok then
				for j = i - 1, 1, -1 do
					local member = sources[j]
					local prior = previous[member]
					if prior.texture then
						preview.start(member, prior.texture, prior.patch)
					else
						preview.restore({ member }, nil)
					end
				end

				preview.focus(images.target)
				return failed(source, message)
			end
		end

		preview.focus(images.target)
		images.status = if #sources == 1
			then "Trying on in place."
			else string.format("Trying on %d emitters.", #sources)

		notify()
		return true
	end
	images.tryOn = tryOn
end

return TryingOn
