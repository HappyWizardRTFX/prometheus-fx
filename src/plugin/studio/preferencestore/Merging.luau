--!strict
-- Joins the settings of this window with those that another window has saved.
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Read = require(script.Parent.Parent.SettingsRead)
local Layout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local ShortcutNames = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local LightPalette = require(script.Parent.Parent.Parent.ui.LightPalette)
local Contract = require(script.Parent.Contract)
local Migrating = require(script.Parent.Migrating)

local Merging = {}

local appearanceFields = table.freeze({
	"themeMode",
	"themeTint",
	"accent",
	"accentCustom",
	"lightBrightness",
	"style",
	"gridStyle",
	"envelopeFill",
})

function Merging.membership(ids: { string }, id: string, hidden: boolean)
	local index = table.find(ids, id)
	if hidden and not index then
		table.insert(ids, id)
	elseif not hidden and index then
		table.remove(ids, index)
	end
end

local function rebaseValue(before: any, current: any, fresh: any): any
	if Read.equal(before, current) then
		return Read.copy(fresh)
	end

	if type(before) ~= "table" or type(current) ~= "table" or type(fresh) ~= "table" then
		return Read.copy(current)
	end

	local result = Read.copy(fresh)

	for key, value in current do
		if not Read.equal(before[key], value) then
			result[key] = rebaseValue(before[key], value, fresh[key])
		end
	end

	for key in before do
		if current[key] == nil then
			result[key] = nil
		end
	end

	return result
end

function Merging.installShortcuts(model: Preferences.Settings, values: { [string]: string })
	-- ShortcutController keeps this table; rebasing may not replace its identity.
	(model.shortcuts :: { [string]: string? }).SoloLocal = nil
	(model.shortcuts :: { [string]: string? }).SelectAll = nil

	for name in model.shortcuts do
		if ShortcutNames.commandParts(name) and values[name] == nil then
			model.shortcuts[name] = nil
		end
	end

	for _, name in ShortcutNames.list(values) do
		model.shortcuts[name] = values[name]
	end
end

local function rebaseModel(
	model: Preferences.Settings,
	before: Preferences.Settings,
	raw: any
): Preferences.Settings
	-- Storage uses record arrays; restore property maps before loading/rebasing.
	local fresh = Preferences.load(Migrating.migrate(raw), model.tolerance)
	local current = Read.copy(model)

	for key, value in fresh do
		if key == "shortcuts" then
			Merging.installShortcuts(model, rebaseValue(before.shortcuts, current.shortcuts, value))
		elseif key == "mouse" then
			-- Retained editors and InputAdapter share this map. Palette/preset
			-- transactions rebase unrelated settings as well; preserve its owner.
			local bindings = rebaseValue(before.mouse, current.mouse, value)
			table.clear(model.mouse)

			for id, binding in bindings do
				model.mouse[id] = binding
			end
		-- The open intent belongs to this DockWidget. Settings from another
		-- window may change its startup default without closing this window.
		elseif
			key ~= "panelOpen"
			and key ~= "tolerance"
			and key ~= "quickMenu"
			and key ~= "hiddenColorPresets"
			and key ~= "colorRamp"
		then
			(model :: any)[key] = if key == "colorPresetOrder"
					and not Read.equal(current[key], (before :: any)[key])
				then current[key]
				else rebaseValue((before :: any)[key], current[key], value)
		end
	end

	-- The Quick Favorites writer compares the exact persisted value, including
	-- absence. Do not project the default display model as a saved record.
	model.quickMenu = Read.copy(raw.quickMenu)
	model.colorRamp = rebaseValue(before.colorRamp, current.colorRamp, fresh.colorRamp)
	model.pathCustom = rebaseValue(before.pathCustom, current.pathCustom, fresh.pathCustom)
	local retained: any = model
	retained.keyMenu, retained.pinHighlight = nil, nil
	(model.shortcuts :: { [string]: string? }).SoloLocal = nil
	(model.shortcuts :: { [string]: string? }).SelectAll = nil

	local optionalMouse = model.mouse :: { [string]: string? }
	optionalMouse.restore, optionalMouse.groupOpen = nil, nil
	local hidden = table.clone(fresh.hiddenColorPresets)

	for _, id in before.hiddenColorPresets do
		if not table.find(current.hiddenColorPresets, id) then
			Merging.membership(hidden, id, false)
		end
	end

	for _, id in current.hiddenColorPresets do
		if not table.find(before.hiddenColorPresets, id) then
			Merging.membership(hidden, id, true)
		end
	end

	model.hiddenColorPresets = hidden
	return current
end

function Merging.ownsSaveField(field: string): boolean
	return field ~= "curveLibrary"
		and field ~= "colorRamp"
		and field ~= "quickMenu"
		and field ~= "railOrder"
		and field ~= "railHidden"
		and field ~= "shortcuts"
		and field ~= "mouse"
		and field ~= "mouseFormat"
		and not Layout.owns(field)
end

local function merge(current: any, owned: any): any
	if type(owned) ~= "table" then
		return owned
	end

	local result = if type(current) == "table" then table.clone(current) else {}

	for key, value in owned do
		result[key] = merge(result[key], value)
	end

	return result
end

local function fullRecords(previous: any, desired: any): any
	local byId = {}

	if type(previous) == "table" then
		for _, record in previous do
			if type(record) == "table" and type(record.id) == "string" and byId[record.id] == nil then
				byId[record.id] = record
			end
		end
	end

	local records = {}

	for _, record in desired do
		table.insert(records, merge(byId[record.id], record))
	end

	return records
end

