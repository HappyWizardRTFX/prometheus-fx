--!strict
local Assets = game:GetService("AssetService")
local Studio = game:GetService("StudioService")
local ContentProvider = game:GetService("ContentProvider")
local Marketplace = game:GetService("MarketplaceService")
local RunService = game:GetService("RunService")
local TextureId = require(script.Parent.TextureId)

local Platform = {}
local imageType, decalType = Enum.AssetType.Image.Value, Enum.AssetType.Decal.Value
local assetNames: { [number]: string } = {}

for _, item in Enum.AssetType:GetEnumItems() do
	assetNames[item.Value] = item.Name
end

local cached: { [number]: number? } = {}
local cacheOrder: { number } = {}
local inFlight = 0
local maxInFlight, cacheLimit = 2, 128

type Request = { caller: thread, work: () -> (any, any?, any?) }

local requests: { Request } = {}
local function startRequests()
	while inFlight < maxInFlight and #requests > 0 do
		local request = table.remove(requests, 1)
		if request and coroutine.status(request.caller) == "suspended" then
			inFlight += 1
			task.defer(function()
				local ok, first, second, third = pcall(request.work)
				inFlight -= 1
				startRequests()

				if coroutine.status(request.caller) == "suspended" then
					task.spawn(request.caller, ok, first, second, third)
				end
			end)
		end
	end
end

local function request(work: () -> (any, any?, any?)): (boolean, any, any, any)
	table.insert(requests, { caller = coroutine.running(), work = work })
	task.defer(startRequests)
	return coroutine.yield()
end

export type Ports = {
	prompt: () -> { any }?,
	decode: (string) -> any,
	upload: (any, string) -> (any, any),
	accessible: (string) -> boolean,
	isolated: () -> (boolean, string?),
}

function Platform.isolated(): (boolean, string?)
	if RunService:IsRunning() then
		return false, "Stop Play before trying a temporary texture."
	end

	-- Published Solo Edit has no NetworkClient. Team Create Edit does.
	if game:FindService("NetworkClient") then
		return false, "Temporary try-on is unavailable in Team Create. File preview is still available."
	end

	return true, nil
end

function Platform.cachedTextureStatus(uri: string): Enum.AssetFetchStatus?
	local ok, status = pcall(ContentProvider.GetAssetFetchStatus, ContentProvider, uri)
	return if ok then status else nil
end

function Platform.assetType(id: number): number?
	local ok, info = pcall(Marketplace.GetProductInfoAsync, Marketplace, id, Enum.InfoType.Asset)

	return if ok
			and type(info) == "table"
			and type(info.AssetTypeId) == "number"
		then info.AssetTypeId
		else nil
end

function Platform.assetTypeName(kind: number): string
	return assetNames[kind] or "non-image asset"
end

local function lookupType(id: number): number?
	local result = cached[id]
	if result then
		return result
	end

	local kind = Platform.assetType(id)
	if not kind then
		return nil
	end

	if not cached[id] then
		if #cacheOrder >= cacheLimit then
			local first = table.remove(cacheOrder, 1)
			if first then
				cached[first] = nil
			end
		end

		table.insert(cacheOrder, id)
	end

	cached[id] = kind
	return kind
end

function Platform.classify(id: number): number?
	local known = cached[id]
	if known then
		return known
	end

	local ok, result = request(function()
		return lookupType(id)
	end)

	return if ok then result else nil
end

local function accessible(uri: string): boolean
	local loaded = false
	local probe = Instance.new("ParticleEmitter")
	local ok = pcall(function()
		probe.Texture = uri
		ContentProvider:PreloadAsync({ probe }, function(_, status)
			loaded = status == Enum.AssetFetchStatus.Success
		end)
	end)

	probe:Destroy()
	return ok and loaded
end

function Platform.resolveImage(id: TextureId.TextureRef): (TextureId.TextureRef?, string?)
	if type(id) == "string" then
		if TextureId.parse(id) ~= id then
			return nil, "This built-in texture address is invalid."
		end

		local ok, loaded = request(function()
			return accessible(id)
		end)

		return if ok and loaded then id else nil,
			if ok and loaded then nil else "This built-in texture is unavailable."
	end

	local kind = Platform.classify(id)
	if kind == imageType then
		return id, nil
	elseif kind == decalType then
		return nil,
			"This is a Decal ID, not an Image ID. In Creator Store or Toolbox, use Copy Texture ID. Nothing changed."
	elseif not kind then
		return nil, "Could not verify this image. Try again."
	end

	return nil, "This is a " .. Platform.assetTypeName(kind) .. ", not an image. Nothing changed."
end

function Platform.new(): Ports
	return {
		prompt = function()
			return Studio:PromptImportFilesAsync({ "png", "jpg", "jpeg" })
		end,

		decode = function(uri)
			return Assets:CreateEditableImageAsync(Content.fromUri(uri))
		end,

		upload = function(image, name)
			return Assets:CreateAssetAsync(image, Enum.AssetType.Image, { Name = name })
		end,

		accessible = accessible,
		isolated = Platform.isolated,
	}
end

return Platform
