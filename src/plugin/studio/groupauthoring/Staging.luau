--!strict
-- Shows a change before it is saved.
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local Overrides = require(script.Parent.Parent.TextureOverrides)
local Helpers = require(script.Parent.Helpers)

local Staging = {}

-- Scene-only gesture copies keep the real emitters outside the preview and
-- native Undo. Selection and ownership are checked before every draw.
function Staging.previewStage(
	members: { ParticleEmitter },
	primary: ParticleEmitter,
	eligible: (ParticleEmitter) -> boolean,
	allowed: (ParticleEmitter) -> boolean,
	primaryOnly: boolean
)
	local copies: { [ParticleEmitter]: ParticleEmitter } = {}
	local owned: Temporary.Owned = {}
	local targets: { ParticleEmitter } = if primaryOnly then { primary } else members
	local function draw(apply: (ParticleEmitter, ParticleEmitter) -> ())
		for _, source in targets do
			if eligible(source) and allowed(source) then
				local copy = copies[source]
				if not copy then
					local ok, fresh = pcall(Helpers.previewCopy, source, owned)
					if ok and fresh then
						copy, copies[source] = fresh, fresh
					end
				end

				if copy then
					Overrides.appearance(source, copy)
					apply(source, copy)
				end
			elseif copies[source] then
				local copy = copies[source]
				if owned[copy] and not Temporary.retire(owned, copy) then
					Helpers.silencePreview(copy)
				end

				copies[source] = nil
			end
		end
	end

	return {
		draw = draw,

		close = function()
			Helpers.retirePreviews(owned)
			table.clear(copies)
		end,
	}
end

return Staging
