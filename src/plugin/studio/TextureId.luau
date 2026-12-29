--!strict
local BatchEdit = require(script.Parent.BatchEdit)
local Temporary = require(script.Parent.TemporaryPreview)
local Flipbook = require(script.Parent.FlipbookProperties)

-- Texture ID field (T1/T2): parse what the user pastes, write the emitter's
-- Texture as one ChangeHistory step, and keep the last few IDs per place.
local Read = require(script.Parent.SettingsRead)

local Id = {}
Id.recentLimit = 8
Id.settingsKey = "PFX_TextureRecent_v1"
Id.placeKeyPrefix = "PFX_TextureRecent_v2_Place_"
Id.localKey = "PFX_TextureRecent_v2_Local"

export type TextureRef = number | string

local function valid(n: number?): number?
	if n and n > 0 and n % 1 == 0 and n <= 9007199254740991 then
		return n
	end

	return nil
end

local function queryField(query: string, key: string): string?
	local result: string? = nil

	for field in string.gmatch(query, "[^&]+") do
		local name, value = string.match(field, "^([^=]+)=(.*)$")
		if name and string.lower(name) == key then
			if result ~= nil and result ~= value then
				return nil
			end

			result = value
		end
	end

	return result
end

local function decimalId(text: string?): number?
	return if text and string.match(text, "^%d+$") then valid(tonumber(text)) else nil
end

local function builtIn(path: string): string?
	if #path > 512 or not path:match("^textures/[%w_./%-]+$") or path:find("//", 1, true) then
		return nil
	end

	for segment in path:gmatch("[^/]+") do
		if segment == "." or segment == ".." then
			return nil
		end
	end

	return if path:sub(-1) == "/" then nil else "rbxasset://" .. path
end

function Id.parse(text: string): TextureRef?
	local value = string.match(text, "^%s*(.-)%s*$") or ""
	local scheme, address = string.match(value, "^([%a]+)://(.*)$")
	local protocol = if scheme then string.lower(scheme) else nil
	if protocol == "rbxassetid" or (not protocol and string.match(value, "^%d+$")) then
		return decimalId(address or value)
	end

	if protocol == "rbxasset" and address then
		return builtIn(address)
	end

	local location = string.match(address or value, "^[^#]*") or ""

	if protocol == "rbxthumb" then
		return if string.lower(queryField(location, "type") or "") == "asset"
			then decimalId(queryField(location, "id"))
			else nil
	end

	if protocol and protocol ~= "https" and protocol ~= "http" then
		return nil
	end

	local hostname, port, path, query = string.match(location, "^([%w%.%-]+)(:?%d*)(/[^?]*)%??(.*)$")
	if not hostname or not path or (port ~= "" and port ~= ":443") then
		return nil
	end

	local host = string.lower(hostname)
	local web = host == "roblox.com" or host == "www.roblox.com"
	local delivery = host == "assetdelivery.roblox.com"
	local toolbox = host == "assetgame.roblox.com"

	path = string.lower(path)

	if web or host == "create.roblox.com" then
		path = (path:gsub("^/[a-z][a-z]%-[a-z][a-z]/", "/"):gsub("^/[a-z][a-z]/", "/"))
	end

	local endpoint = string.gsub(path, "/$", "")
	if
		((web or toolbox) and string.lower(endpoint) == "/asset")
		or (delivery and (endpoint == "/v1/asset" or endpoint == "/v2/asset"))
	then
		return decimalId(queryField(query or "", "id"))
	end

	local route, digits = string.match(path .. "/", "^/(.-)/(%d+)/")
	if web and (route == "library" or route == "catalog" or route == "asset") then
		return decimalId(digits)
	end

	if web or host == "create.roblox.com" then
		if route == "store/asset" or route == "marketplace/asset" then
			return decimalId(digits)
		end

		if host == "create.roblox.com" then
			return decimalId(path:match("^/dashboard/creations/store/(%d+)/configure/?$"))
		end
	end

	return nil
end

function Id.storageKey(id: TextureRef): string
	return if type(id) == "number" then string.format("%.0f", id) else id
end

function Id.uri(id: TextureRef): string
	return if type(id) == "number" then "rbxassetid://" .. Id.storageKey(id) else id
end

function Id.address(target: Instance?): string
	if not target then
		return ""
	end

	local okContent, content = pcall(function(): Content
		return (target :: any).TextureContent
	end)
	if okContent and content then
		if content.Uri then
			return content.Uri
		elseif content.Object then
			return ""
		end
	end

	local ok, address = pcall(function(): string
		return (target :: any).Texture
	end)

	return if ok and type(address) == "string" then address else ""
end

function Id.current(target: Instance?): TextureRef?
	return Id.parse(Id.address(target))
end

