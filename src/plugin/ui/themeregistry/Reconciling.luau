--!strict
-- Paints everything after the theme changes.
local Tint = require(script.Parent.Parent.Parent.editor.ThemeTint)
local StudioPalette = require(script.Parent.Parent.StudioPalette)
local Contrast = require(script.Parent.Parent.ThemeContrast)
local AccentPalette = require(script.Parent.Parent.AccentPalette)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Reconciling = {}

-- Forgets the parts that left the window and the properties somebody else changed.
local function forgetForeign(registry: Context.Context)
	local root = registry.root
	local rows = registry.rows
	local droppedBindings = registry.droppedBindings

	for instance, row in rows do
		if not instance:IsDescendantOf(root) then
			rows[instance] = nil
			continue
		end

		for property, entry in row do
			if (instance :: any)[property] ~= entry.applied then
				if root:GetAttribute("PFXThemeTrace") == true and #droppedBindings < 200 then
					table.insert(droppedBindings, {
						path = instance:GetFullName(),
						property = property,
						token = entry.ref.themeToken,
						actual = ((instance :: any)[property] :: Color3):ToHex(),
						applied = entry.applied:ToHex(),
						mode = registry.mode,
						time = os.clock(),
					})
				end

				row[property] = nil
			end
		end
	end
end

-- Parents come first in the Studio theme, so a child sees its final background.
local function orderedParts(registry: Context.Context): { Instance }
	local ordered: { Instance } = {}
	local depths: { [Instance]: number } = {}

	for instance in registry.rows do
		table.insert(ordered, instance)

		if registry.mode == "Studio" then
			local depth, cursor = 0, instance.Parent
			while cursor do
				depth += 1
				cursor = cursor.Parent
			end

			depths[instance] = depth
		end
	end

	if registry.mode == "Studio" then
		table.sort(ordered, function(a, b)
			return depths[a] < depths[b]
		end)
	end

	return ordered
end

-- Paints the Studio or the Light theme.
local function paintPalette(registry: Context.Context, colors: StudioPalette.Colors)
	registry.visited, registry.changed = 0, 0

	-- Equal live inputs share the same contrast solve during this pass.
	-- Backgrounds are still read after each parent's final color.
	registry.contrastCache = if registry.mode == "Studio" then {} else nil
	local ordered = orderedParts(registry)

	for _, instance in ordered do
		local row = registry.rows[instance]
		for property, entry in row do
			local color = registry.surface(colors, entry.ref, property)
			entry.mint = color
			color = registry.nativeControlColor(
				instance,
				property,
				entry.ref.themeToken,
				registry.rehue(color, entry.ref.base, entry.ref.themeToken),
				entry.ref.guards
			)
			color = registry.accentContainerColor(instance, property, entry.ref.themeToken, color)

			registry.visited += 1

			if color ~= entry.applied then
				Helpers.assign(instance, property, color)
				registry.changed += 1
			end

			entry.applied, entry.baseline, entry.accent = color, 0, registry.accentKey
		end
	end

	registry.contrastCache = nil
end

-- Slate is the authored baseline, so it needs no search for a readable tint.
local function paintSlate(registry: Context.Context)
	registry.visited, registry.changed, registry.amount = 0, 0, 1

	for object, row in registry.rows do
		for property, entry in row do
			registry.visited += 1
			entry.mint = entry.ref.base
			local color = if AccentPalette.isFamily(entry.ref.base)
				then AccentPalette.rehue(entry.ref.base, registry.accentId, registry.accentCustom)
				else entry.ref.base
			color = registry.accentContainerColor(object, property, entry.ref.themeToken, color)
			if entry.applied ~= color then
				Helpers.assign(object, property, color)
				registry.changed += 1
			end

			entry.applied, entry.accent = color, registry.accentKey
		end
	end
end

