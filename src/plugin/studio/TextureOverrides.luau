--!strict
-- The source remains the editing and playback identity. Only its local rendering changes.
local Flipbook = require(script.Parent.FlipbookProperties)

local active: { [ParticleEmitter]: { copy: ParticleEmitter, patch: Flipbook.Patch? } } = {}
local Overrides = {}

function Overrides.copy(source: ParticleEmitter): ParticleEmitter?
	local session = active[source]
	return if session then session.copy else nil
end

function Overrides.patch(source: ParticleEmitter): Flipbook.Patch?
	local session = active[source]
	return if session then session.patch else nil
end

function Overrides.bind(source: ParticleEmitter, copy: ParticleEmitter, patch: Flipbook.Patch?)
	assert(not active[source], "A texture preview already owns this emitter.")
	active[source] = { copy = copy, patch = patch }
end

function Overrides.update(source: ParticleEmitter, copy: ParticleEmitter, patch: Flipbook.Patch?)
	local session = active[source]
	if session and session.copy == copy then
		session.patch = patch
	end
end

function Overrides.release(source: ParticleEmitter, copy: ParticleEmitter)
	if Overrides.copy(source) == copy then
		active[source] = nil
	end
end

function Overrides.appearance(source: ParticleEmitter, copy: ParticleEmitter)
	local display = Overrides.copy(source) or source
	local content = display.TextureContent
	if content == Content.none and display.Texture ~= "" then
		content = Content.fromUri(display.Texture)
	end

	if copy.TextureContent ~= content then
		copy.TextureContent = content
	end

	local modifier = display.LocalTransparencyModifier
	if copy.LocalTransparencyModifier ~= modifier then
		copy.LocalTransparencyModifier = modifier
	end

	Flipbook.sync(source, copy, Overrides.patch(source))
end

return Overrides
