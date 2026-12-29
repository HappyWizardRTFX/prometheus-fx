--!strict
local Http = game:GetService("HttpService")
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local Names = require(script.Parent.Parent.editor.PresetNames)
local Snapshot = require(script.Parent.EmitterPresetSnapshot)
local Safe = require(script.Parent.SafePayload)
local Group = require(script.Parent.GroupPreset)
local Read = require(script.Parent.SettingsRead)

local Store = { key = Identity.presets.key, limit = 100, maximumRecordBytes = 8 * 1024 * 1024 }
Store.__index = Store
local comparison = "NFC_FULL_17_0_0"

export type Payload = {
	version: number,
	id: string,
	name: string,
	nameEncoding: string,
	comparison: string,
	revision: number,
	saved: number,
	emitter: Snapshot.Data,
	-- Version 2 only: a group structure (GroupPreset). Version 1 plugins
	-- read version 2 records as read-only, so groups never lose data.
	group: Group.Data?,
}

export type Record = {
	id: string,
	name: string,
	key: string?,
	wire: string,
	readonly: boolean,
	problem: string?,
	payload: Payload?,
}

export type View = {
	raw: any,
	records: { [string]: Record },
	list: { Record },
	count: number,
	current: string,
	readonly: boolean,
	problem: string?,
}

export type Result = {
	ok: boolean,
	id: string?,
	wire: string?,
	message: string?,
	conflictId: string?,
	renamePeers: { [string]: string }?,
}

export type Guard = (() -> boolean)?

export type Store = typeof(setmetatable(
	{} :: {
		plugin: Plugin,
		busy: boolean,
		closed: boolean,
		memoryCurrent: string?,
		cache: { [string]: Record },
		last: View?,
		write: ((string, any, Guard) -> ())?,
	},
	Store
))

local function guid(id: any): boolean
	return type(id) == "string"
		and #id == 36
		and string.sub(id, 9, 9) == "-"
		and string.sub(id, 14, 14) == "-"
		and string.sub(id, 19, 19) == "-"
		and string.sub(id, 24, 24) == "-"
		and #string.gsub(id, "%-", "") == 32
		and string.match(string.gsub(id, "%-", ""), "^%x+$") ~= nil
end

local function failure(message: string, conflictId: string?): Result
	return { ok = false, message = message, conflictId = conflictId }
end

local function displayName(raw: any, id: string): string
	if
		type(raw) == "table"
		and raw.nameEncoding == "utf8"
		and type(raw.name) == "string"
		and #raw.name <= Names.maximumBytes
		and utf8.len(raw.name)
	then
		return raw.name
	end

	return "Preset " .. string.sub(id, 1, 8)
end

local function record(id: string, wire: string): Record
	local raw, decodeError = Safe.decode(wire, Store.maximumRecordBytes)
	local name = displayName(raw, id)
	local value: Record = {
		id = id,
		name = name,
		key = if type(raw) == "table" and raw.nameEncoding == "utf8" then Names.key(name) else nil,
		wire = wire,
		readonly = true,
		problem = decodeError,
	}

	if not raw then
		return value
	end

	if
		not Safe.fields(raw, {
			version = true,
			id = true,
			name = true,
			nameEncoding = true,
			comparison = true,
			revision = true,
			saved = true,
			emitter = true,
			group = true,
		})
		or (raw.version ~= 1 and raw.version ~= 2)
		or ((raw.version == 2) ~= (raw.group ~= nil))
		or raw.id ~= id
		or raw.nameEncoding ~= "utf8"
		or raw.comparison ~= comparison
		or type(raw.name) ~= "string"
		or #raw.name > Names.maximumBytes
		or not utf8.len(raw.name)
		or type(raw.revision) ~= "number"
		or raw.revision % 1 ~= 0
		or raw.revision < 1
		or raw.revision >= math.huge
		or type(raw.saved) ~= "number"
		or raw.saved ~= raw.saved
		or math.abs(raw.saved) == math.huge
	then
		value.problem = "Saved by a newer or unsupported plugin version. Original preserved."
		return value
	end

	local accepted, key, nameError = Names.validate(raw.name)
	if not accepted or accepted ~= raw.name then
		value.problem = nameError or "Unsupported preset name"
		return value
	end

	local emitter, problem = Snapshot.validate(raw.emitter)
	if not emitter then
		value.problem = problem
		return value
	end

	if raw.group ~= nil then
		local group, invalid = Group.validate(raw.group)
		if not group then
			value.problem = invalid
			return value
		end
	end

	value.key, value.readonly, value.problem, value.payload = key, false, nil, raw :: Payload
	return value
end

