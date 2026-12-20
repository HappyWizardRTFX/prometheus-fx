--!strict
local RailLayout = require(script.Parent.Parent.editor.RailLayout)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Read = require(script.Parent.SettingsRead)
local Layout = require(script.Parent.Parent.editor.PresetLayout)
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local ShortcutNames = require(script.Parent.Parent.editor.ShortcutNames)
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local QuickCodec = require(script.Parent.Parent.editor.QuickFavoriteCodec)
local Store = {}
local LightPalette = require(script.Parent.Parent.ui.LightPalette)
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
local function supportedMouse(raw: any): boolean
	return (
		raw.mouseFormat == nil
		or (type(raw.mouseFormat) == "number" and raw.mouseFormat <= MouseGestures.settingsVersion)
	) and (raw.mouse == nil or type(raw.mouse) == "table")
end
local function retireRemoved(raw: any)
	raw.emitterView, raw.emitterViewSwitch, raw.emitterViewHintSeen = nil, nil, nil
	raw.keyMenu, raw.pinHighlight = nil, nil
	if type(raw.shortcuts) == "table" then
		raw.shortcuts = table.clone(raw.shortcuts)
		raw.shortcuts.SoloLocal = nil
	end
	if supportedMouse(raw) and type(raw.mouse) == "table" then
		raw.mouse = table.clone(raw.mouse)
		raw.mouse.restore, raw.mouse.groupOpen = nil, nil
	end
end
local function retiredShortcuts(raw: any, remove: boolean?): boolean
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
			supportedMouse(raw)
			and type(raw.mouse) == "table"
			and (raw.mouse.restore ~= nil or raw.mouse.groupOpen ~= nil)
		)
end
Store.key = Identity.preferences.key
Store.startupMessage =
	"Settings were unavailable at startup. Reload Prometheus FX before saving settings; saved choices are preserved."
Store.__index = Store
local function newer(raw: any): boolean
	return type(raw) == "table"
		and type(raw.behaviorVersion) == "number"
		and raw.behaviorVersion > Preferences.version
end
type Fields = { [string]: boolean }
type SaveScope = { fields: Fields, tolerances: Fields, fitModes: Fields }
export type SaveReceipt = {
	before: Preferences.Settings,
	after: Preferences.Settings,
	scope: SaveScope,
	observed: boolean?,
	confirmed: boolean?,
}
type Window = {
	model: Preferences.Settings,
	baseline: Preferences.Settings,
	pendingBaseline: Preferences.Settings?,
	scope: SaveScope?,
	receipts: { SaveReceipt },
}
export type Store = typeof(setmetatable(
	{} :: {
		pluginInstance: Plugin,
		loaded: boolean,
		closed: boolean,
		rebase: { model: Preferences.Settings, before: Preferences.Settings }?,
		pending: Preferences.Settings?,
		appearanceIntent: { [string]: boolean }?,
		appearanceModel: Preferences.Settings?,
		window: Window?,
		projected: ((Fields) -> ())?,
		attempts: number,
		retireBindings: boolean?,
		busy: boolean,
		nextAt: number,
		onError: (string) -> (),
	},
	Store
))
-- Studio sanitizes punctuation in keys. Property IDs belong in record values.
function Store.pack(prefs: Preferences.Settings): any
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
	retireRemoved(result)
	return result
end
local function migratedShortcuts(raw: any, values: { [string]: string }): any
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
local function equal(raw: any, prefs: Preferences.Settings): boolean
	if type(raw) ~= "table" then
		return false
	end
	if raw.lightLevel ~= nil or hasRemovedControls(raw) then
		return false
	end
	local expected, actual = Store.pack(prefs), Store.pack(raw)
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
local function migrate(value: any): any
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
local function readRaw(pluginInstance: Plugin): (any, boolean)
	local ok, value = Read.get(pluginInstance, Store.key)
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
function Store.read(pluginInstance: Plugin): (any, boolean)
	local raw, ok = readRaw(pluginInstance)
	return migrate(raw), ok
end
function Store.new(
	pluginInstance: Plugin,
	onError: (string) -> (),
	initialReadSucceeded: boolean?,
	projected: ((Fields) -> ())?,
	model: Preferences.Settings?
): Store
	return setmetatable({
		pluginInstance = pluginInstance,
		loaded = initialReadSucceeded ~= false,
		closed = false,
		rebase = nil,
		pending = nil,
		appearanceIntent = nil,
		appearanceModel = nil,
		window = if model then { model = model, baseline = Read.copy(model), receipts = {} } else nil,
		projected = projected,
		attempts = 0,
		busy = false,
		nextAt = 0,
		onError = onError,
	}, Store)
