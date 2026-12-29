--!strict
-- The saved settings of the user. Its parts are in the folder preferencestore.
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Read = require(script.Parent.SettingsRead)
local Contract = require(script.Parent.preferencestore.Contract)
local Helpers = require(script.Parent.preferencestore.Helpers)
local Migrating = require(script.Parent.preferencestore.Migrating)
local Reading = require(script.Parent.preferencestore.Reading)
local Saving = require(script.Parent.preferencestore.Saving)
local Places = require(script.Parent.preferencestore.Places)
local UserSettings = require(script.Parent.preferencestore.UserSettings)
local Shortcuts = require(script.Parent.preferencestore.Shortcuts)

local Store = {}

Store.__index = Store

export type SaveReceipt = Contract.SaveReceipt
export type Store = Contract.Store

function Store.new(
	pluginInstance: Plugin,
	onError: (string) -> (),
	initialReadSucceeded: boolean?,
	projected: ((Contract.Fields) -> ())?,
	model: Preferences.Settings?
): Contract.Store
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
	}, Store) :: any
end

function Store.canSave(self: Contract.Store): boolean
	return self.loaded and not self.closed
end

function Store.close(self: Contract.Store)
	if self.pending then
		self.nextAt = 0
		self:tick()

		if self.pending then
			self.onError("Settings save is unconfirmed; close other Studio windows and retry.")
		end
	end

	Helpers.clearPending(self)
	self.closed = true
	self.rebase = nil
	self.window = nil
	self.projected = nil
end

Store.key = Helpers.key
Store.startupMessage = Helpers.startupMessage

-- Reads settings that an older version of PFX has saved.
Store.pack = Migrating.pack
Store.read = Migrating.read

-- Saves the settings a moment after a change.
Store.tick = Saving.tick
Store.save = Saving.save
Store.confirm = Saving.confirm

-- Reads the saved settings.
Store.readLayout = Reading.readLayout
Store.getHidden = Reading.getHidden
Store.readQuickMenu = Reading.readQuickMenu
Store.readCurveLibrary = Reading.readCurveLibrary

-- Saves the place of windows, rows and favorites.
Store.patchLayout = Places.patchLayout
Store.patchSavedColors = Places.patchSavedColors
Store.patchHidden = Places.patchHidden
Store.patchQuickMenu = Places.patchQuickMenu
Store.patchRail = Places.patchRail
Store.patchRailOrder = Places.patchRailOrder
Store.patchCurveLibrary = Places.patchCurveLibrary

-- Saves what the user changes in Settings.
Store.patchUserSettings = UserSettings.patchUserSettings

-- Saves keyboard shortcuts and mouse controls.
Store.readShortcuts = Shortcuts.readShortcuts
Store.patchShortcut = Shortcuts.patchShortcut
Store.patchBindings = Shortcuts.patchBindings
Store.patchMouse = Shortcuts.patchMouse

return Store