local function freeze(value: any)
	if type(value) ~= "table" or table.isfrozen(value) then
		return
	end

	for _, child in value do
		freeze(child)
	end

	table.freeze(value)
end

function Store.new(plugin: Plugin, writer: ((string, any, Guard) -> ())?): Store
	return setmetatable({
		plugin = plugin,
		busy = false,
		closed = false,
		memoryCurrent = nil,
		cache = {},
		last = nil,
		write = writer,
	}, Store)
end

local function copyWire(raw: any): any
	if type(raw) ~= "table" or type(raw.records) ~= "table" then
		return Read.copy(raw)
	end

	for field, value in raw do
		if field ~= "records" and (type(value) == "table" or (field ~= "version" and field ~= "current")) then
			return Read.copy(raw)
		end
	end

	for _, wire in raw.records do
		if type(wire) ~= "string" then
			return Read.copy(raw)
		end
	end

	local result = table.clone(raw)
	result.records = table.clone(raw.records)
	return result
end

local function view(self: Store, raw: any): (View?, string?)
	if
		type(raw) ~= "table"
		or type(raw.records) ~= "table"
		or type(raw.version) ~= "number"
		or (raw.current ~= "classic" and not guid(raw.current))
	then
		return nil, "Effect preset library is damaged; original preserved."
	end

	local last = self.last
	if last and Read.equal(last.raw, raw) then
		local current = self.memoryCurrent or raw.current
		if current ~= "classic" and not last.records[current] then
			current = "classic"
		end

		if current == last.current then
			return last, nil
		end

		local result = table.clone(last)
		result.current = current
		return table.freeze(result), nil
	end

	local records: { [string]: Record } = {}
	local listing: { Record } = {}
	local readonly = raw.version ~= 1
	local problem = if readonly then "Newer effect preset library is read-only; original preserved." else nil
	local retained: { [string]: Record } = {}

	for id, wire in raw.records do
		if not guid(id) or type(wire) ~= "string" then
			return nil, "Unsupported preset index; original preserved."
		end

		local item = self.cache[id]
		if not item or item.wire ~= wire then
			item = record(id, wire)
			freeze(item)
		end

		retained[id], records[id] = item, item
		table.insert(listing, item)
	end

	table.sort(listing, Names.less)
	self.cache = retained
	local current = self.memoryCurrent or raw.current
	if current ~= "classic" and not records[current] then
		current = "classic"
	end

	freeze(raw)

	return table.freeze({
		raw = raw,
		records = table.freeze(records),
		list = table.freeze(listing),
		count = #listing,
		current = current,
		readonly = readonly,
		problem = problem,
	}),
		nil
end

function Store.read(self: Store): (View?, string?)
	if self.closed then
		return nil, "Effect preset library is closed."
	end

	local available, raw = Read.get(self.plugin, Store.key, nil, copyWire)

	if self.closed then
		return nil, "Effect preset library is closed."
	end

	if not available then
		return nil, "Effect presets are temporarily unavailable; try again."
	end

	if raw == nil then
		raw = { version = 1, records = {}, current = "classic" }
	end

	local result, problem = view(self, raw)
	if result then
		self.last = result
	end

	return result, problem
end

local function encode(payload: Payload): (string?, string?)
	return Safe.encode(payload, Store.maximumRecordBytes)
end

local function writable(self: Store): (View?, string?)
	local current, problem = self:read()
	if not current then
		return nil, problem
	end

	if current.readonly then
		return nil, current.problem
	end

	return current, nil
end

local function collision(current: View, key: string, except: string?): (string?, boolean)
	local match: string? = nil

	for id, item in current.records do
		if id ~= except and item.key == key then
			if match then
				return nil, true
			end

			match = id
		end
	end

	return match, false
end

function Store.confirmName(current: View, key: string, id: string): string?
	local match, ambiguous = collision(current, key)
	if ambiguous then
		return "Several saved presets match this name. Rename a matching preset before replacing it."
	elseif match ~= id then
		return "The replacement name changed. Save it again."
	end

	return nil
end

local function write(self: Store, before: any, desired: any, guard: Guard): (boolean, string?)
	local available, fresh = Read.get(self.plugin, Store.key, nil, copyWire)
	if not available then
		return false, "Effect presets are temporarily unavailable; no confirmed write."
	end

	if fresh == nil then
		fresh = { version = 1, records = {}, current = "classic" }
	end

	if not Read.equal(before, fresh) then
		return false, "Effect presets changed in another Studio window; try again."
	end

	if self.closed or (guard and not guard()) then
		return false, "Preset operation context changed."
	end

	if Read.equal(before, desired) then
		return true, nil
	end

	local written = pcall(function()
		if self.write then
			self.write(Store.key, desired, guard)
		else
			self.plugin:SetSetting(Store.key, desired)
		end
	end)

	local observed, actual = Read.get(self.plugin, Store.key, nil, copyWire)
	if written and observed and Read.equal(actual, desired) and not self.closed then
		self.last = view(self, actual)
		return true, nil
	end

	return false, "Effect preset save is unconfirmed; retry when settings are available."
