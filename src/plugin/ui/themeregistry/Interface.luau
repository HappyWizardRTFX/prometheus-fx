--!strict
-- What Registry.new returns.
local Defaults = require(script.Parent.Parent.Parent.editor.NewEffectDefaults)
local StudioPalette = require(script.Parent.Parent.StudioPalette)
local LightPalette = require(script.Parent.Parent.LightPalette)
local AccentPalette = require(script.Parent.Parent.AccentPalette)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Interface = {}

-- Switches between Dark, Light and the colors of Studio.
local function changeMode(registry: Context.Context, nextMode: string)
	local root = registry.root
	local themeChanged = registry.themeChanged
	local appearance = registry.appearance

	if
		registry.closed
		or nextMode == registry.mode
		or (nextMode ~= "Dark" and nextMode ~= "Studio" and nextMode ~= "Light")
	then
		return
	end

	if registry.signal then
		registry.signal:Disconnect()
		registry.signal = nil
	end

	if registry.inks then
		registry.inks.close()
		registry.inks = nil
	end

	registry.mode, registry.colors = nextMode, nil
	registry.studioColors = nil
	registry.lightTintCache = {}

	if nextMode == "Studio" then
		local port = registry.studioPort or StudioPalette.native()
		local function refresh()
			if registry.closed or registry.mode ~= "Studio" then
				return
			end

			local rawColors = port.read()
			registry.studioColors = rawColors
			local current = StudioPalette.highlight(rawColors, registry.accentId == "Studio")
			registry.colors = current

			if appearance then
				appearance.update(current)
			elseif registry.inks then
				registry.inks.update(current)
			else
				registry.inks = StudioPalette.text(root, current)
			end

			registry.dirty = true
			registry.reconcile()
			themeChanged:Fire()
		end

		registry.signal = port.listen(refresh)
		refresh()
	elseif nextMode == "Light" then
		local current = LightPalette.roles(registry.lightBrightness)
		registry.colors = current

		if appearance then
			appearance.update(current, registry.lightBrightness)
		else
			registry.inks = StudioPalette.text(root, current)
		end

		registry.dirty = true
		registry.reconcile()
	else
		if appearance then
			appearance.update(nil)
		end

		registry.dirty = true
		registry.reconcile()
	end

	themeChanged:Fire()
end

-- Repaints only the hue, starting from the colors the full pass has found.
local function repaintAccent(registry: Context.Context)
	local rows = registry.rows

	registry.visited, registry.changed = 0, 0

	for instance, row in rows do
		if not instance:IsDescendantOf(registry.root) then
			rows[instance] = nil
			continue
		end

		for property, entry in row do
			-- Keep the same ownership boundary as full reconcile.
			if (instance :: any)[property] ~= entry.applied then
				row[property] = nil
				continue
			end

			local source = if registry.mode == "Studio" and registry.colors
				then registry.surface(registry.colors, entry.ref, property)
				else entry.mint

			local color = registry.nativeControlColor(
				instance,
				property,
				entry.ref.themeToken,
				registry.rehue(source, entry.ref.base, entry.ref.themeToken),
				entry.ref.guards
			)
			color = registry.accentContainerColor(instance, property, entry.ref.themeToken, color)

			registry.visited += 1

			if color ~= entry.applied then
				Helpers.assign(instance, property, color)
				registry.changed += 1
			end

			entry.applied, entry.accent = color, registry.accentKey
		end
	end
end

-- Changes the theme color.
local function changeAccent(registry: Context.Context, value: any, custom: any)
	local themeChanged = registry.themeChanged
	local appearance = registry.appearance

	local nextId: AccentPalette.Id = AccentPalette.normalize(value)
	local nextCustom = AccentPalette.custom(custom)
	local nextKey = AccentPalette.key(nextId, nextCustom)
	if registry.closed or registry.accentKey == nextKey then
		return
	end

	-- Finish pending surface work before changing ink. Accent alone must not
	-- repeat the neutral Tint search against ink from the preceding hue.
	registry.reconcile()
	local nativeTransition = registry.mode == "Studio"
		and (registry.accentId == "Studio" or nextId == "Studio")
	registry.accentId, registry.accentCustom, registry.accentKey = nextId, nextCustom, nextKey

	if nativeTransition and registry.studioColors then
		local current = StudioPalette.highlight(registry.studioColors, nextId == "Studio")
		registry.colors = current

		if appearance then
			appearance.setAccent(nextId, nextCustom)
			appearance.update(current)
		elseif registry.inks then
			registry.inks.update(current)
		end

		registry.dirty = true
		registry.reconcile()
		themeChanged:Fire()

		return
	end

	if registry.mode == "Studio" then
		-- Contrast guards must see the new parent fill, as in a full theme change.
		if appearance then
			appearance.setAccent(nextId, nextCustom)
		end

		registry.dirty = true
		registry.reconcile()
		themeChanged:Fire()

		return
	end

	repaintAccent(registry)

	if appearance then
		appearance.setAccent(nextId, nextCustom)
		appearance.flush()
	end

	themeChanged:Fire()
