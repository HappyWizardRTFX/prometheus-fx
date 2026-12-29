--!strict
local EditorState = require(script.Parent.Parent.Runtime.EditorState)
local Http = game:GetService("HttpService")
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)

local Marker = {
	attribute = Identity.isolation.attribute,
	legacy = Identity.isolation.legacy,
	suffix = Identity.isolation.suffix,
}

export type Record = EditorState.SoloRecord

function Marker.strip(name: string): string
	while true do
		local removed = false

		for _, suffix in { Marker.suffix, Identity.isolation.previousSuffix, Identity.isolation.legacySuffix } do
			if name:sub(-#suffix) == suffix then
				name = name:sub(1, -#suffix - 1)
				removed = true
				break
			end
		end

		if not removed then
			break
		end
	end

	return name
end

function Marker.exists(emitter: ParticleEmitter): boolean
	return emitter:GetAttribute(Marker.attribute) ~= nil or emitter:GetAttribute(Marker.legacy) ~= nil
end

function Marker.raw(emitter: ParticleEmitter): (any, string?)
	return EditorState.rawSolo(emitter)
end

function Marker.set(emitter: ParticleEmitter, value: string?)
	emitter:SetAttribute(Marker.attribute, value)
	emitter:SetAttribute(Marker.legacy, nil)
end

function Marker.read(emitter: ParticleEmitter): (Record?, string?)
	return EditorState.solo(emitter)
end

function Marker.encode(
	owner: number,
	enabled: boolean,
	name: string,
	shown: boolean,
	expectedName: string?,
	expectedNative: boolean?
): string
	if expectedName then
		return Http:JSONEncode({
			v = 4,
			owner = owner,
			enabled = enabled,
			name = name,
			expectedEnabled = shown,
			expectedName = expectedName,
			expectedNative = expectedNative,
		})
	end

	return string.format(
		"%s by PFX Solo. Turn Solo off to restore. (was %s · user %.0f)",
		if shown then "Shown" else "Hidden",
		if enabled then "on" else "off",
		owner
	)
end

function Marker.original(emitter: ParticleEmitter, record: Record): (boolean, string)
	local expected = if record.expectedNative ~= nil then record.expectedNative else record.expectedEnabled
	local preview = EditorState.preview(emitter)

	return if preview
		then EditorState.authoredEnabled(emitter)
		else (if emitter.Enabled == expected then record.enabled else emitter.Enabled),
		if emitter.Name == record.expectedName then record.name else emitter.Name
end

function Marker.authoredName(object: Instance): string
	if object:IsA("ParticleEmitter") then
		local record = Marker.read(object)
		if record and object.Name == record.expectedName then
			return record.name
		end
	end

	return object.Name
end

return Marker
