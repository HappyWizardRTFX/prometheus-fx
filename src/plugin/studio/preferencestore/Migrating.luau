--!strict
-- Reads settings that an older version of PFX has saved.
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Read = require(script.Parent.Parent.SettingsRead)
local Layout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local Identity = require(script.Parent.Parent.Parent.Shared.ProductIdentity)
local ShortcutNames = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Helpers = require(script.Parent.Helpers)

local Migrating = {}

function Migrating.supportedMouse(raw: any): boolean
	return (
		raw.mouseFormat == nil
		or (type(raw.mouseFormat) == "number" and raw.mouseFormat <= MouseGestures.settingsVersion)
	) and (raw.mouse == nil or type(raw.mouse) == "table")
end

function Migrating.retireRemoved(raw: any)
	raw.emitterView, raw.emitterViewSwitch, raw.emitterViewHintSeen = nil, nil, nil
	raw.keyMenu, raw.pinHighlight = nil, nil
	if type(raw.shortcuts) == "table" then
		raw.shortcuts = table.clone(raw.shortcuts)
		raw.shortcuts.SoloLocal = nil
	end

	if Migrating.supportedMouse(raw) and type(raw.mouse) == "table" then
		raw.mouse = table.clone(raw.mouse)
		raw.mouse.restore, raw.mouse.groupOpen = nil, nil
	end
end

function Migrating.retiredShortcuts(raw: any, remove: boolean?): boolean
	if type(raw) ~= "table" or type(raw.shortcuts) ~= "table" then
		return false
	end

	local found = false

	if remove then
		raw.shortcuts = table.clone(raw.shortcuts)
	end

	for key in raw.shortcuts do
		if key == "SelectAll" or ShortcutNames.commandParts(key) then
			found = true

			if remove then
				raw.shortcuts[key] = nil
			end
		end
	end

	return found
end

local function hasRemovedControls(raw: any): boolean
	return raw.keyMenu ~= nil
		or raw.pinHighlight ~= nil
		or (type(raw.shortcuts) == "table" and raw.shortcuts.SoloLocal ~= nil)
		or (
			Migrating.supportedMouse(raw)
			and type(raw.mouse) == "table"
			and (raw.mouse.restore ~= nil or raw.mouse.groupOpen ~= nil)
		)
end

function Migrating.newer(raw: any): boolean
	return type(raw) == "table"
		and type(raw.behaviorVersion) == "number"
		and raw.behaviorVersion > Preferences.version
end

-- Studio sanitizes punctuation in keys. Property IDs belong in record values.
function Migrating.pack(prefs: Preferences.Settings): any
	local result: any = table.clone(prefs)

	if type(prefs.mouse) == "table" then
		result.mouse = table.clone(prefs.mouse)
	end

	if type(prefs.accentCustom) == "table" then
		result.accentCustom = table.clone(prefs.accentCustom)
	end

	if type(prefs.themeTint) == "table" then
		result.themeTint = table.clone(prefs.themeTint)
	end

	result.autoHide, result.compactEmpty = nil, nil
	result.toleranceRecords = {}

	for id, value in prefs.tolerances do
		table.insert(result.toleranceRecords, { id = id, value = value })
	end

	table.sort(result.toleranceRecords, function(a, b)
		return a.id < b.id
	end)

	result.tolerances = nil
	result.fitModeRecords = {}

	for id, mode in prefs.fitModes do
		table.insert(result.fitModeRecords, { id = id, mode = mode })
	end

	table.sort(result.fitModeRecords, function(a, b)
		return a.id < b.id
	end)

	result.fitModes = nil

	if type(prefs.shortcuts) == "table" then
		result.shortcuts = table.clone(prefs.shortcuts)
	end

	if type(prefs.savedColors) == "table" then
		result.savedColors = table.clone(prefs.savedColors)
	end

	for _, field in Layout.fields do
		if type((prefs :: any)[field]) == "table" then
			result[field] = table.clone((prefs :: any)[field])
		end
	end

	if
		type(prefs.colorPresetPlacement) == "table"
		and (prefs :: any)[Layout.placementEncodingField] == nil
	then
		result.colorPresetPlacement, result[Layout.placementEncodingField] =
			Layout.encodePlacement(prefs.colorPresetPlacement)
	end

	if type(prefs.colorCategoryNames) == "table" and (prefs :: any)[Layout.namesEncodingField] == nil then
		result.colorCategoryNames, result[Layout.namesEncodingField] =
			Layout.encodeNames(prefs.colorCategoryNames)
	end

	Migrating.retireRemoved(result)
	return result
end