end
function Store.canSave(self: Store): boolean
	return self.loaded and not self.closed
end
local function membership(ids: { string }, id: string, hidden: boolean)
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
local function installShortcuts(model: Preferences.Settings, values: { [string]: string })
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
	local fresh = Preferences.load(migrate(raw), model.tolerance)
	local current = Read.copy(model)
	for key, value in fresh do
		if key == "shortcuts" then
			installShortcuts(model, rebaseValue(before.shortcuts, current.shortcuts, value))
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
			membership(hidden, id, false)
		end
	end
	for _, id in current.hiddenColorPresets do
		if not table.find(before.hiddenColorPresets, id) then
			membership(hidden, id, true)
		end
	end
	model.hiddenColorPresets = hidden
	return current
end
local function ownsSaveField(field: string): boolean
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
	for field, value in Store.pack(prefs) do
		if ownsSaveField(field) then
			packed[field] = if field == "toleranceRecords" or field == "fitModeRecords"
				then fullRecords(packed[field], value)
				else merge(packed[field], value)
		end
	end
end
local function applyRecordEdits(previous: any, desired: any, touched: Fields, valueField: string): any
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
local function migrateLightPayload(packed: any)
	if not LightPalette.validStep(packed.lightBrightness) then
		packed.lightBrightness = LightPalette.fromLevel(packed.lightLevel)
	end
	packed.lightLevel = nil
end
local function savePayload(
	raw: any,
	prefs: Preferences.Settings,
	scope: SaveScope?,
	retireBindings: boolean?
): any
	local packed: any = if type(raw) == "table" then table.clone(raw) else {}
	local migrating = type(raw) == "table" and raw.behaviorVersion ~= Preferences.version
	if migrating then
		local migrated = Preferences.load(migrate(raw), prefs.tolerance)
		packed.shortcuts = migratedShortcuts(raw.shortcuts, migrated.shortcuts)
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
				applyRecordEdits(packed.toleranceRecords, prefs.tolerances, scope.tolerances, "value")
		end
		if next(scope.fitModes) then
			packed.fitModeRecords =
				applyRecordEdits(packed.fitModeRecords, prefs.fitModes, scope.fitModes, "mode")
		end
	end
	packed.tolerances, packed.fitModes = nil, nil
	packed.autoHide, packed.compactEmpty = nil, nil
	migrateLightPayload(packed)
	retireRemoved(packed)
	if retireBindings then
		retiredShortcuts(packed, true)
	end
	return packed
end
local function rebaseLive(self: Store, model: Preferences.Settings, before: Preferences.Settings, raw: any)
	local window, pending = self.window, self.pending
	local isWindow = window and window.model == model
	-- A local save may have queued while a checked transaction was awaiting
	-- readback. Keep those edits visible and pending on top of its result.
	local projected = if isWindow
			and window
			and window.scope
			and pending
		then savePayload(raw, pending, window.scope, self.retireBindings)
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
		local dirty: Fields = {}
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
local function repairRebase(self: Store, raw: any)
	local repair = self.rebase
	if repair then
		if not self.closed then
			rebaseLive(self, repair.model, repair.before, raw)
		end
		self.rebase = nil
	end
end
-- App saves identify explicit appearance actions. Every unrelated save takes
-- current appearance from the fresh record, rather than replaying a stale panel.
local function retainAppearance(self: Store, pending: Preferences.Settings, raw: any)
	local intent, model = self.appearanceIntent, self.appearanceModel
	if not intent or type(raw) ~= "table" then
		return
	end
	local fresh = Preferences.load(migrate(raw), pending.tolerance)
	local dirty: Fields = {}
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
local function observeFields(fields: Fields, current: any, before: any, after: any, retain: boolean)
	for field in fields do
		if not retain then
			before[field] = Read.copy(current[field])
		end
		current[field] = after[field]
	end
end
local function observeReceipts(self: Store, raw: any, matched: boolean)
	local window = self.window
	if not window or #window.receipts == 0 then
		return
	end
	local current = Preferences.load(migrate(raw), window.model.tolerance)
	for _, receipt in window.receipts do
		-- A later read can confirm an earlier write. Keep the preimage
		-- from the attempt that wrote it, and apply queued actions in order.
		local retain = matched and receipt.observed == true
		local scope, before, after = receipt.scope, receipt.before, receipt.after
		observeFields(scope.fields, current, before, after, retain)
		observeFields(scope.tolerances, current.tolerances, before.tolerances, after.tolerances, retain)
		observeFields(scope.fitModes, current.fitModes, before.fitModes, after.fitModes, retain)
		receipt.observed = true
	end
