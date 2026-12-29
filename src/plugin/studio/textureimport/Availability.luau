--!strict
-- Whether an image can be tried on now.
local Preview = require(script.Parent.Parent.TexturePreview)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Availability = {}

-- Creates the checks.
function Availability.create(images: Context.Context)
	local groupTargets = images.groupTargets

	local function members(): { Instance }
		if groupTargets then
			local group, eligible = groupTargets()
			if group then
				local targets = {}

				for _, member in group do
					if not eligible or eligible(member) then
						table.insert(targets, member)
					end
				end

				return targets
			end
		end

		return if images.target then { images.target } else {}
	end
	images.members = members

	local function selectionPreview(entry: Context.Entry?): (boolean, boolean)
		local any, all = false, true
		local sources = members()
		local selectedTexture = if entry then Helpers.texture(entry) else nil

		for _, member in sources do
			local assigned = images.preview.texture(member)
			any = any or assigned ~= nil
			all = all and assigned ~= nil and (selectedTexture == nil or assigned == selectedTexture)
		end

		return any, #sources > 0 and all
	end
	images.selectionPreview = selectionPreview

	local function availability(): (boolean, string?)
		local safe, explanation = images.ports.isolated()
		if not safe then
			return false, explanation
		end

		if
			not images.target
			or not images.target:IsA("ParticleEmitter")
			or not images.target:IsDescendantOf(workspace)
			or Preview.temporary(images.target)
		then
			return false, "Select a working emitter in Workspace."
		end

		return true, nil
	end
	images.availability = availability
end

return Availability
