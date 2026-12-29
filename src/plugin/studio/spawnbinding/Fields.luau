--!strict
-- Reads and writes one value of an emitter. A name with @ is not an attribute.
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Marker = require(script.Parent.Parent.IsolationMarker)

local Fields = {}

type Read = (e: ParticleEmitter) -> unknown
type Write = (e: ParticleEmitter, value: any) -> ()

local function setTag(tag: string): Write
	return function(e, value)
		if value then
			e:AddTag(tag)
		else
			e:RemoveTag(tag)
		end
	end
end

local function readTag(tag: string): Read
	return function(e)
		return e:HasTag(tag)
	end
end

-- Solo shows its own Enabled and keeps the authored value in its marker.
local function readSoloEnabled(e: ParticleEmitter): unknown
	local record = Marker.read(e)
	return if record and record.owner == game:GetService("StudioService"):GetUserId()
		then record.enabled
		else nil
end

local function writeSoloEnabled(e: ParticleEmitter, value: any)
	local record = Marker.read(e)
	if record and type(value) == "boolean" then
		Marker.set(
			e,
			Marker.encode(
				record.owner,
				value,
				record.name,
				record.expectedEnabled,
				if record.v == 4 then record.expectedName else nil,
				record.expectedNative
			)
		)
	end
end

local readers: { [string]: Read } = {
	["@RangeOrder"] = function(e)
		return e:GetAttribute("PFXRangeOrder") or false
	end,
	["@LifeRange"] = function(e)
		return e:GetAttribute("PFXLifeRange") or false
	end,
	["@Rate"] = function(e)
		return e.Rate
	end,
	["@Lifetime"] = function(e)
		return e.Lifetime
	end,
	["@Enabled"] = function(e)
		return e.Enabled
	end,
	["@SoloEnabled"] = readSoloEnabled,
	["@TimedStream"] = readTag(Schema.durationTag),
	["@Portable"] = readTag(Schema.burstTag),
	["@LegacyAutoPlay"] = readTag(Schema.legacyTag),
	["@AutoPlay"] = readTag(Schema.tag),
}

local writers: { [string]: Write } = {
	["@RangeOrder"] = function(e, value)
		e:SetAttribute("PFXRangeOrder", if value == false then nil else value)
	end,
	["@LifeRange"] = function(e, value)
		e:SetAttribute("PFXLifeRange", if value == false then nil else value)
	end,
	["@Rate"] = function(e, value)
		e.Rate = value
	end,
	["@Lifetime"] = function(e, value)
		e.Lifetime = value
	end,
	["@Enabled"] = function(e, value)
		e.Enabled = value
	end,
	["@SoloEnabled"] = writeSoloEnabled,
	["@TimedStream"] = setTag(Schema.durationTag),
	["@Portable"] = setTag(Schema.burstTag),
	["@LegacyAutoPlay"] = setTag(Schema.legacyTag),
	["@AutoPlay"] = setTag(Schema.tag),
}

function Fields.readField(e: ParticleEmitter, key: string): any
	local read = readers[key]
	return if read then read(e) else e:GetAttribute(key)
end

function Fields.writeField(e: ParticleEmitter, key: string, value: any)
	local write = writers[key]
	if write then
		write(e, value)
	else
		e:SetAttribute(key, value)
	end
end

return Fields
