--!strict
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Layout = require(script.Parent.Parent.editor.PresetLayout)
local Store = require(script.Parent.PreferenceStore)
local Library = require(script.Parent.ColorPresetStore)
local Builtins = require(script.Parent.Parent.editor.ColorPresets)

local Saved = {}
function Saved.new(
	pluginInstance: Plugin,
	preferences: Preferences.Settings,
	store: Store.Store,
	recordHistory: ((string, () -> boolean, () -> boolean) -> () -> boolean)?
): Layout.Port
	return {
		record = recordHistory,

		refresh = function()
			return store:readLayout(preferences)
		end,

		getHidden = function(id)
			return store:getHidden(preferences, id)
		end,

		setHidden = function(id, hidden)
			local ids, problem = Library.retainedIds(pluginInstance)
			if not ids then
				return false, problem
			end

			if hidden and string.sub(id, 1, 5) == "mine:" and not ids[id] then
				return false, "Gradient no longer exists; visibility preserved."
			end

			return store:patchHidden(preferences, id, hidden)
		end,

		read = function()
			return Layout.fromPreferences(preferences) or { order = {}, hidden = {} }
		end,

		write = function(before, after)
			if not store:canSave() then
				return false, Store.startupMessage
			end

			local catalog, problem = Library.retainedIds(pluginInstance)
			if not catalog then
				return false, problem or "Preset catalog is unavailable; original preserved."
			end

			for category, preset in Builtins.builtins do
				for variant in preset.variants do
					catalog["builtin:" .. category .. ":" .. variant] = true
				end
			end

			-- Prune obsolete IDs first; only the pruned layout must fit the limits.
			local desired = Layout.prunedState(after, catalog, before)
			if not desired then
				return false, "Preset layout is too large or contains invalid IDs; original preserved."
			end

			return store:patchLayout(preferences, before, desired)
		end,
	}
end

return Saved
