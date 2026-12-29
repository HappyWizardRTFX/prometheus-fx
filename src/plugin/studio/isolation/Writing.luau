--!strict
-- Mutes and unmutes emitters.
local Marker = require(script.Parent.Parent.IsolationMarker)
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local EditorState = require(script.Parent.Parent.Parent.Runtime.EditorState)
local Context = require(script.Parent.Context)

local Writing = {}

-- Creates write.
function Writing.create(solo: Context.Context)
	local releaseCurrent = solo.releaseCurrent

	local function write(
		emitter: ParticleEmitter,
		enabled: boolean,
		name: string,
		marker: string?,
		release: Context.PendingRelease?
	)
		local originalName = emitter.Name

		if marker == nil then
			local stored = Marker.read(emitter)
			assert(
				not stored or stored.owner == solo.owner,
				"Solo ownership changed; recovery data was preserved."
			)
		end

		if
			emitter.Enabled == enabled
			and emitter.Name == name
			and emitter:GetAttribute(Marker.attribute) == marker
			and emitter:GetAttribute(Marker.legacy) == nil
		then
			return
		end

		if solo.journal and not solo.journal[emitter] then
			solo.journal[emitter] = {
				enabled = emitter.Enabled,
				name = emitter.Name,
				marker = emitter:GetAttribute(Marker.attribute) :: string?,
				legacyMarker = emitter:GetAttribute(Marker.legacy),
				preview = (EditorState.previewWire(emitter)),
			}
		end

		if SourceEnabled.owns(emitter) then
			local saved = solo.state.saved[emitter]
			SourceEnabled.context(emitter, enabled, if saved then saved.enabled else enabled, marker)
			enabled = false
		end

		-- Persist the baseline before either temporary property. Clear it only after restoration.
		if marker ~= nil then
			Marker.set(emitter, marker)
		end

		if release then
			assert(releaseCurrent(emitter, release), "Solo marker changed during release.")
		end

		if emitter.Enabled ~= enabled then
			emitter.Enabled = enabled
		end

		if release then
			assert(releaseCurrent(emitter, release), "Solo marker changed during release.")
		end

		if emitter.Name ~= name and (not release or emitter.Name == originalName) then
			emitter.Name = name
		end

		if marker == nil then
			if release then
				assert(releaseCurrent(emitter, release), "Solo marker changed during release.")

				if release.marker ~= nil then
					emitter:SetAttribute(Marker.attribute, nil)
				elseif release.legacy ~= nil then
					emitter:SetAttribute(Marker.legacy, nil)
				end

				assert(
					solo.state.saved[emitter] == release.saved
						and emitter:IsDescendantOf(solo.root)
						and not Marker.exists(emitter),
					"Solo marker changed during release."
				)
			else
				Marker.set(emitter, nil)
			end
		end
	end
	solo.write = write
end

return Writing
