--!strict
-- Legacy cleanup only. Solo never creates Explorer children.
local Platform = require(script.Parent.TexturePlatform)

local Badges = {}

export type Controller = { refresh: (ParticleEmitter?) -> (), clear: () -> (), destroy: () -> () }

function Badges.new(root: Instance, isolated: (() -> boolean)?): Controller
	local canClean = isolated
		or function(): boolean
			local allowed = Platform.isolated()
			return allowed
		end

	local closed = false
	local known: { [Configuration]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local function remove(object: Instance)
		-- Legacy badges lack an owner ID. Only a proven isolated session can clean them.
		if
			object:IsA("Configuration")
			and not object.Archivable
			and object:GetAttribute("PFX_MutedBadge") == true
		then
			local emitter = object.Parent
			if emitter and emitter:IsA("ParticleEmitter") and object:IsDescendantOf(root) then
				known[object] = true

				if not closed and canClean() then
					object:Destroy()
					known[object] = nil
				end
			end
		end
	end

	local function one(emitter: ParticleEmitter)
		for _, child in emitter:GetChildren() do
			remove(child)
		end
	end

	local function refresh(emitter: ParticleEmitter?)
		if closed then
			return
		end

		if emitter then
			one(emitter)
			return
		end

		for object in known do
			remove(object)
		end
	end

	for _, object in root:QueryDescendants("Configuration") do
		remove(object)
	end

	local added = root.DescendantAdded:Connect(function(object)
		if object:IsA("ParticleEmitter") then
			refresh(object)
		elseif object:IsA("Configuration") then
			remove(object)
		end
	end)

	return {
		refresh = refresh,

		clear = function()
			refresh(nil)
		end,

		destroy = function()
			if closed then
				return
			end

			refresh(nil)
			closed = true
			added:Disconnect()
			table.clear(known)
		end,
	}
end

return Badges
