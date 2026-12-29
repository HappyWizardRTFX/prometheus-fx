--!strict
local Layout = {}

local TextCodec = require(script.Parent.ShelfTextCodec)

Layout.placementEncodingField = "colorPresetPlacementEncoding"
Layout.namesEncodingField = "colorCategoryNamesEncoding"

export type Layout = {
	order: { string },
	hidden: { string },
	placement: { [string]: string }?,
	removed: { string }?,
	categoryOrder: { string }?,
	categoryNames: { [string]: string }?,
}

Layout.tabs = { "fire", "water", "smoke", "magic", "gray", "mine" }
Layout.fields = {
	order = "colorPresetOrder",
	hidden = "hiddenColorPresets",
	placement = "colorPresetPlacement",
	removed = "removedColorPresets",
	categoryOrder = "colorCategoryOrder",
	categoryNames = "colorCategoryNames",
}

export type Port = {
	read: () -> Layout,
	refresh: (() -> (Layout?, string?))?,
	write: (Layout, Layout) -> (boolean, string?),
	record: ((string, () -> boolean, () -> boolean) -> () -> boolean)?,
	getHidden: ((string) -> (boolean?, string?))?,
	setHidden: ((string, boolean) -> (boolean, string?))?,
}

function Layout.checked(raw: any): { string }?
	if raw == nil then
		return {}
	end

	if type(raw) ~= "table" or #raw > 256 then
		return nil
	end

	local seen: { [string]: boolean } = {}

	for key in raw do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #raw then
			return nil
		end
	end

	for i = 1, #raw do
		local id = raw[i]
		if type(id) ~= "string" or #id == 0 or #id > 160 or seen[id] then
			return nil
		end

		seen[id] = true
	end

	return table.clone(raw)
end

