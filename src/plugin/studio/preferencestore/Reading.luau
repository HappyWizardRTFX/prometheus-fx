--!strict
-- Reads the saved settings.
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Read = require(script.Parent.Parent.SettingsRead)
local Layout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local Contract = require(script.Parent.Contract)
local Writing = require(script.Parent.Writing)

local Reading = {}

function Reading.readLayout(self: Contract.Store, model: Preferences.Settings): (Layout.Layout?, string?)
	local allowed, problem = Writing.ready(self)
	if not allowed then
		return nil, problem
	end

	local raw, failed = Writing.rawRecord(self, model)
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

function Reading.getHidden(self: Contract.Store, model: Preferences.Settings, id: string): (boolean?, string?)
	local allowed, problem = Writing.ready(self)
	if not allowed then
		return nil, problem
	end

	local raw, failed = Writing.rawRecord(self, model)
	if not raw then
		return nil, failed
	end

	local ids = Layout.checked(raw.hiddenColorPresets)
	if not ids then
		return nil, "Preset visibility is damaged; original preserved."
	end

	return table.find(ids, id) ~= nil, nil
end

function Reading.readQuickMenu(self: Contract.Store, model: Preferences.Settings): (any, string?)
	local allowed, problem = Writing.ready(self)
	if not allowed then
		return nil, problem
	end

	local raw, failed = Writing.rawRecord(self, model)
	if not raw then
		return nil, failed
	end

	model.quickMenu = Read.copy(raw.quickMenu)
	return Read.copy(raw.quickMenu), nil
end

function Reading.readCurveLibrary(self: Contract.Store, model: Preferences.Settings): (string?, string?)
	local allowed, problem = Writing.ready(self)
	if not allowed then
		return nil, problem
	end

	local raw, failed = Writing.rawRecord(self, model)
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

return Reading
