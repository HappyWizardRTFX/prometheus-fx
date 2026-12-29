--!strict
-- The theme now and the parts that follow it.
local Defaults = require(script.Parent.Parent.Parent.editor.NewEffectDefaults)
local ThemeInk = require(script.Parent.Parent.ThemeInk)
local AccentPalette = require(script.Parent.Parent.AccentPalette)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local State = {}

-- Sets the starting state.
function State.create(registry: Context.Context)
	local root = registry.root

	assert(not Helpers.owners[root], "Theme root already has an owner")
	registry.setting = Defaults.tint(registry.initial)

	-- A native parent retains the object, not its Lua wrapper in a weak-key table.
	-- Keep live bindings until the descendant actually leaves this theme root.
	registry.rows = {}
	registry.textMinimums = {}
	registry.accentId = "Mint"
	registry.accentCustom = AccentPalette.custom(nil)
	registry.accentKey = AccentPalette.key(registry.accentId, registry.accentCustom)
	registry.mode = "Dark"
	registry.lightBrightness = "Soft"
	registry.lightTintCache = {}
	registry.colors = nil
	registry.studioColors = nil

	registry.inks = nil
	registry.signal = nil
	registry.closed = false
	registry.themeChanged = Instance.new("BindableEvent")
	registry.dirty, registry.amount = true, 1
	registry.tintRecheck = nil
	registry.tintRechecks = 0
	registry.appearance = if registry.absoluteContrast
		then ThemeInk.new(root, function()
			-- A reduced tint was solved against the preceding ink. Re-evaluate once
			-- accessible text has painted; full tint needs no recovery work.
			if
				registry.closed
				or registry.colors
				or registry.setting.preset == "Slate"
				or registry.amount == 1
			then
				return
			end

			registry.dirty = true

			if not registry.tintRecheck then
				registry.tintRecheck = task.defer(function()
					registry.tintRecheck = nil

					if not registry.closed then
						registry.tintRechecks += 1
						registry.reconcile()
					end
				end)
			end
		end)
		else nil

	registry.visited, registry.changed = 0, 0
	registry.droppedBindings = {}
	registry.lastStudioHighlight = nil
	registry.syncedAccent = nil
	registry.contrastCache = nil
end

return State