function Layout.ids(raw: any): { string }
	local result, seen = {}, {}

	if type(raw) == "table" then
		for i = 1, math.min(#raw, 256) do
			local id = raw[i]
			if type(id) == "string" and #id > 0 and #id <= 160 and not seen[id] then
				seen[id] = true
				table.insert(result, id)
			end
		end
	end

	return result
end

function Layout.prune(raw: any, catalog: { [string]: boolean }): { string }?
	if type(raw) ~= "table" or #raw > 1024 then
		return nil
	end

	for key in raw do
		if type(key) ~= "number" or key % 1 ~= 0 or key < 1 or key > #raw then
			return nil
		end
	end

	local result, seen = {}, {}

	for i = 1, #raw do
		local id = raw[i]
		if type(id) ~= "string" or #id == 0 or #id > 160 or seen[id] then
			return nil
		end

		seen[id] = true

		-- Only our known ID namespaces can be declared obsolete. Preserve
		-- opaque extension IDs rather than guessing that they were deleted.
		if catalog[id] or (string.sub(id, 1, 5) ~= "mine:" and string.sub(id, 1, 8) ~= "builtin:") then
			table.insert(result, id)
		end
	end

	return if #result <= 256 then result else nil
end

function Layout.map(raw: any, valueLimit: number): { [string]: string }?
	if raw == nil then
		return {}
	end

	if type(raw) ~= "table" then
		return nil
	end

	local result, count = {}, 0

	for id, value in raw do
		count += 1
		if
			count > 256
			or type(id) ~= "string"
			or #id == 0
			or #id > 160
			or type(value) ~= "string"
			or #value > valueLimit
			or not utf8.len(value)
		then
			return nil
		end

		result[id] = value
	end

	return result
end

function Layout.categories(raw: any): { string }?
	local result = Layout.checked(raw)
	if not result then
		return nil
	end

	for _, key in Layout.tabs do
		if not table.find(result, key) then
			table.insert(result, key)
		end
	end

	return if #result <= 256 then result else nil
end

function Layout.placement(raw: any, encoding: any): { [string]: string }?
	if encoding == nil then
		return Layout.map(raw, 160)
	end

	if encoding ~= TextCodec.tag or type(raw) ~= "table" then
		return nil
	end

	local decoded, count = {}, 0

	for wire, value in raw do
		count += 1
		if count > 256 or type(wire) ~= "string" or #wire > 216 then
			return nil
		end

		local id = TextCodec.decode(wire)
		if not id or decoded[id] ~= nil then
			return nil
		end

		decoded[id] = value
	end

	return Layout.map(decoded, 160)
end

function Layout.encodePlacement(values: { [string]: string }): ({ [string]: string }, string?)
	local encoded = false

	for id in values do
		encoded = encoded or TextCodec.unsafeKey(id)
	end

	if not encoded then
		return table.clone(values), nil
	end

	local result = {}

	for id, value in values do
		result[TextCodec.encode(id)] = value
	end

	return result, TextCodec.tag
end

function Layout.names(raw: any, encoding: any): { [string]: string }?
	if encoding == nil then
		return Layout.map(raw, 24)
	end

	if encoding ~= TextCodec.tag or type(raw) ~= "table" then
		return nil
	end

	local decoded, count = {}, 0

	for key, wire in raw do
		count += 1
		if count > 256 or type(key) ~= "string" or #key > 216 or type(wire) ~= "string" or #wire > 32 then
			return nil
		end

		local id = TextCodec.decode(key)
		local name = if wire == "" then "" else TextCodec.decode(wire)
		if not id or not name or decoded[id] ~= nil then
			return nil
		end

		decoded[id] = name
	end

	return Layout.map(decoded, 24)
end

function Layout.encodeNames(values: { [string]: string }): ({ [string]: string }, string?)
	local encoded = false

	for id, value in values do
		encoded = encoded or TextCodec.unsafeKey(id) or string.find(value, '["\\%c]') ~= nil
	end

	if not encoded then
		return table.clone(values), nil
	end

	local result = {}

	for id, value in values do
		result[TextCodec.encode(id)] = TextCodec.encode(value)
	end

	return result, TextCodec.tag
end

function Layout.checkedState(raw: any, fallback: Layout?): Layout?
	if type(raw) ~= "table" then
		return nil
	end

	local result: any = {}

	for slot in Layout.fields do
		local value = raw[slot]
		if value == nil and fallback then
			value = (fallback :: any)[slot]
		end

		result[slot] = if slot == "placement"
			then Layout.map(value, 160)
			else if slot == "categoryNames"
				then Layout.map(value, 24)
				else if slot == "categoryOrder" then Layout.categories(value) else Layout.checked(value)

		if result[slot] == nil then
			return nil
		end
	end

	return result
end

function Layout.fromPreferences(raw: any): Layout?
	if type(raw) ~= "table" then
		return nil
	end

	local value: any = {}

	for slot, field in Layout.fields do
		value[slot] = raw[field]
	end

	value.placement = Layout.placement(raw.colorPresetPlacement, raw[Layout.placementEncodingField])
	if not value.placement then
		return nil
	end

	value.categoryNames = Layout.names(raw.colorCategoryNames, raw[Layout.namesEncodingField])
	if not value.categoryNames then
		return nil
	end

	return Layout.checkedState(value)
end

-- Apply only an operation's membership, rank and placement changes. Unrelated
-- ranks, tab preferences and extension IDs come from the current state.
function Layout.delta(
	current: Layout,
	before: Layout,
	after: Layout,
	ranks: { [string]: boolean }?
): (Layout?, string?)
	local desired = Layout.checkedState(current)
	if not desired then
		return nil, "Preset layout is unavailable; original preserved."
	end

	local value: any = desired

	for _, slot in { "hidden", "removed", "order" } do
		local old, new = (before :: any)[slot] or {}, (after :: any)[slot] or {}
		local owned: { [string]: boolean } = {}

		for _, id in old do
			if not table.find(new, id) then
				owned[id] = true
			end
		end

		for _, id in new do
			if not table.find(old, id) then
				owned[id] = true
			end
		end

		if slot == "order" and ranks then
			for id in ranks do
				owned[id] = true
			end

			local function matches(reference: { string }, id: string): boolean
				local actual, expected = table.find(value.order, id), table.find(reference, id)
				if not actual or not expected then
					return actual == expected
				end

				for i, anchor in reference do
					local position = table.find(value.order, anchor)
					if not owned[anchor] and position and (position < actual) ~= (i < expected) then
						return false
					end
				end

				return true
			end

			for id in owned do
				if not matches(old, id) and not matches(new, id) then
					return nil, "Gradient order changed outside Undo; layout preserved."
				end
			end
		end

		local list = value[slot]
		for i = #list, 1, -1 do
			if owned[list[i]] then
				table.remove(list, i)
			end
		end

		for i, id in new do
			if not owned[id] then
				continue
			end

			local insertAt: number? = nil

			for n = i + 1, #new do
				local anchor = table.find(list, new[n])
				if anchor then
					insertAt = anchor
					break
				end
			end

			if not insertAt then
				for n = i - 1, 1, -1 do
					local anchor = table.find(list, new[n])
					if anchor then
						insertAt = anchor + 1
						break
					end
				end
			end

			table.insert(list, insertAt or math.min(i, #list + 1), id)
		end
	end

	local old: { [string]: string } = before.placement or {}
	local new: { [string]: string } = after.placement or {}
	local ids = {}

	for id in old do
		ids[id] = true
	end

	for id in new do
		ids[id] = true
	end

	value.placement = value.placement or {}

	for id in ids do
		if old[id] ~= new[id] then
			if value.placement[id] ~= old[id] and value.placement[id] ~= new[id] then
				return nil, "Gradient moved outside Undo; layout preserved."
			end

			value.placement[id] = new[id]
		end
	end

	return desired, nil
end

function Layout.install(model: any, value: Layout)
	for slot, field in Layout.fields do
		model[field] = table.clone((value :: any)[slot])
	end
end

function Layout.owns(field: string): boolean
	if field == Layout.placementEncodingField or field == Layout.namesEncodingField then
		return true
	end

	for _, name in Layout.fields do
		if name == field then
			return true
		end
	end

	return false
end

function Layout.prunedState(raw: any, catalog: { [string]: boolean }, fallback: Layout?): Layout?
	if type(raw) ~= "table" then
		return nil
	end

	-- Prune obsolete IDs before the 256-entry structural check: up to 1024
	-- deleted Mine/builtin IDs may be cleaned in one write (RA5). Checking the
	-- size first would block every later layout save permanently.
	local source: any = table.clone(raw)

	for _, slot in { "order", "hidden", "removed" } do
		local value = source[slot]
		if value == nil and fallback then
			value = (fallback :: any)[slot]
		end

		if value ~= nil then
			local pruned = Layout.prune(value, catalog)
			if not pruned then
				return nil
			end

			source[slot] = pruned
		end
	end

	local result: any = Layout.checkedState(source, fallback)
	if not result then
		return nil
	end

	for id in result.placement do
		if not catalog[id] and (string.sub(id, 1, 5) == "mine:" or string.sub(id, 1, 8) == "builtin:") then
			result.placement[id] = nil
		end
	end

	return result
end

return Layout