end
local function clearPending(self: Store, confirmed: boolean?)
	self.pending, self.appearanceModel, self.appearanceIntent = nil, nil, nil
	if self.window then
		self.window.scope = nil
		self.window.pendingBaseline = nil
		for _, receipt in self.window.receipts do
			receipt.confirmed = confirmed == true
		end
		table.clear(self.window.receipts)
	end
end
function Store.tick(self: Store): boolean
	local prefs = self.pending
	if not prefs or self.closed or self.busy or os.clock() < self.nextAt then
		return true
	end
	self.busy = true
	local raw, ok = readRaw(self.pluginInstance)
	if self.pending ~= prefs then
		self.busy = false
		return true
	end
	if ok and newer(raw) then
		clearPending(self)
		if self.window then
			rebaseLive(self, self.window.model, prefs, raw)
		end
		self.busy = false
		self.onError("Newer settings version is read-only; original preserved.")
		return false
	end
	local packed
	local scope = if self.window then self.window.scope else nil
	if ok then
		repairRebase(self, raw)
		retainAppearance(self, prefs, raw)
		packed = savePayload(raw, prefs, scope, self.retireBindings)
		local matched = if scope
			then Read.equal(raw, packed)
			else equal(migrate(raw), prefs) and not (self.retireBindings and retiredShortcuts(raw))
		observeReceipts(self, raw, matched)
		if matched then
			clearPending(self, true)
			self.busy = false
			return true
		end
	end
	if self.attempts >= 4 then
		local window = self.window
		local baseline = if window then window.pendingBaseline else nil
		clearPending(self)
		if window then
			if ok then
				rebaseLive(self, window.model, prefs, raw)
			elseif baseline then
				window.baseline = baseline
			end
		end
		self.busy = false
		self.onError("Settings could not be saved. Close other Studio windows and try again.")
		return false
	end
	self.attempts += 1
	self.nextAt = os.clock() + 0.1 * 2 ^ (self.attempts - 1)
	if ok then
		local written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Store.key, packed)
		if scope and written then
			-- Observe fast successful edits before combining them with later
			-- intent. A missing or mismatched read still uses the retry path.
			local observed, actual = Read.get(self.pluginInstance, Store.key, true)
			if self.pending == prefs and observed and Read.equal(actual, packed) then
				clearPending(self, true)
			end
		end
	end
	self.busy = false
	return true
end
local function captureChanges(touched: Fields, before: any, after: any, allowed: ((string) -> boolean)?)
	for field, value in after do
		if (not allowed or allowed(field)) and not Read.equal(before[field], value) then
			touched[field] = true
		end
	end
	for field in before do
		if (not allowed or allowed(field)) and after[field] == nil then
			touched[field] = true
		end
	end
end
local function ownsWindowField(field: string): boolean
	return ownsSaveField(field)
		and field ~= "savedColors"
		and field ~= "tolerance"
		and field ~= "tolerances"
		and field ~= "fitModes"
		and field ~= "autoHide"
		and field ~= "compactEmpty"
		and field ~= "emitterView"
		and field ~= "emitterViewSwitch"
		and field ~= "emitterViewHintSeen"
end
function Store.save(
	self: Store,
	prefs: Preferences.Settings,
	appearanceIntent: Fields?,
	explicit: boolean?
): (boolean, Preferences.Settings?, Preferences.Settings?, SaveReceipt?)
	-- A fresh storage read cannot make a default-filled App snapshot safe.
	if not self:canSave() then
		self.onError(Store.startupMessage)
		return false, nil, nil, nil
	end
	local copy: Preferences.Settings = Read.copy(prefs)
	local window = self.window
	local before = if window then window.baseline else nil
	local receipt: SaveReceipt? = nil
	if window and before then
		local changed: SaveScope = { fields = {}, tolerances = {}, fitModes = {} }
		captureChanges(changed.fields, before, copy, ownsWindowField)
		captureChanges(changed.tolerances, before.tolerances, copy.tolerances)
		captureChanges(changed.fitModes, before.fitModes, copy.fitModes)
		if appearanceIntent then
			for field in appearanceIntent do
				changed.fields[field] = true
			end
		end
		local scope = window.scope or { fields = {}, tolerances = {}, fitModes = {} }
		for field in changed.fields do
			scope.fields[field] = true
		end
		for id in changed.tolerances do
			scope.tolerances[id] = true
		end
		for id in changed.fitModes do
			scope.fitModes[id] = true
		end
		if explicit then
			local queued: SaveReceipt = { before = Read.copy(before), after = copy, scope = changed }
			table.insert(window.receipts, queued)
			receipt = queued
		end
		window.pendingBaseline = window.pendingBaseline or before
		window.scope, window.baseline = scope, table.clone(copy)
	end
	if appearanceIntent then
		local intent = table.clone(appearanceIntent)
		-- An earlier explicit choice may still await readback or retry.
		if self.pending and self.appearanceIntent then
			for field in self.appearanceIntent do
				intent[field] = true
			end
		end
		self.appearanceIntent, self.appearanceModel = intent, prefs
	else
		self.appearanceIntent, self.appearanceModel = nil, nil
	end
	self.retireBindings = explicit == true or (self.pending ~= nil and self.retireBindings == true)
	self.pending = copy
	self.attempts = 0
	self.nextAt = 0
	local saved = self:tick()
	return saved, before, copy, receipt
