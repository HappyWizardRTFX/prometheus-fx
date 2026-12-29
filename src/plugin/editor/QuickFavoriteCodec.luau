--!strict
local Codec = { version = 2 }

function Codec.valid(raw: any): boolean
	if
		type(raw) ~= "table"
		or (raw.version ~= 1 and raw.version ~= Codec.version)
		or type(raw.items) ~= "table"
	then
		return false
	end

	local n, count = #raw.items, 0

	for key in raw.items do
		count += 1

		if type(key) ~= "number" or key < 1 or key > n or key % 1 ~= 0 then
			return false
		end
	end

	return count == n
end

function Codec.curveId(presetId: string): string
	return "Curve.Preset:" .. presetId
end

function Codec.effectId(presetId: string): string
	return "New.Preset:" .. presetId
end

-- Old curve entries still expose their original target for validation.
function Codec.target(id: string): any?
	local curve = id:match("^Curve%.Preset:(.+)$")
	if curve then
		return { kind = "Curve", presetId = curve }
	end

	local property, preset = id:match("^Curve%.Preset%.(Size):(.+)$")
	if not property then
		property, preset = id:match("^Curve%.Preset%.(Transparency):(.+)$")
	end

	if not property then
		property, preset = id:match("^Curve%.Preset%.(Squash):(.+)$")
	end

	if property and preset then
		return { kind = "Curve", property = property, presetId = preset }
	end

	local gradient = id:match("^Color%.Gradient:(.+)$")
	if gradient then
		return { kind = "Gradient", gradientId = gradient }
	end

	local effect = id:match("^New%.Preset:(.+)$")
	if effect then
		return { kind = "EffectPreset", presetId = effect }
	end

	local asset = id:match("^Texture%.Asset:(%d+)$")
	if asset then
		return { kind = "Texture", assetId = asset }
	end

	return nil
end

function Codec.canonicalId(id: string): string
	local target = Codec.target(id)
	return if target and target.kind == "Curve" then Codec.curveId(target.presetId) else id
end

function Codec.value(value: any): boolean
	local kind = type(value)

	return value == nil
		or kind == "string"
		or kind == "boolean"
		or (kind == "number" and value == value and math.abs(value) < math.huge)
end

function Codec.retired(id: string): string?
	if
		id:match("^Emitter%.[^.]+%.Burst%d+%.")
		or id:match("^Emitter%.OpenBurst%.")
		or id:match("^Emitter%.Track%.Stream%.(Mute)$")
		or id:match("^Emitter%.Track%.Stream%.(Delete)$")
		or id:match("^Emitter%.Track%.Stream%.(Expand)$")
	then
		return "This belongs to one emitter."
	elseif (id:match("^Curve%.Preset") or id:match("^Preset%.")) and Codec.target(id) == nil then
		return "The saved preset has no curve property."
	elseif
		id == "OpenQuickMenu"
		or id:match("^Example%.")
		or (id:match("%.Shelf%.") and id ~= "Color.Shelf.Restore" and id ~= "Color.Shelf.Trash")
	then
		return "This control is no longer supported in Favorites."
	end

	return nil
end

return Codec