local function applyFull(packed: any, prefs: Preferences.Settings)
	for field, value in Migrating.pack(prefs) do
		if Merging.ownsSaveField(field) then
			packed[field] = if field == "toleranceRecords" or field == "fitModeRecords"
				then fullRecords(packed[field], value)
				else merge(packed[field], value)
		end
	end
end

function Merging.applyRecordEdits(
	previous: any,
	desired: any,
	touched: Contract.Fields,
	valueField: string
): any
	local records, present = {}, {}

	if type(previous) == "table" then
		for _, record in previous do
			local id = if type(record) == "table" then record.id else nil
			if id and touched[id] then
				present[id] = true

				if desired[id] ~= nil then
					table.insert(records, merge(record, { [valueField] = desired[id] }))
				end
			else
				table.insert(records, record)
			end
		end
	end

	local additions = {}

	for id in touched do
		if not present[id] and desired[id] ~= nil then
			table.insert(additions, id)
		end
	end

	table.sort(additions)

	for _, id in additions do
		table.insert(records, { id = id, [valueField] = desired[id] })
	end

	return records
end

function Merging.migrateLightPayload(packed: any)
	if not LightPalette.validStep(packed.lightBrightness) then
		packed.lightBrightness = LightPalette.fromLevel(packed.lightLevel)
	end

	packed.lightLevel = nil
end

function Merging.savePayload(
	raw: any,
	prefs: Preferences.Settings,
	scope: Contract.SaveScope?,
	retireBindings: boolean?
): any
	local packed: any = if type(raw) == "table" then table.clone(raw) else {}
	local migrating = type(raw) == "table" and raw.behaviorVersion ~= Preferences.version
	if migrating then
		local migrated = Preferences.load(Migrating.migrate(raw), prefs.tolerance)
		packed.shortcuts = Migrating.migratedShortcuts(raw.shortcuts, migrated.shortcuts)

		if scope then
			applyFull(packed, migrated)
		end
	end

	if not scope or type(raw) ~= "table" then
		applyFull(packed, prefs)
	else
		for field in scope.fields do
			packed[field] = merge(packed[field], (prefs :: any)[field])
		end

		if next(scope.tolerances) then
			packed.toleranceRecords =
				Merging.applyRecordEdits(packed.toleranceRecords, prefs.tolerances, scope.tolerances, "value")
		end

		if next(scope.fitModes) then
			packed.fitModeRecords =
				Merging.applyRecordEdits(packed.fitModeRecords, prefs.fitModes, scope.fitModes, "mode")
		end
	end

	packed.tolerances, packed.fitModes = nil, nil
	packed.autoHide, packed.compactEmpty = nil, nil
	Merging.migrateLightPayload(packed)
	Migrating.retireRemoved(packed)

	if retireBindings then
		Migrating.retiredShortcuts(packed, true)
	end

	return packed
end

function Merging.rebaseLive(
	self: Contract.Store,
	model: Preferences.Settings,
	before: Preferences.Settings,
	raw: any
)
	local window, pending = self.window, self.pending
	local isWindow = window and window.model == model

	-- A local save may have queued while a checked transaction was awaiting
	-- readback. Keep those edits visible and pending on top of its result.
	local projected = if isWindow
			and window
			and window.scope
			and pending
		then Merging.savePayload(raw, pending, window.scope, self.retireBindings)
		else raw
	local previous = rebaseModel(model, before, projected)

	if isWindow and window then
		window.baseline = rebaseValue(previous, model, window.baseline)
		if window.pendingBaseline then
			window.pendingBaseline = rebaseValue(previous, model, window.pendingBaseline)
		end
	elseif pending then
		rebaseModel(pending, before, raw)
	end

	if self.projected then
		local dirty: Contract.Fields = {}

		for field, value in model :: any do
			if not Read.equal((previous :: any)[field], value) then
				dirty[field] = true
			end
		end

		for field in previous :: any do
			if (model :: any)[field] == nil then
				dirty[field] = true
			end
		end

		if next(dirty) then
			self.projected(dirty)
		end
	end
end

function Merging.repairRebase(self: Contract.Store, raw: any)
	local repair = self.rebase
	if repair then
		if not self.closed then
			Merging.rebaseLive(self, repair.model, repair.before, raw)
		end

		self.rebase = nil
	end
end

-- App saves identify explicit appearance actions. Every unrelated save takes
-- current appearance from the fresh record, rather than replaying a stale panel.
function Merging.retainAppearance(self: Contract.Store, pending: Preferences.Settings, raw: any)
	local intent, model = self.appearanceIntent, self.appearanceModel
	if not intent or type(raw) ~= "table" then
		return
	end

	local fresh = Preferences.load(Migrating.migrate(raw), pending.tolerance)
	local dirty: Contract.Fields = {}
	local pendingFields: any = pending
	local freshFields: any = fresh
	local modelFields: any = model

	for _, field in ipairs(appearanceFields) do
		if not intent[field] and raw[field] ~= nil then
			local prior = pendingFields[field]
			local value = freshFields[field]

			if not self.window then
				pendingFields[field] = Read.copy(value)
			end

			if model and Read.equal(modelFields[field], prior) and not Read.equal(prior, value) then
				modelFields[field] = Read.copy(value)

				if self.window then
					(self.window.baseline :: any)[field] = Read.copy(value)

					if self.window.pendingBaseline then
						(self.window.pendingBaseline :: any)[field] = Read.copy(value)
					end
				end

				dirty[field] = true
			end
		end
	end

	if next(dirty) and self.projected then
		self.projected(dirty)
	end
end

return Merging
