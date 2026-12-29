--!strict
-- Saves the place of windows, rows and favorites.
local RailLayout = require(script.Parent.Parent.Parent.editor.RailLayout)
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Read = require(script.Parent.Parent.SettingsRead)
local Layout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local QuickCodec = require(script.Parent.Parent.Parent.editor.QuickFavoriteCodec)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)
local Migrating = require(script.Parent.Migrating)
local Writing = require(script.Parent.Writing)
local Merging = require(script.Parent.Merging)

local Places = {}

function Places.patchLayout(
	self: Contract.Store,
	model: Preferences.Settings,
	before: Layout.Layout,
	after: Layout.Layout
): (boolean, string?)
	local allowed, problem = Writing.ready(self)
	if not allowed then
		return false, problem
	end

	local expected, desired = Layout.checkedState(before), Layout.checkedState(after, before)
	if not expected or not desired then
		return false, "Preset layout is invalid; original preserved."
	end

	self.busy = true
	local raw, failed = Writing.rawRecord(self, model)
	if not raw or self.closed then
		self.busy = false
		return false, failed
	end

	local fresh = Layout.fromPreferences(raw)
	if not fresh then
		self.busy = false
		return false, "Preset layout contains unsupported data; original preserved."
	end

	if not Read.equal(fresh, expected) then
		Layout.install(model, fresh)
		self.busy = false
		return false, "Preset layout changed during the gesture; try again."
	end

	local intent = Read.copy(raw)

	for slot, field in Layout.fields do
		intent[field] = Read.copy((desired :: any)[slot])
	end

	intent.colorPresetPlacement, intent[Layout.placementEncodingField] =
		Layout.encodePlacement(desired.placement or {})

	intent.colorCategoryNames, intent[Layout.namesEncodingField] =
		Layout.encodeNames(desired.categoryNames or {})

	local written = true

	if not Read.equal(raw, intent) then
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Helpers.key, intent)
	end

	local observed, actual = Read.get(self.pluginInstance, Helpers.key)
	local confirmed = written and observed and Read.equal(actual, intent) and not self.closed

	if observed and type(actual) == "table" and not Migrating.newer(actual) and not self.closed then
		local current = Layout.fromPreferences(actual)
		if current then
			Layout.install(model, current)
		end
	end

	self.busy = false
	return confirmed, if confirmed then nil else "Preset layout save is unconfirmed; try again."
end

function Places.patchSavedColors(
	self: Contract.Store,
	model: Preferences.Settings,
	edit: ({ string }) -> boolean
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

	Merging.repairRebase(self, raw)
	local before = Read.copy(model)
	local slots = Preferences.load(raw, model.tolerance).savedColors
	local edited, accepted = pcall(edit, slots)
	if not edited or accepted ~= true or self.closed then
		self.busy = false
		return false, "Saved colors changed during the drag; try again."
	end

	local intent = Read.copy(raw)
	intent.savedColors = if type(raw.savedColors) == "table" then Read.copy(raw.savedColors) else {}

	for index = 1, 5 do
		intent.savedColors[index] = slots[index]
	end

	local written = true

	if not Read.equal(raw, intent) then
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Helpers.key, intent)
	end

	local observed, actual = Read.get(self.pluginInstance, Helpers.key)
	local confirmed = written and observed and Read.equal(actual, intent) and not self.closed

	if observed and type(actual) == "table" and not Migrating.newer(actual) and not self.closed then
		Merging.rebaseLive(self, model, before, actual)
	elseif not self.closed then
		-- A possible palette write must not leave a stale whole-model retry.
		self.rebase = { model = model, before = before }
	end

	self.busy = false
	return confirmed, if confirmed then nil else "Saved colors save is unconfirmed; try saving again."
end