end

local function run(self: Store, work: () -> Result): Result
	if self.closed then
		return failure("Effect preset library is closed.")
	end

	if self.busy then
		return failure("Effect preset library is saving; try again.")
	end

	self.busy = true
	local ok, result = pcall(work)
	self.busy = false

	return if ok then result else failure("Could not update effect presets: " .. ErrorText.clean(result))
end

function Store.add(
	self: Store,
	name: string,
	snapshot: Snapshot.Data,
	guard: Guard,
	group: Group.Data?
): Result
	return run(self, function()
		local accepted, key, problem = Names.validate(name)
		if not accepted or not key then
			return failure(problem or "Invalid preset name")
		end

		local valid, invalid = Snapshot.validate(snapshot)
		if not valid then
			return failure(invalid or "Unsupported emitter snapshot")
		end

		local current, unavailable = writable(self)
		if not current then
			return failure(unavailable or "Effect presets unavailable")
		end

		local conflict, ambiguous = collision(current, key)
		if ambiguous then
			return failure(
				"Several saved presets match this name. Rename a matching preset before replacing it."
			)
		end

		if conflict then
			return failure("A preset named " .. accepted .. " already exists.", conflict)
		end

		if current.count >= Store.limit then
			return failure("Preset limit reached (100). Delete a preset to save a new one.")
		end

		local id = Http:GenerateGUID(false)

		for _ = 1, 2 do
			if current.records[id] then
				id = Http:GenerateGUID(false)
			end
		end

		if current.records[id] then
			return failure("Could not allocate a unique preset ID; try again.")
		end

		local payload: Payload = {
			version = if group then 2 else 1,
			id = id,
			name = accepted,
			nameEncoding = "utf8",
			comparison = comparison,
			revision = 1,
			saved = os.time(),
			emitter = Read.copy(valid),
			group = if group then Read.copy(group) else nil,
		}
		local wire, failed = encode(payload)

		if not wire then
			return failure(failed or "Could not encode preset")
		end

		local desired = copyWire(current.raw)
		desired.records[id], desired.current = wire, id
		local ok, errorText = write(self, current.raw, desired, guard)
		if ok then
			self.memoryCurrent = id
		end

		return { ok = ok, id = if ok then id else nil, wire = if ok then wire else nil, message = errorText }
	end)
end

function Store.rename(self: Store, id: string, name: string, expectedWire: string, guard: Guard): Result
	return run(self, function()
		if id == "classic" then
			return failure("Classic cannot be renamed.")
		end

		local accepted, key, problem = Names.validate(name)
		if not accepted or not key then
			return failure(problem or "Invalid preset name")
		end

		local current, unavailable = writable(self)
		if not current then
			return failure(unavailable or "Effect presets unavailable")
		end

		local item = current.records[id]
		if not item or item.wire ~= expectedWire then
			return failure("Preset changed; reopen it and try again.")
		end

		if item.readonly or not item.payload then
			return failure(item.problem or "Preset is read-only.")
		end

		if accepted == item.name then
			return { ok = true, id = id, wire = item.wire }
		end

		local previousPeers: { [string]: string } = {}

		for otherId, peer in current.records do
			if otherId ~= id and peer.key == item.key then
				previousPeers[otherId] = peer.wire

				if peer.name == accepted then
					return failure("A preset named " .. accepted .. " already exists.", otherId)
				end
			end
		end

		if key ~= item.key then
			local conflict, ambiguous = collision(current, key, id)
			if ambiguous then
				return failure("Several saved presets match this name. Choose a different name.")
			elseif conflict then
				return failure("A preset named " .. accepted .. " already exists.", conflict)
			end
		end

		local payload = Read.copy(item.payload)
		payload.name, payload.revision = accepted, payload.revision + 1
		local wire, failed = encode(payload)
		if not wire then
			return failure(failed or "Could not encode preset")
		end

		local desired = copyWire(current.raw)
		desired.records[id] = wire
		local ok, errorText = write(self, current.raw, desired, guard)

		return {
			ok = ok,
			id = if ok then id else nil,
			wire = if ok then wire else nil,
			message = errorText,
			renamePeers = if ok and next(previousPeers) then previousPeers else nil,
		}
	end)
