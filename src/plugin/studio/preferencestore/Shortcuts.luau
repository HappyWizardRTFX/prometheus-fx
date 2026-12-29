--!strict
-- Saves keyboard shortcuts and mouse controls.
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Read = require(script.Parent.Parent.SettingsRead)
local ShortcutNames = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Contract = require(script.Parent.Contract)
local Migrating = require(script.Parent.Migrating)
local Merging = require(script.Parent.Merging)
local Writing = require(script.Parent.Writing)
local Helpers = require(script.Parent.Helpers)

local Shortcuts = {}

local function shortcutValues(raw: any, model: Preferences.Settings): ({ [string]: string }?, string?)
	if raw.shortcuts ~= nil and type(raw.shortcuts) ~= "table" then
		return nil, "Shortcut settings are damaged; original preserved."
	end

	for _, name in ShortcutNames.list(if type(raw.shortcuts) == "table" then raw.shortcuts else {}) do
		if raw.shortcuts and raw.shortcuts[name] ~= nil and type(raw.shortcuts[name]) ~= "string" then
			return nil, "Unsupported shortcut data is read-only; original preserved."
		end
	end

	return Preferences.load(Migrating.migrate(raw), model.tolerance).shortcuts, nil
end

local function shortcutGuard(guard: (() -> boolean)?): boolean
	if not guard then
		return true
	end

	local ok, current = pcall(guard)
	return ok and current == true
end

function Shortcuts.readShortcuts(self: Contract.Store, model: Preferences.Settings): (boolean, string?)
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

	local values, invalid = shortcutValues(raw, model)
	if values then
		Merging.installShortcuts(model, values)
	end

	self.busy = false
	return values ~= nil, invalid
end

function Shortcuts.patchShortcut(
	self: Contract.Store,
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

	if not Migrating.supportedMouse(raw) then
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

	return Preferences.load(Migrating.migrate(raw), model.tolerance).mouse, nil
end

local function installBindings(model: Preferences.Settings, kind: string, values: { [string]: string })
	if kind == "shortcuts" then
		Merging.installShortcuts(model, values)
		return
	end

	table.clear(model.mouse)

	for id, value in values do
		model.mouse[id] = value
	end

	model.preserveModifier = MouseGestures.legacy(model.mouse.preserve)
end

function Shortcuts.patchBindings(
	self: Contract.Store,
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

	local allowed, problem = Writing.ready(self)
	if not allowed then
		return false, problem
	end

	if not shortcutGuard(guard) then
		return false, "Shortcut operation context changed."
	end

	self.busy = true
	local raw, failed = Writing.rawRecord(self, model)
	if not raw or self.closed then
		self.busy = false
		return false, failed
	end

	Merging.repairRebase(self, raw)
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

	local valid, conflict = Writing.validateBindings(kind, plan)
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

	Migrating.retireRemoved(intent)
	local before = Read.copy(model)
	Migrating.retiredShortcuts(intent, true)

	local written = true

	if not Read.equal(raw, intent) then
		written = pcall(self.pluginInstance.SetSetting, self.pluginInstance, Helpers.key, intent)
	end

	local observed, actual = Read.get(self.pluginInstance, Helpers.key)
	local confirmed = written and observed and Read.equal(actual, intent) and not self.closed
	if confirmed then
		Merging.rebaseLive(self, model, before, actual)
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

function Shortcuts.patchMouse(
	self: Contract.Store,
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

return Shortcuts