function Places.patchHidden(
	self: Contract.Store,
	model: Preferences.Settings,
	id: string,
	hidden: boolean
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

	Merging.repairRebase(self, raw)
	local before = Read.copy(model)
	local ids = Layout.checked(raw.hiddenColorPresets)
	if not ids then
		self.busy = false
		return false, "Preset visibility is damaged; original preserved."
	end

	Merging.membership(ids, id, hidden)

	if #ids > 256 then
		self.busy = false
		return false, "Preset visibility is full; original preserved."
	end

	local desired = Read.copy(raw)
	desired.hiddenColorPresets = ids
	local written = true

	if not Read.equal(raw, desired) then
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Helpers.key, desired)
	end

	local observed, actual = Read.get(self.pluginInstance, Helpers.key)
	local confirmed = written and observed and Read.equal(actual, desired) and not self.closed

	if observed and type(actual) == "table" and not Migrating.newer(actual) and not self.closed then
		Merging.rebaseLive(self, model, before, actual)
	elseif not self.closed then
		-- A possible write has no full-snapshot retry. Rebase any later save
		-- from a fresh read before it can overwrite the unknown visibility state.
		self.rebase = { model = model, before = before }
	end

	self.busy = false
	return confirmed,
		if confirmed then nil else "Preset visibility save is unconfirmed; retry when settings are available."
end

function Places.patchQuickMenu(
	self: Contract.Store,
	model: Preferences.Settings,
	expected: any,
	desired: any,
	guard: (() -> boolean)?
): (boolean, string?)
	if
		(expected ~= nil and not QuickCodec.valid(expected))
		or (desired ~= nil and not QuickCodec.valid(desired))
	then
		return false, "Unsupported Quick Favorites format"
	end

	return Writing.patchOwnedField(self, model, "quickMenu", expected, desired, guard)
end

function Places.patchRail(
	self: Contract.Store,
	model: Preferences.Settings,
	expected: RailLayout.State,
	desired: RailLayout.State,
	expectedTop: number?,
	desiredTop: number?
): (boolean, string?)
	local nextState = RailLayout.project(desired.order, desired.hidden)
	if not Read.equal(nextState, desired) then
		return false, "Invalid left column."
	end

	local trackTop = expectedTop ~= nil and desiredTop ~= nil
	local nextTop = if trackTop then RailLayout.topCount(desiredTop) else model.railTopCount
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

	local actual = RailLayout.project(raw.railOrder, raw.railHidden)
	local actualTop = RailLayout.topCount(raw.railTopCount)
	if not Read.equal(actual, expected) or (trackTop and actualTop ~= RailLayout.topCount(expectedTop)) then
		model.railOrder, model.railHidden = actual.order, actual.hidden

		if trackTop then
			model.railTopCount = actualTop
		end

		self.busy = false
		return false, "Left column changed in another Studio window. Reopen and try again."
	end

	if Read.equal(actual, nextState) and (not trackTop or actualTop == nextTop) then
		self.busy = false
		return false, nil
	end

	Merging.repairRebase(self, raw)
	local intent = Read.copy(raw)
	intent.railOrder, intent.railHidden = nextState.order, nextState.hidden

	if trackTop then
		intent.railTopCount = nextTop
	end

	return Writing.writeChecked(self, model, Read.copy(model), raw, intent)
end

function Places.patchRailOrder(
	self: Contract.Store,
	model: Preferences.Settings,
	expected: { string },
	desired: { string }
): (boolean, string?)
	local before = RailLayout.project(expected, model.railHidden)
	local after = RailLayout.project(desired, model.railHidden)
	return Places.patchRail(self, model, before, after)
end

function Places.patchCurveLibrary(
	self: Contract.Store,
	model: Preferences.Settings,
	expected: string,
	desired: string,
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

	if (raw.curveLibrary or "") ~= expected then
		model.curveLibrary = if type(raw.curveLibrary) == "string" then raw.curveLibrary else nil
		self.busy = false
		return false, "Curve library changed in another Studio window; reopen and try again"
	end

	if guard and not guard() then
		self.busy = false
		return false, "Curve operation context changed"
	end

	Merging.repairRebase(self, raw)
	local before = Read.copy(model)
	local intent = Read.copy(raw)
	intent.curveLibrary = desired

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
		if confirmed then nil else "Curve library save is unconfirmed; retry when settings are available"
end

return Places
