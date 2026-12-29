--!strict
local Http = game:GetService("HttpService")
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Types = require(script.Parent.Parent.Shared.Types)
local Read = require(script.Parent.SettingsRead)
local Identity = require(script.Parent.Parent.editor.GradientIdentity)
local Encoding = game:GetService("EncodingService")
local ProductIdentity = require(script.Parent.Parent.Shared.ProductIdentity)

local Presets = {}
Presets.key = ProductIdentity.gradients.key

export type Preset = { id: string, name: string, points: { Types.ColorPoint } }

-- Settings are untrusted. Keep unrecognized records/fields in the fresh raw
-- snapshot; filtering is for display only, never the basis of a write.
local function valid(record: any): boolean
	if
		type(record) ~= "table"
		or type(record.name) ~= "string"
		or #record.name < 1
		or #record.name > 80
		or type(record.id) ~= "string"
		or #record.id < 1
		or type(record.points) ~= "table"
		or #record.points < 1
		or #record.points > 256
	then
		return false
	end

	local previous = -1

	for index in record.points do
		if type(index) ~= "number" or index % 1 ~= 0 or index < 1 or index > #record.points then
			return false
		end
	end

	for i = 1, #record.points do
		local point = record.points[i]
		if type(point) ~= "table" then
			return false
		end

		for _, name in { "t", "r", "g", "b" } do
			local n = point[name]
			if type(n) ~= "number" or n ~= n or n < 0 or n > 1 then
				return false
			end
		end

		if point.t < previous then
			return false
		end

		previous = point.t
	end

	return true
end

-- The second result is true when a quick read found nothing and must be repeated in full.
local function load(pluginInstance: Plugin, quick: boolean?): (any, boolean)
	local available, raw = Read.get(pluginInstance, Presets.key, quick)

	-- The old library counts only when the current one is known to be absent. Reading it
	-- on a guess showed gradients the user no longer has, or hid the ones they do have.
	if available and raw == nil then
		available, raw = Read.get(pluginInstance, ProductIdentity.gradients.legacy, quick)
	end

	if quick and not available then
		return { version = 1, records = {} }, true
	end

	assert(available, "Gradient library temporarily unavailable; original preserved")

	if raw == nil then
		return { version = 1, records = {} }, false
	end

	assert(type(raw) == "table" and raw.version == 1, "Unknown gradient library version; original preserved")
	assert(type(raw.records) == "table", "Damaged gradient library; original preserved")

	for k in raw.records do
		assert(
			type(k) == "number" and k >= 1 and k <= #raw.records and k % 1 == 0,
			"Damaged gradient record list; original preserved"
		)
	end

	return Http:JSONDecode(Http:JSONEncode(raw)), false
end

local function display(record: any): any
	if type(record) ~= "table" or record.nameEncoding == nil then
		return record
	end

	if record.nameEncoding ~= "base64-utf8-v1" then
		return nil
	end

	local ok, name = pcall(function()
		return buffer.tostring(Encoding:Base64Decode(buffer.fromstring(record.name)))
	end)
	if not ok then
		return nil
	end

	local copy = table.clone(record)
	copy.name = name
	return copy
end

local function setName(record: any, name: string)
	if string.find(name, "\\", 1, true) or string.find(name, '"', 1, true) then
		record.name = buffer.tostring(Encoding:Base64Encode(buffer.fromstring(name)))
		record.nameEncoding = "base64-utf8-v1"
	else
		record.name, record.nameEncoding = name, nil
	end
end

-- A quick read never waits for Studio. When it returns true last, the library is not
-- known yet and the list is empty: read again without `quick` before relying on it.
function Presets.read(pluginInstance: Plugin, quick: boolean?): ({ Preset }, string?, number?, boolean?)
	local ok, raw, unsure = pcall(load, pluginInstance, quick)
	if not ok then
		return {}, ErrorText.clean(raw), nil, false
	end

	local records, seen = {}, {}
	for _, record in raw.records do
		local decoded = display(record)
		if valid(decoded) and not seen[decoded.id] then
			seen[decoded.id] = true
			table.insert(records, decoded :: Preset)
		end
	end

	return records, nil, #raw.records, unsure
end

function Presets.retainedIds(pluginInstance: Plugin): ({ [string]: boolean }?, string?)
	local ok, raw = pcall(load, pluginInstance)
	if not ok then
		return nil, ErrorText.clean(raw)
	end

	local ids = {}

	for _, record in raw.records do
		-- Undisplayable/extended records still own their IDs. A layout cleanup
		-- must never mistake a filtered library read for confirmed deletion.
		if type(record) == "table" and type(record.id) == "string" then
			ids["mine:" .. record.id] = true
		end
	end

	return ids, nil
end

