--!strict
-- Owned, portable preview fields share the existing authoring configuration.
local State = require(script.Parent.Parent.Runtime.EditorState)

local Metadata = {}
local created: { [Configuration]: boolean } = setmetatable({}, { __mode = "k" }) :: any
local retired: { [Configuration]: boolean } = setmetatable({}, { __mode = "k" }) :: any

function Metadata.available(emitter: ParticleEmitter): boolean
	local _, ambiguous = State.previewHolder(emitter)
	return not ambiguous
end

function Metadata.write(emitter: ParticleEmitter, name: string, value: string?, before: any): Configuration?
	local holder, ambiguous = State.previewHolder(emitter)
	assert(not ambiguous, "The emitter has an unrelated authoring container.")
	local stored = if holder then holder:GetAttribute(name) else nil
	assert(stored == before, "Preview recovery changed; original preserved.")

	if stored == value then
		return holder
	end

	local target: Configuration

	if not holder then
		local fresh = Instance.new("Configuration")
		fresh.Name = State.previewAuthoring
		fresh:SetAttribute("Format", 1)
		fresh:SetAttribute(name, value)
		created[fresh] = true
		fresh.Parent = emitter

		target = fresh
	else
		holder:SetAttribute(name, value)
		target = holder
	end

	if State.previewHolder(emitter) ~= target or target:GetAttribute(name) ~= value then
		if target.Parent == emitter and target:GetAttribute(name) == value then
			target:SetAttribute(name, before)
		end

		error("Preview recovery changed while writing; original preserved.")
	end

	if value == nil and created[target] and #target:GetChildren() == 0 and #target:GetTags() == 0 then
		for attribute in target:GetAttributes() do
			if attribute ~= "Format" then
				return target
			end
		end

		-- Detach instead of Destroy: native Undo may return to a step whose
		-- snapshot holds this carrier, and its preview recovery record is how
		-- SourceEnabled restores the authored Enabled value there.
		retired[target] = true
		target.Parent = nil
		return nil
	end

	return target
end

-- True for a carrier this session detached after its last owned field cleared.
function Metadata.retired(holder: Configuration): boolean
	return retired[holder] == true
end

-- Native Redo can restore an older owned carrier alongside our more recent
-- display-only helper. Remove exactly that helper and preserve authored data.
function Metadata.retireDuplicateMute(
	emitter: ParticleEmitter,
	recorded: Configuration,
	helper: Configuration,
	stamp: string
)
	if
		not created[helper]
		or helper.Parent ~= emitter
		or recorded.Parent ~= emitter
		or helper.Name ~= State.previewAuthoring
		or recorded.Name ~= State.previewAuthoring
		or helper:GetAttribute("Format") ~= 1
		or recorded:GetAttribute("Format") ~= 1
		or helper:GetAttribute(State.previewMuteOwner) ~= stamp
		or recorded:GetAttribute(State.previewMuteOwner) ~= stamp
		or #helper:GetChildren() > 0
		or #helper:GetTags() > 0
	then
		return
	end

	for name in helper:GetAttributes() do
		if name ~= "Format" and name ~= State.previewMuteOwner then
			return
		end
	end

	for _, other in emitter:GetChildren() do
		if other.Name == State.previewAuthoring and other ~= recorded and other ~= helper then
			return
		end
	end

	helper.Parent = nil
end

return Metadata