end
local function ready(self: Store): (boolean, string?)
	if not self:canSave() then
		return false, Store.startupMessage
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
local function rawRecord(self: Store, model: Preferences.Settings): (any, string?)
	local available, raw = Read.get(self.pluginInstance, Store.key)
	local fallback = raw == nil
	if not available or self.closed then
		return nil, "Settings are temporarily unavailable; try again."
	end
	if raw == nil then
		local legacy, confirmed = Store.read(self.pluginInstance)
		if not confirmed then
			return nil, "Settings are temporarily unavailable; try again."
		end
		raw = legacy or Store.pack(model)
		if not legacy then
			-- A cold fallback has no persisted Quick Favorites baseline yet.
			raw.quickMenu = nil
		end
	end
	if type(raw) ~= "table" then
		return nil, "Settings are damaged; original preserved."
	end
	if newer(raw) then
		return nil, "Newer settings version is read-only; original preserved."
	end
	if raw.behaviorVersion ~= Preferences.version or fallback then
		local result = Read.copy(raw)
		local packed = Store.pack(Preferences.load(migrate(raw), model.tolerance))
		for key, value in packed do
			result[key] = if key == "shortcuts" then migratedShortcuts(raw.shortcuts, value) else value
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
	retireRemoved(raw)
	return raw, nil
