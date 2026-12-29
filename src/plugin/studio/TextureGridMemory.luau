--!strict
local Flipbook = require(script.Parent.FlipbookProperties)
local Settings = require(script.Parent.SettingsRead)
local TextureId = require(script.Parent.TextureId)

local Memory = {}
local keyPrefix = "PFX_TextureGrid_v1_Place_"
local localKey = "PFX_TextureGrid_v1_Local"
local capacity = 16
local layouts = Enum.ParticleFlipbookLayout
local layoutByName: { [string]: Enum.ParticleFlipbookLayout } = {
	None = layouts.None,
	Grid2x2 = layouts.Grid2x2,
	Grid4x4 = layouts.Grid4x4,
	Grid8x8 = layouts.Grid8x8,
	Custom = layouts.Custom,
}

type Entry = { id: string, layout: string, columns: number, rows: number }

export type Store = {
	read: (TextureId.TextureRef) -> Flipbook.Patch?,
	write: (TextureId.TextureRef, Flipbook.State) -> (),
}

local function axis(n: any): boolean
	return type(n) == "number" and n % 1 == 0 and n >= 1 and n <= Flipbook.maximumAxis
end

local function decode(raw: any): { Entry }?
	if raw == nil then
		return {}
	end

	if type(raw) ~= "table" or raw.version ~= 1 or type(raw.entries) ~= "table" then
		return nil
	end

	local entries: { Entry } = {}
	for _, entry in ipairs(raw.entries) do
		if
			type(entry) == "table"
			and type(entry.id) == "string"
			and TextureId.parse(entry.id)
			and layoutByName[entry.layout]
			and axis(entry.columns)
			and axis(entry.rows)
		then
			table.insert(
				entries,
				{ id = entry.id, layout = entry.layout, columns = entry.columns, rows = entry.rows }
			)
		end
	end

	return entries
end

local function put(previous: { Entry }, entry: Entry): { Entry }
	local nextEntries = { entry }

	for _, prior in previous do
		if prior.id ~= entry.id and #nextEntries < capacity then
			table.insert(nextEntries, prior)
		end
	end

	return nextEntries
end

function Memory.new(pluginInstance: Plugin, placeId: number?): Store
	local pending: { [string]: { Entry } } = {}
	local flushing: { [string]: boolean } = {}

	local function place(): number
		return placeId or game.PlaceId
	end

	local function key(id: number, ref: TextureId.TextureRef): string
		local base = if id > 0 then keyPrefix .. string.format("%.0f", id) else localKey

		-- The older Grid reader rejects the entire bucket if any ID is not numeric.
		return if type(ref) == "string" then base .. "_BuiltIn" else base
	end

	local function flush(setting: string)
		if flushing[setting] then
			return
		end

		flushing[setting] = true
		task.defer(function()
			local available, raw = Settings.get(pluginInstance, setting)
			local previous = if available then decode(raw) else nil
			local edits = pending[setting]
			if
				previous
				and edits
				and (raw == nil or Settings.equal(raw, { version = 1, entries = previous }))
			then
				local entries = previous

				for index = #edits, 1, -1 do
					entries = put(entries, edits[index])
				end

				local value = { version = 1, entries = entries }
				local written = pcall(pluginInstance.SetSetting, pluginInstance, setting, value)
				local readable, saved = Settings.get(pluginInstance, setting, true)
				if written and readable and Settings.equal(saved, value) and pending[setting] == edits then
					pending[setting] = nil
				end
			end

			flushing[setting] = nil

			if pending[setting] and pending[setting] ~= edits then
				flush(setting)
			end
		end)
	end

	local function find(entries: { Entry }?, image: string): Flipbook.Patch?
		if not entries then
			return nil
		end

		for _, entry in entries do
			if entry.id == image then
				return {
					layout = layoutByName[entry.layout],
					columns = entry.columns,
					rows = entry.rows,
				}
			end
		end

		return nil
	end

	return {
		read = function(id)
			local currentPlace = place()
			local setting, image = key(currentPlace, id), TextureId.storageKey(id)
			local staged = find(pending[setting], image)
			if staged then
				return staged
			end

			local available, raw = Settings.get(pluginInstance, setting, true)
			return if available and place() == currentPlace then find(decode(raw), image) else nil
		end,

		write = function(id, state)
			local entry = {
				id = TextureId.storageKey(id),
				layout = state.FlipbookLayout.Name,
				columns = state.FlipbookSizeX,
				rows = state.FlipbookSizeY,
			}

			local setting = key(place(), id)
			pending[setting] = put(pending[setting] or {}, entry)
			flush(setting)
		end,
	}
end

return Memory
