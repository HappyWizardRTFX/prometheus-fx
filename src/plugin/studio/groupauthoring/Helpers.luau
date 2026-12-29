--!strict
-- What several modules of this folder use.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Identity = require(script.Parent.Parent.Parent.Shared.ProductIdentity)
local Metadata = require(script.Parent.Parent.AuthoringMetadata)
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local Overrides = require(script.Parent.Parent.TextureOverrides)

local Helpers = {}

Helpers.lightingKey = "EmitterLighting"

Helpers.previewLimit = 50

function Helpers.legacy(emitter: ParticleEmitter, def: Types.PropertyDefinition): boolean
	local old = (Identity.authoring.attributes :: { [string]: string })[def.attribute]
	if old and emitter:GetAttribute(old) ~= nil then
		return true
	end

	for _, child in emitter:GetChildren() do
		if child.Name == Metadata.legacyName then
			if child:GetAttribute(def.attribute) ~= nil or (old and child:GetAttribute(old) ~= nil) then
				return true
			end
		elseif child.Name == Metadata.name and old and child:GetAttribute(old) ~= nil then
			return true
		end
	end

	return false
end

function Helpers.previewCopy(source: ParticleEmitter, owned: Temporary.Owned): ParticleEmitter?
	local parent = source.Parent
	if
		not source:IsDescendantOf(workspace)
		or not parent
		or not (Schema.isPartContainer(parent) or parent:IsA("Attachment"))
	then
		return nil
	end

	local emitter = Instance.fromExisting(source) :: ParticleEmitter
	Overrides.appearance(source, emitter)
	emitter.Name = "Prometheus FX Group Preview"
	emitter.Archivable = false
	emitter.Enabled, emitter.Rate = false, 0
	for key in emitter:GetAttributes() do
		emitter:SetAttribute(key, nil)
	end

	for _, tag in emitter:GetTags() do
		emitter:RemoveTag(tag)
	end

	emitter:SetAttribute(Identity.temporary.attribute, true)
	owned[emitter] = true
	emitter.Parent = parent

	return emitter
end

function Helpers.silencePreview(copy: ParticleEmitter)
	pcall(function()
		copy.Enabled, copy.Rate = false, 0
		copy:Clear()
	end)
end

function Helpers.retirePreviews(owned: Temporary.Owned)
	if not Temporary.retireAll(owned) then
		-- Preserve foreign children when inline callbacks prevent safe retirement.
		for copy in owned do
			Helpers.silencePreview(copy :: ParticleEmitter)
		end
	end
end

return Helpers