end

function Store.restoreRename(
	self: Store,
	id: string,
	expectedWire: string,
	restoredWire: string,
	guard: Guard,
	previousPeers: { [string]: string }?
): Result
	return run(self, function()
		local current, unavailable = writable(self)
		if not current then
			return failure(unavailable or "Effect presets unavailable")
		end

		local item = current.records[id]
		if not item or item.wire ~= expectedWire then
			return failure("Preset changed; reopen it and try again.")
		end

		local restored = record(id, restoredWire)
		if restored.readonly or not restored.key then
			return failure("The previous preset name is unavailable.")
		end

		for otherId, peer in current.records do
			if
				otherId ~= id
				and peer.key == restored.key
				and (not previousPeers or previousPeers[otherId] ~= peer.wire)
			then
				return failure("The previous preset name is unavailable.")
			end
		end

		local desired = copyWire(current.raw)
		desired.records[id] = restoredWire
		local ok, message = write(self, current.raw, desired, guard)

		return { ok = ok, message = message }
	end)
end

function Store.replace(
	self: Store,
	id: string,
	snapshot: Snapshot.Data,
	expectedWire: string,
	guard: Guard,
	group: Group.Data?,
	confirmedNameKey: string?
): Result
	return run(self, function()
		if id == "classic" then
			return failure("Classic cannot be replaced.")
		end

		local valid, invalid = Snapshot.validate(snapshot)
		if not valid then
			return failure(invalid or "Unsupported emitter snapshot")
		end

		local current, unavailable = writable(self)
		if not current then
			return failure(unavailable or "Effect presets unavailable")
		end

		local item = current.records[id]
		if not item or item.wire ~= expectedWire then
			return failure("Preset changed; reopen it and try again.")
		end

		if confirmedNameKey then
			local problem = Store.confirmName(current, confirmedNameKey, id)
			if problem then
				return failure(problem)
			end
		end

		if item.readonly or not item.payload then
			return failure(item.problem or "Preset is read-only.")
		end

		local payload = Read.copy(item.payload)
		payload.emitter, payload.revision, payload.saved = Read.copy(valid), payload.revision + 1, os.time()
		payload.version, payload.group = if group then 2 else 1, if group then Read.copy(group) else nil
		local wire, failed = encode(payload)
		if not wire then
			return failure(failed or "Could not encode preset")
		end

		local desired = copyWire(current.raw)
		desired.records[id], desired.current = wire, id
		local ok, errorText = write(self, current.raw, desired, guard)
		if ok then
			self.memoryCurrent = id
		end

		return { ok = ok, id = if ok then id else nil, wire = if ok then wire else nil, message = errorText }
	end)
end

function Store.delete(self: Store, id: string, expectedWire: string, guard: Guard): Result
	return run(self, function()
		if id == "classic" then
			return failure("Classic cannot be deleted.")
		end

		local current, problem = writable(self)
		if not current then
			return failure(problem or "Effect presets unavailable")
		end

		local item = current.records[id]
		if not item or item.wire ~= expectedWire then
			return failure("Preset changed; reopen it and try again.")
		end

		if item.readonly then
			return failure(item.problem or "Preset is read-only.")
		end

		local desired = copyWire(current.raw)
		desired.records[id] = nil

		if desired.current == id then
			desired.current = "classic"
		end

		local ok, errorText = write(self, current.raw, desired, guard)
		if ok and self.memoryCurrent == id then
			self.memoryCurrent = "classic"
		end

		return { ok = ok, id = if ok then id else nil, message = errorText }
	end)
end

-- Creation has already succeeded when this is called. A personal settings
-- failure keeps the current choice in memory and never rolls back the scene.
function Store.select(self: Store, id: string): Result
	return run(self, function()
		local current, problem = self:read()

		if self.closed then
			return failure("Effect preset library is closed.")
		end

		if not current then
			self.memoryCurrent = id
			return failure(problem or "Current preset choice was not saved.")
		end

		local item = current.records[id]
		if id ~= "classic" and (not item or item.readonly) then
			return failure("Preset is unavailable or read-only.")
		end

		self.memoryCurrent = id

		if current.readonly then
			return failure(current.problem or "Current preset choice was not saved.")
		end

		if current.raw.current == id then
			return { ok = true, id = id }
		end

		local desired = copyWire(current.raw)
		desired.current = id
		local ok, errorText = write(self, current.raw, desired, nil)

		return { ok = ok, id = id, message = errorText }
	end)
end

function Store.close(self: Store)
	self.closed, self.last, self.memoryCurrent = true, nil, nil
	table.clear(self.cache)
end

return Store