-- The exact same inputs give the same local guard result at every search step.
-- Batch them for this pass, keeping the layered contrast check live.
local function makeBatches(
	registry: Context.Context
): ({ Context.TintBatch }, { [Context.Binding]: Context.TintBatch })
	local batches: { Context.TintBatch } = {}
	local batchOf: { [Context.Binding]: Context.TintBatch } = {}
	local palettes: { [{ Tint.Guard }]: { [string]: Context.TintBatch } } = {}

	for _, row in registry.rows do
		for property, entry in row do
			local ref = entry.ref
			if not (Helpers.allowed :: { [string]: boolean })[ref.themeToken] then
				continue
			end

			local requirements = ref.guards
				or (
					if Helpers.isSeparatorRule(property, ref.themeToken)
						then Helpers.emptyGuards
						else Helpers.guards
				)
			local palette = palettes[requirements]
			if not palette then
				palette = {}
				palettes[requirements] = palette
			end

			local base = ref.base
			local key = string.pack("ddd", base.R, base.G, base.B)
			local existing: Context.TintBatch? = palette[key]
			local batch: Context.TintBatch = existing
				or { base = base, guards = requirements, entries = {}, color = base, violations = 0 }

			if not existing then
				palette[key] = batch
				table.insert(batches, batch)
			end

			table.insert(batch.entries, entry)
			batchOf[entry] = batch
		end
	end

	return batches, batchOf
end

-- Works out the colors for a part of the wanted tint.
local function tryTint(registry: Context.Context, batches: { Context.TintBatch }, limit: number)
	for _, batch in batches do
		local full = batch.entries[1].full
		local color: Color3, violations: number

		if
			limit == 1
			and full
			and full.setting == registry.setting
			and full.base == batch.base
			and registry.sameGuards(full.guards, batch.guards)
		then
			color, violations = full.color, full.baseline
		else
			local safe, _, baseline = Tint.safe(batch.base, registry.setting, batch.guards, limit)
			color, violations = safe, baseline

			if limit == 1 then
				local snapshot: { Tint.Guard } = {}

				for _, guard in batch.guards do
					table.insert(snapshot, table.clone(guard))
				end

				full = {
					setting = registry.setting,
					base = batch.base,
					guards = snapshot,
					color = color,
					baseline = violations,
				}
			end
		end

		batch.color, batch.violations = color, violations

		if limit == 1 then
			for _, entry in batch.entries do
				entry.full = full
			end
		end
	end
end

-- Paints the colors that were found.
local function paintBatches(registry: Context.Context, batchOf: { [Context.Binding]: Context.TintBatch })
	registry.visited, registry.changed = 0, 0

	for instance, row in registry.rows do
		for property, entry in row do
			local batch = batchOf[entry]
			local color = if batch then batch.color else entry.ref.base
			entry.mint = color
			entry.baseline = if batch then batch.violations else 0
			if AccentPalette.isFamily(entry.ref.base) then
				color = AccentPalette.rehue(color, registry.accentId, registry.accentCustom)
			end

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

-- Creates reconcile.
function Reconciling.create(registry: Context.Context)
	local appearance = registry.appearance

	registry.reconcile = function()
		if registry.closed or not registry.dirty then
			if appearance then
				appearance.flush()
			end

			return
		end

		registry.dirty = false

		forgetForeign(registry)

		if registry.colors then
			paintPalette(registry, registry.colors)

			if appearance then
				appearance.flush()
			end

			return
		end

		if registry.setting.preset == "Slate" then
			paintSlate(registry)

			if appearance then
				appearance.flush()
			end

			return
		end

		local batches, batchOf = makeBatches(registry)

		local valid = Contrast.new(registry.root, function(instance, baseline)
			local row = registry.rows[instance]
			local entry = if row then row.BackgroundColor3 else nil
			if not entry then
				return instance.BackgroundColor3
			end

			local batch: Context.TintBatch? = if baseline then nil else batchOf[entry]
			return if batch then batch.color else entry.ref.base
		end, function(instance)
			-- ThemeInk deliberately keeps unavailable controls at 45% opacity.
			-- Use the disabled contrast floor instead of retinting the whole panel.
			if instance:GetAttribute("PFXDisabledInk") == true then
				return 2
			end

			return registry.textMinimums[instance] or 4.5
		end)

		tryTint(registry, batches, 1)
		registry.amount = 1

		if not valid() then
			local low, high = 0, 1

			for _ = 1, 16 do
				local middle = (low + high) / 2
				tryTint(registry, batches, middle)

				if valid() then
					low = middle
				else
					high = middle
				end
			end

			registry.amount = low
			tryTint(registry, batches, registry.amount)
		end

		paintBatches(registry, batchOf)

		if appearance then
			appearance.flush()
		end
	end
end

return Reconciling
