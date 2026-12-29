--!strict
-- Writes one record and checks that it was saved.
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Read = require(script.Parent.Parent.SettingsRead)
local Layout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local ShortcutNames = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)
local Migrating = require(script.Parent.Migrating)
local Merging = require(script.Parent.Merging)

local Writing = {}

function Writing.ready(self: Contract.Store): (boolean, string?)
	if not self:canSave() then
		return false, Helpers.startupMessage
	end

	if self.busy then
		return false, "Settings are busy; try again."
	end

	if self.pending then
		self.nextAt = 0
		self:tick()

		if not self:confirm() then
			return false, "Finish the pending settings save and try again."
		end
	end

	return true, nil
end

function Writing.rawRecord(self: Contract.Store, model: Preferences.Settings): (any, string?)
	local available, raw = Read.get(self.pluginInstance, Helpers.key)
	local fallback = raw == nil

	if not available or self.closed then
		return nil, "Settings are temporarily unavailable; try again."
	end

	if raw == nil then
		local legacy, confirmed = Migrating.read(self.pluginInstance)
		if not confirmed then
			return nil, "Settings are temporarily unavailable; try again."
		end

		raw = legacy or Migrating.pack(model)

		if not legacy then
			-- A cold fallback has no persisted Quick Favorites baseline yet.
			raw.quickMenu = nil
		end
	end

	if type(raw) ~= "table" then
		return nil, "Settings are damaged; original preserved."
	end

	if Migrating.newer(raw) then
		return nil, "Newer settings version is read-only; original preserved."
	end

	if raw.behaviorVersion ~= Preferences.version or fallback then
		local result = Read.copy(raw)
		local packed = Migrating.pack(Preferences.load(Migrating.migrate(raw), model.tolerance))
		for key, value in packed do
			result[key] = if key == "shortcuts"
				then Migrating.migratedShortcuts(raw.shortcuts, value)
				else value
		end

		-- Other transactions preserve the raw gesture/rail/menu baseline.
		for _, field in { "mouse", "mouseFormat", "railOrder", "railHidden", "quickMenu", "colorRamp" } do
			result[field] = Read.copy(raw[field])
		end

		if packed.colorPresetPlacement ~= nil then
			result[Layout.placementEncodingField] = packed[Layout.placementEncodingField]
		end

		if packed.colorCategoryNames ~= nil then
			result[Layout.namesEncodingField] = packed[Layout.namesEncodingField]
		end

		result.fitModes, result.tolerances, result.autoHide, result.compactEmpty = nil, nil, nil, nil
		raw = result
	end

	raw = Read.copy(raw)
	Migrating.retireRemoved(raw)
	return raw, nil
end

function Writing.writeChecked(
	self: Contract.Store,
	model: Preferences.Settings,
	before: any,
	raw: any,
	intent: any
): (boolean, string?)
	Migrating.retiredShortcuts(intent, true)
	Merging.migrateLightPayload(intent)
	local written = true

	if not Read.equal(raw, intent) then
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Helpers.key, intent)
	end

	local observed, actual = Read.get(self.pluginInstance, Helpers.key)
	local confirmed = written and observed and Read.equal(actual, intent) and not self.closed

	if observed and type(actual) == "table" and not Migrating.newer(actual) and not self.closed then
		Merging.rebaseLive(self, model, before, actual)
	elseif not self.closed then
		self.rebase = { model = model, before = before }
	end

	self.busy = false
	return confirmed,
		if confirmed then nil else "Settings save is unconfirmed; retry when settings are available"
end

function Writing.patchOwnedField(
	self: Contract.Store,
	model: Preferences.Settings,
	field: string,
	expected: any,
	desired: any,
	guard: (() -> boolean)?
): (boolean, string?)
	local allowed, problem = Writing.ready(self)
	if not allowed then
		return false, problem
	end

	self.busy = true
	local raw, failed = Writing.rawRecord(self, model)
	if not raw or self.closed then
		self.busy = false
		return false, failed
	end

	local baseline = raw[field]
	if not Read.equal(baseline, expected) then
		model.quickMenu = Read.copy(raw[field])
		self.busy = false
		return false, "Favorites changed in another Studio window. Reopen and try again."
	end

	if guard and not guard() then
		self.busy = false
		return false, "Settings context changed"
	end

	Merging.repairRebase(self, raw)
	local before, intent = Read.copy(model), Read.copy(raw)
	intent[field] = Read.copy(desired)

	return Writing.writeChecked(self, model, before, raw, intent)
end

function Writing.validateBindings(kind: string, values: { [string]: string }): (boolean, string?)
	if kind == "shortcuts" then
		return ShortcutNames.validate(values)
	end

	return MouseGestures.validate(values)
end

return Writing