end
function Store.readLayout(self: Store, model: Preferences.Settings): (Layout.Layout?, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return nil, problem
	end
	local raw, failed = rawRecord(self, model)
	if not raw then
		return nil, failed
	end
	local value = Layout.fromPreferences(raw)
	if not value then
		return nil, "Preset layout contains unsupported data; original preserved."
	end
	Layout.install(model, value)
	return value, nil
end
function Store.patchLayout(
	self: Store,
	model: Preferences.Settings,
	before: Layout.Layout,
	after: Layout.Layout
): (boolean, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return false, problem
	end
	local expected, desired = Layout.checkedState(before), Layout.checkedState(after, before)
	if not expected or not desired then
		return false, "Preset layout is invalid; original preserved."
	end
	self.busy = true
	local raw, failed = rawRecord(self, model)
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
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Store.key, intent)
	end
	local observed, actual = Read.get(self.pluginInstance, Store.key)
	local confirmed = written and observed and Read.equal(actual, intent) and not self.closed
	if observed and type(actual) == "table" and not newer(actual) and not self.closed then
		local current = Layout.fromPreferences(actual)
		if current then
			Layout.install(model, current)
		end
	end
	self.busy = false
	return confirmed, if confirmed then nil else "Preset layout save is unconfirmed; try again."
end
function Store.patchSavedColors(
	self: Store,
	model: Preferences.Settings,
	edit: ({ string }) -> boolean
): (boolean, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return false, problem
	end
	self.busy = true
	local raw, failed = rawRecord(self, model)
	if not raw or self.closed then
		self.busy = false
		return false, failed
	end
	repairRebase(self, raw)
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
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Store.key, intent)
	end
	local observed, actual = Read.get(self.pluginInstance, Store.key)
	local confirmed = written and observed and Read.equal(actual, intent) and not self.closed
	if observed and type(actual) == "table" and not newer(actual) and not self.closed then
		rebaseLive(self, model, before, actual)
	elseif not self.closed then
		-- A possible palette write must not leave a stale whole-model retry.
		self.rebase = { model = model, before = before }
	end
	self.busy = false
	return confirmed, if confirmed then nil else "Saved colors save is unconfirmed; try saving again."
end
function Store.getHidden(self: Store, model: Preferences.Settings, id: string): (boolean?, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return nil, problem
	end
	local raw, failed = rawRecord(self, model)
	if not raw then
		return nil, failed
	end
	local ids = Layout.checked(raw.hiddenColorPresets)
	if not ids then
		return nil, "Preset visibility is damaged; original preserved."
	end
	return table.find(ids, id) ~= nil, nil
end
function Store.patchHidden(
	self: Store,
	model: Preferences.Settings,
	id: string,
	hidden: boolean
): (boolean, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return false, problem
	end
	self.busy = true
	local raw, failed = rawRecord(self, model)
	if not raw or self.closed then
		self.busy = false
		return false, failed
	end
	repairRebase(self, raw)
	local before = Read.copy(model)
	local ids = Layout.checked(raw.hiddenColorPresets)
	if not ids then
		self.busy = false
		return false, "Preset visibility is damaged; original preserved."
	end
	membership(ids, id, hidden)
	if #ids > 256 then
		self.busy = false
		return false, "Preset visibility is full; original preserved."
	end
	local desired = Read.copy(raw)
	desired.hiddenColorPresets = ids
	local written = true
	if not Read.equal(raw, desired) then
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Store.key, desired)
	end
	local observed, actual = Read.get(self.pluginInstance, Store.key)
	local confirmed = written and observed and Read.equal(actual, desired) and not self.closed
	if observed and type(actual) == "table" and not newer(actual) and not self.closed then
		rebaseLive(self, model, before, actual)
	elseif not self.closed then
		-- A possible write has no full-snapshot retry. Rebase any later save
		-- from a fresh read before it can overwrite the unknown visibility state.
		self.rebase = { model = model, before = before }
	end
	self.busy = false
	return confirmed,
		if confirmed then nil else "Preset visibility save is unconfirmed; retry when settings are available."
end
function Store.confirm(self: Store): boolean
	if not self.loaded then
		return false
	end
	local pending = self.pending
	if not pending then
		return true
	end
	local current, available = readRaw(self.pluginInstance)
	if self.pending ~= pending or not available or newer(current) then
		return false
	end
	local scope = if self.window then self.window.scope else nil
	local matched = if scope
		then Read.equal(current, savePayload(current, pending, scope, self.retireBindings))
		else equal(migrate(current), pending)
	if not matched then
		return false
	end
	observeReceipts(self, current, true)
	clearPending(self, true)
	return true
end
function Store.readQuickMenu(self: Store, model: Preferences.Settings): (any, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return nil, problem
	end
	local raw, failed = rawRecord(self, model)
	if not raw then
		return nil, failed
	end
	model.quickMenu = Read.copy(raw.quickMenu)
	return Read.copy(raw.quickMenu), nil
end
local function writeChecked(
	self: Store,
	model: Preferences.Settings,
	before: any,
	raw: any,
	intent: any
): (boolean, string?)
	retiredShortcuts(intent, true)
	migrateLightPayload(intent)
	local written = true
	if not Read.equal(raw, intent) then
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Store.key, intent)
	end
	local observed, actual = Read.get(self.pluginInstance, Store.key)
	local confirmed = written and observed and Read.equal(actual, intent) and not self.closed
	if observed and type(actual) == "table" and not newer(actual) and not self.closed then
		rebaseLive(self, model, before, actual)
	elseif not self.closed then
		self.rebase = { model = model, before = before }
	end
	self.busy = false
	return confirmed,
		if confirmed then nil else "Settings save is unconfirmed; retry when settings are available"
end
local function patchOwnedField(
	self: Store,
	model: Preferences.Settings,
	field: string,
	expected: any,
	desired: any,
	guard: (() -> boolean)?
): (boolean, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return false, problem
	end
	self.busy = true
	local raw, failed = rawRecord(self, model)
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
	repairRebase(self, raw)
	local before, intent = Read.copy(model), Read.copy(raw)
	intent[field] = Read.copy(desired)
	return writeChecked(self, model, before, raw, intent)
end
local function validateBindings(kind: string, values: { [string]: string }): (boolean, string?)
	if kind == "shortcuts" then
		return ShortcutNames.validate(values)
	end
	return MouseGestures.validate(values)
end

-- Replay only the user's changed fields. Bindings are independent inside their map.
function Store.patchUserSettings(
	self: Store,
	model: Preferences.Settings,
	edits: { any },
	backwards: boolean
): (boolean, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return false, problem
	end
	self.busy = true
	local raw, failed = rawRecord(self, model)
	if not raw or self.closed then
		self.busy = false
		return false, failed
	end
	local preferences = Preferences.load(migrate(raw), model.tolerance)
	local effective = Store.pack(preferences)
	local intent = Read.copy(raw)
	local bindingPlans: { [string]: { [string]: string } } = {}
	for _, edit in edits do
		local field, member = edit.field, edit.member
		local expected = if backwards then edit.after else edit.before
		local desired = if backwards then edit.before else edit.after
		if field == "colorRamp" then
			if raw.colorRamp ~= nil and type(raw.colorRamp) ~= "table" then
				self.busy = false
				return false, "Unsupported gradient size format"
			end
			if not Read.equal(preferences.colorRamp, expected) then
				if Read.equal(model.colorRamp, expected) then
					model.colorRamp = preferences.colorRamp
				end
				self.busy = false
				return false, "Gradient size changed in another Studio window"
			end
			local rectangle = intent.colorRamp or {}
			for _, edge in { "left", "right", "top", "height" } do
				rectangle[edge] = if desired then desired[edge] else nil
			end
			intent.colorRamp = if next(rectangle) then rectangle else nil
			continue
		end
		if member and (field == "toleranceRecords" or field == "fitModeRecords") then
			local isTolerance = field == "toleranceRecords"
			local values: any = if isTolerance then preferences.tolerances else preferences.fitModes
			if not Read.equal(values[member], expected) then
				self.busy = false
				return false, "Settings changed in another Studio window"
			end
			intent[field] = applyRecordEdits(
				intent[field],
				{ [member] = desired },
				{ [member] = true },
				if isTolerance then "value" else "mode"
			)
			continue
		end
		local target = intent
		if field == "quickMenu" and raw.quickMenu ~= nil and not QuickCodec.valid(raw.quickMenu) then
			self.busy = false
			return false, "Unsupported Quick menu format"
		end
		local incoming = if field == "railOrder"
				or field == "railHidden"
				or field == "pathLines"
				or field == "pathThickness"
				or field == "pathColor"
				or field == "pathCustom"
			then effective[field]
			else raw[field]
		local baseline = effective[field]
		if member then
			if
				(incoming ~= nil and type(incoming) ~= "table")
				or (field == "mouse" and not supportedMouse(raw))
			then
				self.busy = false
				return false, "Unsupported settings format"
			end
			if not intent[field] then
				intent[field] = if field == "quickMenu" then { version = 1, items = {} } else {}
			end
			target = intent[field]
			incoming = if incoming then incoming[member] else nil
			baseline = if baseline then baseline[member] else nil
		end
		if not Read.equal(if incoming == nil then baseline else incoming, expected) then
			self.busy = false
			if field == "pathColor" or field == "pathCustom" then
				model.pathColor, model.pathCustom = preferences.pathColor, preferences.pathCustom
				return false, "Paths color changed in another Studio window. Try again."
			end
			return false, "Settings changed in another Studio window"
		end
		target[member or field] = Read.copy(desired)
		if member and (field == "shortcuts" or field == "mouse") then
			local plan = bindingPlans[field]
			if not plan then
				local values = if field == "shortcuts" then preferences.shortcuts else preferences.mouse
				local fresh: { [string]: string } = table.clone(values)
				local stored = raw[field]
				-- Load can resolve a duplicate for display. Replay must verify
				-- the explicit current bindings that will still be on disk.
				if stored and (field == "shortcuts" or raw.mouseFormat == MouseGestures.settingsVersion) then
					for id in fresh do
						local saved = stored[id]
						if saved ~= nil then
							if type(saved) ~= "string" then
								self.busy = false
								return false, "Unsupported binding data; original preserved."
							end
							fresh[id] = saved
						end
					end
				end
				bindingPlans[field] = fresh
				plan = fresh
			end
			if plan[member] == nil or type(desired) ~= "string" then
				self.busy = false
				return false, "Choose a supported binding."
			end
			plan[member] = desired
		end
	end
	for kind, plan in bindingPlans do
		local valid, conflict = validateBindings(kind, plan)
		if not valid then
			self.busy = false
			return false, conflict
		end
		if kind == "mouse" and raw.mouseFormat ~= MouseGestures.settingsVersion then
			-- The checked mouse edit route records the current gesture format.
			-- Preserve foreign fields while committing the validated map.
			intent.mouseFormat = MouseGestures.settingsVersion
			for id, value in plan do
				intent.mouse[id] = value
			end
		end
	end
	repairRebase(self, raw)
	return writeChecked(self, model, Read.copy(model), raw, intent)
end
function Store.patchQuickMenu(
	self: Store,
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
	return patchOwnedField(self, model, "quickMenu", expected, desired, guard)
end
function Store.patchRail(
	self: Store,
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
	local allowed, problem = ready(self)
	if not allowed then
		return false, problem
	end
	self.busy = true
	local raw, failed = rawRecord(self, model)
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
	repairRebase(self, raw)
	local intent = Read.copy(raw)
	intent.railOrder, intent.railHidden = nextState.order, nextState.hidden
	if trackTop then
		intent.railTopCount = nextTop
	end
	return writeChecked(self, model, Read.copy(model), raw, intent)
end
function Store.patchRailOrder(
	self: Store,
	model: Preferences.Settings,
	expected: { string },
	desired: { string }
): (boolean, string?)
	local before = RailLayout.project(expected, model.railHidden)
	local after = RailLayout.project(desired, model.railHidden)
	return Store.patchRail(self, model, before, after)
end

function Store.readCurveLibrary(self: Store, model: Preferences.Settings): (string?, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return nil, problem
	end
	local raw, failed = rawRecord(self, model)
	if not raw then
		return nil, failed
	end
	if raw.curveLibrary ~= nil and type(raw.curveLibrary) ~= "string" then
		model.curveLibrary = nil
		return nil, "Unsupported curve library; original preserved"
	end
	model.curveLibrary = raw.curveLibrary or ""
	return raw.curveLibrary or "", nil
end
function Store.patchCurveLibrary(
	self: Store,
	model: Preferences.Settings,
	expected: string,
	desired: string,
	guard: (() -> boolean)?
): (boolean, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return false, problem
	end
	self.busy = true
	local raw, failed = rawRecord(self, model)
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
	repairRebase(self, raw)
	local before = Read.copy(model)
	local intent = Read.copy(raw)
	intent.curveLibrary = desired
	local written = true
	if not Read.equal(raw, intent) then
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Store.key, intent)
	end
	local observed, actual = Read.get(self.pluginInstance, Store.key)
	local confirmed = written and observed and Read.equal(actual, intent) and not self.closed
	if observed and type(actual) == "table" and not newer(actual) and not self.closed then
		rebaseLive(self, model, before, actual)
	elseif not self.closed then
		self.rebase = { model = model, before = before }
	end
	self.busy = false
	return confirmed,
		if confirmed then nil else "Curve library save is unconfirmed; retry when settings are available"
end
local function shortcutValues(raw: any, model: Preferences.Settings): ({ [string]: string }?, string?)
	if raw.shortcuts ~= nil and type(raw.shortcuts) ~= "table" then
		return nil, "Shortcut settings are damaged; original preserved."
	end
	for _, name in ShortcutNames.list(if type(raw.shortcuts) == "table" then raw.shortcuts else {}) do
		if raw.shortcuts and raw.shortcuts[name] ~= nil and type(raw.shortcuts[name]) ~= "string" then
			return nil, "Unsupported shortcut data is read-only; original preserved."
		end
	end
	return Preferences.load(migrate(raw), model.tolerance).shortcuts, nil
end
local function shortcutGuard(guard: (() -> boolean)?): boolean
	if not guard then
		return true
	end
	local ok, current = pcall(guard)
	return ok and current == true
end
function Store.readShortcuts(self: Store, model: Preferences.Settings): (boolean, string?)
	local allowed, problem = ready(self)
	if not allowed then
		return false, problem
	end
	self.busy = true
	local raw, failed = rawRecord(self, model)
	if not raw or self.closed then
		self.busy = false
		return false, failed
	end
	local values, invalid = shortcutValues(raw, model)
	if values then
		installShortcuts(model, values)
	end
	self.busy = false
	return values ~= nil, invalid
end
function Store.patchShortcut(
	self: Store,
	model: Preferences.Settings,
	name: string,
	expected: string,
	desired: string,
	guard: (() -> boolean)?
): (boolean, string?)
	return self:patchBindings(model, "shortcuts", { [name] = expected }, { [name] = desired }, guard)
end
local function bindingValues(
	raw: any,
	model: Preferences.Settings,
	kind: string
): ({ [string]: string }?, string?)
	if kind == "shortcuts" then
		return shortcutValues(raw, model)
	end
	if raw.mouse ~= nil and type(raw.mouse) ~= "table" then
		return nil, "Mouse settings are damaged; original preserved."
	end
	if not supportedMouse(raw) then
		return nil, "Unsupported Mouse data is read-only; original preserved."
	end
	if type(raw.mouse) == "table" then
		for id, value in raw.mouse do
			local spec = MouseGestures.byId[id]
			if
				spec
				and spec.kind ~= "builtin"
				and (type(value) ~= "string" or not table.find(MouseGestures.options(spec), value))
			then
				return nil, "Unsupported Mouse data is read-only; original preserved."
			end
		end
	end
	return Preferences.load(migrate(raw), model.tolerance).mouse, nil
end
local function installBindings(model: Preferences.Settings, kind: string, values: { [string]: string })
	if kind == "shortcuts" then
		installShortcuts(model, values)
		return
	end
	table.clear(model.mouse)
	for id, value in values do
		model.mouse[id] = value
	end
	model.preserveModifier = MouseGestures.legacy(model.mouse.preserve)
end
function Store.patchBindings(
	self: Store,
	model: Preferences.Settings,
	kind: string,
	expected: { [string]: string },
	desired: { [string]: string },
	guard: (() -> boolean)?
): (boolean, string?)
	if kind ~= "shortcuts" and kind ~= "mouse" then
		return false, "Unknown binding map."
	end
	for id, value in desired do
		local known = if kind == "shortcuts"
			then table.find(ShortcutNames.actions, id) ~= nil
			else MouseGestures.defaults[id] ~= nil
		local valid = if kind == "shortcuts"
			then ShortcutNames.validChord(value)
			else known and table.find(MouseGestures.options(MouseGestures.byId[id]), value) ~= nil
		if not known or not valid or expected[id] == nil then
			return false, "Choose a supported binding."
		end
	end
	local allowed, problem = ready(self)
	if not allowed then
		return false, problem
	end
	if not shortcutGuard(guard) then
		return false, "Shortcut operation context changed."
	end
	self.busy = true
	local raw, failed = rawRecord(self, model)
	if not raw or self.closed then
		self.busy = false
		return false, failed
	end
	repairRebase(self, raw)
	local values, invalid = bindingValues(raw, model, kind)
	if not values then
		self.busy = false
		return false, invalid
	end
	for id, value in expected do
		if (values[id] or "") ~= value then
			installBindings(model, kind, values)
			self.busy = false
			return false, "Binding changed in another Studio window; review it and try again."
		end
	end
	local plan = table.clone(values)
	for id, value in desired do
		plan[id] = value
	end
	local valid, conflict = validateBindings(kind, plan)
	if not valid then
		self.busy = false
		return false, conflict
	end
	if not shortcutGuard(guard) or self.closed then
		self.busy = false
		return false, "Shortcut operation context changed."
	end
	local intent = Read.copy(raw)
	intent[kind] = if type(raw[kind]) == "table" then Read.copy(raw[kind]) else {}
	if kind == "mouse" then
		intent.mouseFormat = MouseGestures.settingsVersion
		if raw.mouseFormat ~= MouseGestures.settingsVersion then
			for id, value in plan do
				intent.mouse[id] = value
			end
		end
	end
	for id, value in desired do
		intent[kind][id] = value
	end
	retireRemoved(intent)
	local before = Read.copy(model)
	retiredShortcuts(intent, true)
	local written = true
	if not Read.equal(raw, intent) then
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Store.key, intent)
	end
	local observed, actual = Read.get(self.pluginInstance, Store.key)
	local confirmed = written and observed and Read.equal(actual, intent) and not self.closed
	if confirmed then
		rebaseLive(self, model, before, actual)
		local current = bindingValues(actual, model, kind)
		if current then
			installBindings(model, kind, current)
		end
	elseif not self.closed then
		self.rebase = { model = model, before = before }
	end
	self.busy = false
	return confirmed,
		if confirmed then nil else "Binding save is unconfirmed; retry when settings are available."
end
function Store.patchMouse(
	self: Store,
	model: Preferences.Settings,
	desired: { [string]: string },
	guard: (() -> boolean)?
): (boolean, string?)
	local expected, patch = {}, {}
	for id in MouseGestures.defaults do
		if desired[id] ~= model.mouse[id] then
			expected[id], patch[id] = model.mouse[id], desired[id]
		end
	end
	return self:patchBindings(model, "mouse", expected, patch, guard)
end
function Store.close(self: Store)
	if self.pending then
		self.nextAt = 0
		self:tick()
		if self.pending then
			self.onError("Settings save is unconfirmed; close other Studio windows and retry.")
		end
	end
	clearPending(self)
	self.closed = true
	self.rebase = nil
	self.window = nil
	self.projected = nil
end
return Store