-- The text a single edit inserted, found by trimming the common prefix and
-- suffix. Typing inserts one character; deleting inserts none; a paste (also
-- over a selection) inserts several. Only a paste may apply immediately.
function Id.inserted(before: string, after: string): string
	local prefix = 0
	local limit = math.min(#before, #after)
	while prefix < limit and string.byte(before, prefix + 1) == string.byte(after, prefix + 1) do
		prefix += 1
	end

	local suffix = 0
	while
		suffix < limit - prefix
		and string.byte(before, #before - suffix) == string.byte(after, #after - suffix)
	do
		suffix += 1
	end

	return string.sub(after, prefix + 1, #after - suffix)
end

-- The ID to apply at once for this edit, or nil when it is ordinary typing or
-- deleting (those apply on Enter / focus loss instead).
function Id.pasted(before: string, after: string): TextureRef?
	if #Id.inserted(before, after) < 2 then
		return nil
	end

	return Id.parse(after)
end

function Id.prepare(target: Instance?, id: TextureRef?, flipbook: Flipbook.Patch?): (BatchEdit.Plan?, string?)
	if
		not target
		or not target:IsA("ParticleEmitter")
		or not target:IsDescendantOf(game)
		or Temporary.is(target)
	then
		return nil, "Select an emitter first."
	end

	if (id and Id.parse(Id.storageKey(id)) ~= id) or (not id and not flipbook) then
		return nil, "This texture is unavailable."
	end

	local parent = target.Parent
	local fields: { BatchEdit.Field } = {}

	if id and Id.current(target) ~= id then
		table.insert(fields, {
			before = target.TextureContent,
			after = Content.fromUri(Id.uri(id)),

			read = function()
				return target.TextureContent
			end,

			write = function(value)
				target.TextureContent = value
			end,
		})
	end

	local plan: BatchEdit.Plan = {
		fields = fields,

		guard = function()
			return target.Parent == parent and target:IsDescendantOf(game) and not Temporary.is(target)
		end,
	}

	if flipbook then
		local issue = Flipbook.append(target, flipbook, plan)
		if issue then
			return nil, issue
		end
	end

	return plan, nil
end

function Id.apply(
	target: Instance?,
	id: TextureRef,
	verify: ((TextureRef) -> (boolean, string?))?,
	current: (() -> boolean)?,
	flipbook: Flipbook.Patch?
): (boolean, string?)
	local plan, reason = Id.prepare(target, id, flipbook)
	if not plan then
		return false, reason
	end

	if verify then
		local ok, problem = verify(id)
		if not ok then
			return false, problem
		end
	end

	local count, problem = BatchEdit.apply({ plan }, "Set texture", current or plan.guard)
	return count ~= nil, problem
end

export type Snapshot = {
	emitter: ParticleEmitter,
	texture: Content,
	parent: Instance?,
	layout: Enum.ParticleFlipbookLayout,
	columns: number,
	rows: number,
}

function Id.snapshot(emitter: ParticleEmitter): Snapshot
	return {
		emitter = emitter,
		texture = emitter.TextureContent,
		parent = emitter.Parent,
		layout = emitter.FlipbookLayout,
		columns = emitter.FlipbookSizeX,
		rows = emitter.FlipbookSizeY,
	}
end

function Id.conflict(before: Snapshot, patch: Flipbook.Patch?): string?
	local source = before.emitter
	if source.Parent ~= before.parent or source.TextureContent ~= before.texture then
		return "The emitter's texture changed. Try again."
	end

	if patch and (patch.layout or patch.columns or patch.rows) then
		if
			source.FlipbookLayout ~= before.layout
			or source.FlipbookSizeX ~= before.columns
			or source.FlipbookSizeY ~= before.rows
		then
			return "The emitter's flipbook grid changed. Try again."
		end
	end

	return nil
end

function Id.resolvePlans(
	targets: { Instance } | { ParticleEmitter },
	id: TextureRef,
	resolve: (TextureRef) -> (TextureRef?, string?),
	current: () -> boolean,
	allowed: ((Instance) -> boolean)?,
	flipbook: (Flipbook.Patch | ((TextureRef) -> Flipbook.Patch?))?
): ({ BatchEdit.Plan }?, string?, TextureRef?)
	local originals: { Snapshot } = {}

	for _, e in targets :: { Instance } do
		if not e:IsA("ParticleEmitter") or not e:IsDescendantOf(game) or Temporary.is(e) then
			return nil, "Select an emitter first.", nil
		end

		table.insert(originals, Id.snapshot(e))
	end

	if #originals == 0 or not current() then
		return nil, "Select an emitter first.", nil
	end

	local image, message = resolve(id)
	if not image then
		return nil, message, nil
	end

	if not current() then
		return nil, "The selection changed while looking up the image.", nil
	end

	local patch = if type(flipbook) == "function" then flipbook(image) else flipbook
	local plans: { BatchEdit.Plan } = {}

	for _, original in originals do
		local conflict = Id.conflict(original, patch)
		if conflict then
			return nil, conflict, nil
		end

		local e = original.emitter
		local plan, issue = Id.prepare(e, image, patch)
		if not plan then
			return nil, issue, nil
		end

		if allowed then
			local guard = plan.guard
			plan.guard = function()
				return guard() and allowed(e)
			end
		end

		table.insert(plans, plan)
	end

	return plans, nil, image
end

export type RecentEdit = ({ TextureRef }) -> { TextureRef }?

export type Recent = {
	read: (boolean?) -> ({ TextureRef }, boolean?, boolean?),
	edit: (RecentEdit) -> { TextureRef }?,
	write: ({ TextureRef }) -> boolean?,
}

-- Most recent first, unique, capped at recentLimit.
function Id.push(list: { TextureRef }, id: TextureRef): { TextureRef }
	local result = { id }

	for _, existing in list do
		if existing ~= id and #result < Id.recentLimit then
			table.insert(result, existing)
		end
	end

	return result
end

-- Preserve the published-place keys and use one personal list for local places.
-- The legacy list may seed either, and remains intact for older installations.
function Id.store(pluginInstance: Plugin, placeId: number?): Recent
	local lastWrite: { placeId: number, values: { TextureRef } }? = nil

	local function place(): number
		return if placeId ~= nil then placeId else game.PlaceId
	end

	local function setting(id: number): string
		return if id > 0 then Id.placeKeyPrefix .. string.format("%.0f", id) else Id.localKey
	end

	local function storedId(value: any): TextureRef?
		if type(value) == "number" then
			return valid(value)
		elseif type(value) == "string" then
			return if value:sub(1, 11) == "rbxasset://" then builtIn(value:sub(12)) else decimalId(value)
		end

		return nil
	end

	local function list(raw: any): { TextureRef }
		local result: { TextureRef } = {}

		if type(raw) == "table" then
			for _, value in raw do
				local id = storedId(value)
				if id and not table.find(result, id) and #result < Id.recentLimit then
					table.insert(result, id)
				end
			end
		end

		return result
	end

	local function known(raw: any, forWrite: boolean?): boolean
		if raw == nil then
			return true
		end

		if type(raw) ~= "table" then
			return false
		end

		local count = 0

		for key, value in raw do
			if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #raw then
				return false
			end

			if forWrite and not storedId(value) then
				return false
			end

			count += 1
		end

		return count == #raw
	end

	local function load(
		id: number,
		forWrite: boolean?,
		singleAttempt: boolean?
	): (boolean, { TextureRef }, boolean?)
		local key = setting(id)
		local readable, stored, coldNil = Read.get(pluginInstance, key, singleAttempt)
		if place() ~= id or not known(stored, forWrite) then
			return false, {}
		end

		if not readable then
			if singleAttempt and coldNil then
				local legacyReady, legacy = Read.get(pluginInstance, Id.settingsKey, true)
				if legacyReady and place() == id and known(legacy) then
					return false, list(legacy), true
				end
			end

			return false, {}
		end

		if stored ~= nil then
			return true, list(stored)
		end

		local available, raw = Read.get(pluginInstance, Id.settingsKey, singleAttempt)
		if not available or place() ~= id then
			return false, {}
		end

		-- A second window may seed this place during the legacy lookup.
		if forWrite then
			local rechecked, latest = Read.get(pluginInstance, key)
			if not rechecked or place() ~= id or not known(latest, true) then
				return false, {}
			end

			if latest ~= nil then
				return true, list(latest)
			end
		end

		return true, if known(raw) then list(raw) else {}
	end

	local function edit(change: RecentEdit, writeUnchanged: boolean?): { TextureRef }?
		local id = place()
		local available, previous = load(id, true)
		if not available then
			return nil
		end

		local requested = change(table.clone(previous))
		if not requested or place() ~= id then
			return nil
		end

		local current = list(requested)
		if not writeUnchanged and Read.equal(previous, current) then
			return previous
		end

		local key = setting(id)
		local written = pcall(pluginInstance.SetSetting, pluginInstance, key, current)
		local readBack, observed = Read.get(pluginInstance, key)
		if written and readBack and place() == id and Read.equal(current, observed) then
			lastWrite = { placeId = id, values = table.clone(current) }
			return current
		end

		return nil
	end

	return {
		read = function(singleAttempt: boolean?): ({ TextureRef }, boolean, boolean?)
			local id, before = place(), lastWrite
			local available, current, provisional = load(id, false, singleAttempt)
			local latest = lastWrite
			if latest and latest ~= before and latest.placeId == id and place() == id then
				return table.clone(latest.values), true, false
			end

			return current, available, provisional
		end,

		edit = edit,

		write = function(values: { TextureRef }): boolean
			return edit(function()
				return values
			end, true) ~= nil
		end,
	}
end

return Id