function Migrating.migratedShortcuts(raw: any, values: { [string]: string }): any
	if raw ~= nil and type(raw) ~= "table" then
		return Read.copy(raw)
	end

	local result = if type(raw) == "table" then Read.copy(raw) else {}
	result.SoloLocal = nil

	for _, name in ShortcutNames.actions do
		if result[name] == nil or type(result[name]) == "string" then
			result[name] = values[name]
		end
	end

	return result
end

-- Compare only fields owned by the current model. This includes every new
-- preference without another manual allow-list and ignores unknown extensions.
local function project(raw: any, model: any): any
	if type(raw) ~= "table" or type(model) ~= "table" then
		return raw
	end

	local result = {}

	for key, expected in model do
		result[key] = project(raw[key], expected)
	end

	return result
end

function Migrating.equal(raw: any, prefs: Preferences.Settings): boolean
	if type(raw) ~= "table" then
		return false
	end

	if raw.lightLevel ~= nil or hasRemovedControls(raw) then
		return false
	end

	local expected, actual = Migrating.pack(prefs), Migrating.pack(raw)

	-- The curve library has its own optimistic patch/readback transaction.
	-- A generic UI preference save never owns this opaque payload.
	expected.curveLibrary, actual.curveLibrary = nil, nil
	expected.quickMenu, actual.quickMenu = nil, nil
	expected.railOrder, actual.railOrder = nil, nil
	expected.railHidden, actual.railHidden = nil, nil

	-- Binding maps belong to checked patch/readback transactions.
	expected.shortcuts, actual.shortcuts = nil, nil
	expected.mouse, actual.mouse = nil, nil
	expected.mouseFormat, actual.mouseFormat = nil, nil

	-- Shelf gestures use their own checked patch/readback transaction. A
	-- general UI save must not replay a stale layout over another window.
	for _, field in Layout.fields do
		expected[field], actual[field] = nil, nil
	end

	expected[Layout.placementEncodingField], actual[Layout.placementEncodingField] = nil, nil
	expected[Layout.namesEncodingField], actual[Layout.namesEncodingField] = nil, nil

	-- Array lengths/IDs also matter for removal; ordering is canonical.
	if
		not Read.equal(actual.toleranceRecords, expected.toleranceRecords)
		or not Read.equal(actual.fitModeRecords, expected.fitModeRecords)
	then
		return false
	end

	return Read.equal(project(actual, expected), expected)
end

function Migrating.migrate(value: any): any
	if type(value) == "table" then
		value = table.clone(value)
		value.tolerances = if type(value.tolerances) == "table" then table.clone(value.tolerances) else {}
		value.fitModes = if type(value.fitModes) == "table" then table.clone(value.fitModes) else {}
		if type(value.fitModeRecords) == "table" then
			for _, record in value.fitModeRecords do
				if type(record) == "table" and type(record.id) == "string" then
					value.fitModes[record.id] = record.mode
				end
			end
		end

		if type(value.toleranceRecords) == "table" then
			for _, record in value.toleranceRecords do
				if type(record) == "table" and type(record.id) == "string" then
					value.tolerances[record.id] = record.value
				end
			end
		end

		for id, n in table.clone(value.tolerances) do
			if type(id) == "string" and string.sub(id, 1, 16) == "ParticleEmitter_" then
				value.tolerances["ParticleEmitter." .. string.sub(id, 17)] = n
			end
		end

		if
			value.toleranceRecords == nil
			and next(value.tolerances) == nil
			and type(value.tolerance) == "number"
		then
			value.tolerances["ParticleEmitter.Size"] = value.tolerance
		end
	end

	if type(value) == "table" and value.tolerances == nil and type(value.tolerance) == "number" then
		value = table.clone(value)

		-- The previous global field belonged to the sole published Size editor.
		value.tolerances = { ["ParticleEmitter.Size"] = value.tolerance }
	end

	return value
end

function Migrating.readRaw(pluginInstance: Plugin): (any, boolean)
	local ok, value = Read.get(pluginInstance, Helpers.key)
	if not ok then
		return nil, false
	end

	if value ~= nil then
		if type(value) ~= "table" then
			return nil, false
		end

		return value, true
	end

	for _, legacy in Identity.preferences.legacy do
		local legacyOk, legacyValue = Read.get(pluginInstance, legacy)
		if not legacyOk then
			return nil, false
		end

		if legacyOk and type(legacyValue) == "table" then
			return legacyValue, true
		end

		if legacyValue ~= nil then
			return nil, false
		end
	end

	return nil, true
end

function Migrating.read(pluginInstance: Plugin): (any, boolean)
	local raw, ok = Migrating.readRaw(pluginInstance)
	return Migrating.migrate(raw), ok
end

return Migrating
