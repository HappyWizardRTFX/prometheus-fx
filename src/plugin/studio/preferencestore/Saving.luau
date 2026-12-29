--!strict
-- Saves the settings a moment after a change.
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Read = require(script.Parent.Parent.SettingsRead)
local Contract = require(script.Parent.Contract)
local Migrating = require(script.Parent.Migrating)
local Helpers = require(script.Parent.Helpers)
local Merging = require(script.Parent.Merging)

local Saving = {}

local function observeFields(fields: Contract.Fields, current: any, before: any, after: any, retain: boolean)
	for field in fields do
		if not retain then
			before[field] = Read.copy(current[field])
		end

		current[field] = after[field]
	end
end

local function observeReceipts(self: Contract.Store, raw: any, matched: boolean)
	local window = self.window
	if not window or #window.receipts == 0 then
		return
	end

	local current = Preferences.load(Migrating.migrate(raw), window.model.tolerance)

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

function Saving.tick(self: Contract.Store): boolean
	local prefs = self.pending
	if not prefs or self.closed or self.busy or os.clock() < self.nextAt then
		return true
	end

	self.busy = true
	local raw, ok = Migrating.readRaw(self.pluginInstance)

	if self.pending ~= prefs then
		self.busy = false
		return true
	end

	if ok and Migrating.newer(raw) then
		Helpers.clearPending(self)

		if self.window then
			Merging.rebaseLive(self, self.window.model, prefs, raw)
		end

		self.busy = false
		self.onError("Newer settings version is read-only; original preserved.")
		return false
	end

	local packed
	local scope = if self.window then self.window.scope else nil

	if ok then
		Merging.repairRebase(self, raw)
		Merging.retainAppearance(self, prefs, raw)
		packed = Merging.savePayload(raw, prefs, scope, self.retireBindings)
		local matched = if scope
			then Read.equal(raw, packed)
			else Migrating.equal(Migrating.migrate(raw), prefs)
				and not (self.retireBindings and Migrating.retiredShortcuts(raw))
		observeReceipts(self, raw, matched)

		if matched then
			Helpers.clearPending(self, true)
			self.busy = false
			return true
		end
	end

	if self.attempts >= 4 then
		local window = self.window
		local baseline = if window then window.pendingBaseline else nil
		Helpers.clearPending(self)

		if window then
			if ok then
				Merging.rebaseLive(self, window.model, prefs, raw)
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
		local written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Helpers.key, packed)
		if scope and written then
			-- Observe fast successful edits before combining them with later
			-- intent. A missing or mismatched read still uses the retry path.
			local observed, actual = Read.get(self.pluginInstance, Helpers.key, true)
			if self.pending == prefs and observed and Read.equal(actual, packed) then
				Helpers.clearPending(self, true)
			end
		end
	end

	self.busy = false
	return true
end

local function captureChanges(
	touched: Contract.Fields,
	before: any,
	after: any,
	allowed: ((string) -> boolean)?
)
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
	return Merging.ownsSaveField(field)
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

function Saving.save(
	self: Contract.Store,
	prefs: Preferences.Settings,
	appearanceIntent: Contract.Fields?,
	explicit: boolean?
): (boolean, Preferences.Settings?, Preferences.Settings?, Contract.SaveReceipt?)
	-- A fresh storage read cannot make a default-filled App snapshot safe.
	if not self:canSave() then
		self.onError(Helpers.startupMessage)
		return false, nil, nil, nil
	end

	local copy: Preferences.Settings = Read.copy(prefs)
	local window = self.window
	local before = if window then window.baseline else nil
	local receipt: Contract.SaveReceipt? = nil

	if window and before then
		local changed: Contract.SaveScope = { fields = {}, tolerances = {}, fitModes = {} }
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
			local queued: Contract.SaveReceipt = { before = Read.copy(before), after = copy, scope = changed }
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

function Saving.confirm(self: Contract.Store): boolean
	if not self.loaded then
		return false
	end

	local pending = self.pending
	if not pending then
		return true
	end

	local current, available = Migrating.readRaw(self.pluginInstance)
	if self.pending ~= pending or not available or Migrating.newer(current) then
		return false
	end

	local scope = if self.window then self.window.scope else nil
	local matched = if scope
		then Read.equal(current, Merging.savePayload(current, pending, scope, self.retireBindings))
		else Migrating.equal(Migrating.migrate(current), pending)
	if not matched then
		return false
	end

	observeReceipts(self, current, true)
	Helpers.clearPending(self, true)
	return true
end

return Saving