local function mutate(
	pluginInstance: Plugin,
	edit: (any) -> (),
	completed: (any) -> boolean
): (boolean, string?)
	local attemptedWrite = false
	local ok, err = pcall(function()
		for attempt = 1, 3 do
			local data = load(pluginInstance)
			if attempt > 1 and completed(data.records) then
				return ""
			end

			edit(data.records)
			local encoded = Http:JSONEncode(data)
			assert(#encoded <= 262144, "Gradient library exceeds 256 KiB")
			attemptedWrite = true
			pluginInstance:SetSetting(Presets.key, Http:JSONDecode(encoded))
			task.wait(0.015)

			local verified, saved = Read.get(pluginInstance, Presets.key)
			if
				verified
				and type(saved) == "table"
				and saved.version == 1
				and type(saved.records) == "table"
				and completed(saved.records)
			then
				return ""
			end

			if attempt == 3 then
				error("Gradient save is unconfirmed; refresh the library and retry")
			end
		end

		return ""
	end)

	return ok,
		if ok
			then nil
			else if attemptedWrite
				then "Gradient save is unconfirmed; refresh the library before retrying."
				else ErrorText.clean(err)
end

local function matching(records: any, id: string): (any, number)
	local found, count = nil, 0

	for _, record in records do
		if type(record) == "table" and record.id == id then
			found = record
			count += 1
		end
	end

	return found, count
end

local function indexOf(records: any, id: string): number
	local index: number? = nil

	for i, record in records do
		if type(record) == "table" and record.id == id then
			assert(not index, "Ambiguous gradient ID; library preserved")
			index = i
		end
	end

	return assert(index, "Gradient no longer exists; refresh the library")
end

function Presets.add(pluginInstance: Plugin, record: Preset): (boolean, string?)
	return mutate(pluginInstance, function(records)
		assert(valid(record), "Invalid gradient name or colors")
		assert(#records < 48, "At most 48 custom gradients can be saved")

		for _, r in records do
			assert(type(r) ~= "table" or r.id ~= record.id, "Gradient ID already exists")
			local other = display(r)
			assert(
				not valid(other) or not Identity.same(other.points, record.points),
				"This gradient is already saved"
			)
		end

		local copy = Read.copy(record)
		setName(copy, record.name)
		table.insert(records, copy)
	end, function(records)
		local found, count = matching(records, record.id)
		local decoded = display(found)

		return count == 1
			and valid(decoded)
			and decoded.name == record.name
			and Read.equal(decoded.points, record.points)
	end)
end

function Presets.rename(pluginInstance: Plugin, id: string, name: string): (boolean, string?)
	return mutate(pluginInstance, function(records)
		assert(#name >= 1 and #name <= 80, "Use a name of 1 to 80 bytes")
		local record = records[indexOf(records, id)]
		assert(valid(display(record)), "Damaged gradient; original preserved")
		setName(record, name)
	end, function(records)
		local found, count = matching(records, id)
		local decoded = display(found)
		return count == 1 and valid(decoded) and decoded.name == name
	end)
end

function Presets.snapshot(pluginInstance: Plugin, id: string, expected: any?): (any, string?)
	local ok, result = pcall(function()
		local raw = load(pluginInstance)
		local index = indexOf(raw.records, id)
		local decoded = display(raw.records[index])
		assert(valid(decoded), "Damaged gradient; original preserved")

		assert(
			not expected or Read.equal(decoded, expected),
			"Gradient changed during the gesture; original preserved"
		)

		return { record = Read.copy(raw.records[index]), index = index }
	end)

	return if ok then result else nil, if ok then nil else ErrorText.clean(result)
end

function Presets.restore(pluginInstance: Plugin, snapshot: any): (boolean, string?)
	return mutate(pluginInstance, function(records)
		local found, count = matching(records, snapshot.record.id)
		assert(count <= 1, "Ambiguous gradient ID; library preserved")

		if count == 1 then
			assert(Read.equal(found, snapshot.record), "Gradient changed outside Undo; original preserved")
			return
		end

		assert(#records < 64, "Undo needs a free gradient slot; library preserved")
		table.insert(records, math.clamp(snapshot.index, 1, #records + 1), Read.copy(snapshot.record))
	end, function(records)
		local found, count = matching(records, snapshot.record.id)
		return count == 1 and Read.equal(found, snapshot.record)
	end)
end

function Presets.remove(pluginInstance: Plugin, id: string, expected: any?): (boolean, string?)
	return mutate(pluginInstance, function(records)
		if expected then
			local found, count = matching(records, id)
			if count == 0 then
				return
			end

			assert(
				count == 1 and Read.equal(found, expected),
				"Gradient changed outside Undo; original preserved"
			)
		end

		table.remove(records, indexOf(records, id))
	end, function(records)
		local _, count = matching(records, id)
		return count == 0
	end)
end

return Presets
