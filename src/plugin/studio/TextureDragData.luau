--!strict
local TextureId = require(script.Parent.TextureId)

local DragData = {}

function DragData.content(uri: string?, legacy: string): TextureId.TextureRef?
	return TextureId.parse(if uri and uri ~= "" then uri else legacy)
end

local function fromInstance(source: Instance, depth: number?): TextureId.TextureRef?
	if not source:IsDescendantOf(game) then
		return nil
	end

	local function portable(field: string, legacy: string): TextureId.TextureRef?
		local ok, uri = pcall(function(): string?
			return (source :: any)[field].Uri
		end)

		return DragData.content(if ok then uri else nil, legacy)
	end

	local function legacy(field: string): string
		local ok, value = pcall(function(): any
			return (source :: any)[field]
		end)

		return if ok and type(value) == "string" then value else ""
	end

	-- Decal and Texture keep their image in TextureContent (legacy Texture).
	if source:IsA("Decal") then
		return portable("TextureContent", legacy("Texture"))
	elseif source:IsA("ParticleEmitter") then
		return TextureId.current(source)
	elseif source:IsA("ImageLabel") or source:IsA("ImageButton") then
		return portable("ImageContent", legacy("Image"))
	elseif source:IsA("SurfaceAppearance") or source:IsA("MaterialVariant") then
		return portable("ColorMapContent", legacy("ColorMap"))
	elseif source:IsA("Beam") or source:IsA("Trail") then
		return portable("TextureContent", legacy("Texture"))
	elseif source:IsA("MeshPart") then
		local own = portable("TextureContent", legacy("TextureID"))
		if own then
			return own
		end
	elseif source:IsA("SpecialMesh") then
		return portable("TextureContent", legacy("TextureId"))
	end

	-- A part, attachment, model or folder whose 3D texture-bearing descendants share one texture uses it.
	if
		(depth or 0) == 0
		and (
			source:IsA("BasePart")
			or source:IsA("Attachment")
			or source:IsA("Model")
			or source:IsA("Folder")
		)
	then
		local found: TextureId.TextureRef? = nil
		local descendants = source:GetDescendants()
		if #descendants > 128 then
			return nil
		end

		for _, descendant in descendants do
			if
				descendant:IsA("Decal")
				or descendant:IsA("SurfaceAppearance")
				or descendant:IsA("SpecialMesh")
				or descendant:IsA("MeshPart")
				or descendant:IsA("Beam")
				or descendant:IsA("Trail")
			then
				local image = fromInstance(descendant, 1)
				if image then
					if found and found ~= image then
						return nil
					end

					found = image
				end
			end
		end

		return found
	end

	return nil
end

-- Texture-bearing Explorer objects other than emitters; used by the Texture tab banner.
function DragData.instance(source: Instance?): TextureId.TextureRef?
	if not source then
		return nil
	end

	local ok, image = pcall(fromInstance, source)
	return if ok then image else nil
end

function DragData.image(payload: any): TextureId.TextureRef?
	if
		type(payload) ~= "table" and not (typeof(payload) == "Instance" and payload:IsA("PluginDragEvent"))
	then
		return nil
	end

	local data = payload.Data
	if typeof(data) == "Instance" then
		return fromInstance(data)
	end

	local mime = payload.MimeType

	-- Studio Toolbox emits the asset URL MIME type for insertion drags.
	if
		(mime ~= "text/plain" and mime ~= "text/uri-list" and mime ~= "text/x-roblox-asset-url")
		or type(data) ~= "string"
		or #data > 2048
	then
		return nil
	end

	if mime == "text/uri-list" then
		for line in data:gmatch("[^\r\n]+") do
			local uri = line:match("^%s*([%a][%w+%.%-]*://%S+)%s*$")
			local image = if uri then TextureId.parse(uri) else nil
			if image then
				return image
			end
		end

		return nil
	end

	return TextureId.parse(data)
end

return DragData
