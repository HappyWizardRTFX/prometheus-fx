--!strict
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Store = require(script.Parent.PreferenceStore)

local Saved = {}
-- Palette changes own five slots, not an App's stale full settings snapshot.
function Saved.new(_pluginInstance: Plugin, preferences: Preferences.Settings, store: Store.Store)
	return {
		read = function(): { string }
			return table.clone(preferences.savedColors)
		end,

		write = function(edit: ({ string }) -> boolean): (boolean, string?)
			return store:patchSavedColors(preferences, edit)
		end,
	}
end

return Saved