end

-- Stops following the theme.
local function close(registry: Context.Context)
	local root = registry.root
	local appearance = registry.appearance

	if registry.closed then
		return
	end

	registry.closed = true

	if registry.tintRecheck then
		task.cancel(registry.tintRecheck)
		registry.tintRecheck = nil
	end

	registry.themeChanged:Destroy()

	if appearance then
		appearance.close()
	end

	if registry.signal then
		registry.signal:Disconnect()
	end

	if registry.inks then
		registry.inks.close()
	end

	if Helpers.owners[root] == registry.object then
		Helpers.owners[root] = nil
	end

	table.clear(registry.rows)
	table.clear(registry.textMinimums)
end

-- The numbers that the diagnostics show.
local function stats(registry: Context.Context)
	local rows = registry.rows

	local entries, objects, violations = 0, 0, 0

	for instance, row in rows do
		if not instance:IsDescendantOf(registry.root) then
			rows[instance] = nil
			continue
		end

		local n = 0

		for _, entry in row do
			n += 1
			violations += entry.baseline
		end

		entries += n

		if n > 0 then
			objects += 1
		end
	end

	return {
		entries = entries,
		objects = objects,
		visited = registry.visited,
		changed = registry.changed,
		baselineViolations = violations,
		tintAmount = registry.amount,
		tintRechecks = registry.tintRechecks,
		pendingTintRecheck = registry.tintRecheck ~= nil,
		droppedBindings = table.clone(registry.droppedBindings),
	}
end

-- Collects the returned table.
function Interface.create(registry: Context.Context)
	local textMinimums = registry.textMinimums
	local themeChanged = registry.themeChanged
	local appearance = registry.appearance

	registry.object = {
		changed = themeChanged.Event,
		paint = registry.paint,

		textMinimum = function(instance, minimum)
			if (textMinimums[instance] or 4.5) ~= minimum then
				textMinimums[instance] = minimum
				registry.dirty = true
			end
		end,

		invalidate = function()
			registry.dirty = true
		end,

		reconcile = registry.reconcile,

		mode = function()
			return registry.mode
		end,

		accentColor = function()
			if registry.colors and registry.colors.PFXStudioHighlight then
				return registry.colors.PFXStudioHighlight
			end

			return AccentPalette.dot(
				registry.accentId,
				registry.mode == "Light",
				registry.accentCustom,
				registry.lightBrightness
			)
		end,

		setMode = function(nextMode)
			changeMode(registry, nextMode)
		end,

		setLightBrightness = function(step)
			local nextStep = LightPalette.normalizeStep(step)
			if registry.closed or registry.lightBrightness == nextStep then
				return
			end

			registry.lightBrightness = nextStep :: LightPalette.Step
			registry.lightTintCache = {}

			if registry.mode == "Light" then
				local current = LightPalette.roles(registry.lightBrightness)
				registry.colors = current

				if appearance then
					appearance.update(current, registry.lightBrightness)
				elseif registry.inks then
					registry.inks.update(current)
				end

				registry.dirty = true
			end

			themeChanged:Fire()
		end,

		setAccent = function(value, custom)
			changeAccent(registry, value, custom)
		end,

		setTint = function(nextSetting)
			if registry.closed then
				return
			end

			if
				registry.setting.preset == nextSetting.preset
				and registry.setting.hue == nextSetting.hue
				and registry.setting.strength == nextSetting.strength
			then
				return
			end

			registry.setting = Defaults.tint(nextSetting)
			registry.lightTintCache = {}
			registry.dirty = true
			registry.reconcile()
			themeChanged:Fire()
		end,

		close = function()
			close(registry)
		end,

		stats = function()
			return stats(registry)
		end,
	}
end

return Interface
