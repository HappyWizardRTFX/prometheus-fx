--!strict
local DarkInk = require(script.Parent.ThemeTokens).dark
local Tint = require(script.Parent.Parent.editor.ThemeTint)
local Defaults = require(script.Parent.Parent.editor.NewEffectDefaults)
local Contrast = require(script.Parent.ThemeContrast)
local StudioPalette = require(script.Parent.StudioPalette)
local ThemeInk = require(script.Parent.ThemeInk)
local LightPalette = require(script.Parent.LightPalette)
local AccentPalette = require(script.Parent.AccentPalette)
local Registry = {}
export type ColorRef = { themeToken: string, base: Color3, guards: { Tint.Guard }?, authored: boolean? }
type FullTint = {
	setting: Defaults.Tint,
	base: Color3,
	guards: { Tint.Guard },
	color: Color3,
	baseline: number,
}
type Binding = {
	ref: ColorRef,
	applied: Color3,
	mint: Color3,
	baseline: number,
	accent: string,
	full: FullTint?,
}
type TintBatch = {
	base: Color3,
	guards: { Tint.Guard },
	entries: { Binding },
	color: Color3,
	violations: number,
}

export type Controller = {
	changed: RBXScriptSignal,
	paint: (Instance, string, Color3 | ColorRef) -> (),
	textMinimum: (Instance, number) -> (),
	setTint: (Defaults.Tint) -> (),
	setMode: (string) -> (),
	setAccent: (string, Defaults.Tint?) -> (),
	setLightBrightness: (string) -> (),
	mode: () -> string,
	accentColor: () -> Color3,
	close: () -> (),
	invalidate: () -> (),
	reconcile: () -> (),
	stats: (
	) -> {
		entries: number,
		objects: number,
		visited: number,
		changed: number,
		baselineViolations: number,
		tintAmount: number,
		tintRechecks: number,
		pendingTintRecheck: boolean,
		droppedBindings: { any },
	},
}
local owners: { [Instance]: Controller } = setmetatable({}, { __mode = "k" }) :: any
local allowed = table.freeze({
	background = true,
	panel = true,
	canvas = true,
	lifeSamples = true,
	border = true,
	divider = true,
	menuDivider = true,
	chipStroke = true,
	insetField = true,
	segFill = true,
	cardFill = true,
	cardBg = true,
	modeBtnFill = true,
	streamBlockBg = true,
	burstBlockBg = true,
	burstBlockStroke = true,
	streamBlockStroke = true,
	timelineBg = true,
	footerLine = true,
	buttonFill = true,
	menuFill = true,
	presetRowHover = true,
	presetMorePressed = true,
	presetSubMenu = true,
	presetMissingPicture = true,
	presetQuietPlusHover = true,
})
local accentTokens = table.freeze({
	text = true,
	accent = true,
	selectedStroke = true,
	selection = true,
	selStroke = true,
	primaryText = true,
	replay = true,
	textureSelection = true,
	chanceA = true,
	onAccent = true,
})
Registry.allowed = allowed
Registry.accentTokens = accentTokens
local guards: { Tint.Guard } = {
	{ color = DarkInk.text, minimum = 4.5 },
	{ color = DarkInk.muted, minimum = 3 },
	{ color = DarkInk.dim, minimum = 3 },
}
local emptyGuards: { Tint.Guard } = {}
local function isSeparatorRule(property: string, token: string): boolean
	return property == "Color" or token == "divider" or token == "menuDivider" or token == "footerLine"
end
local function assign(instance: Instance, property: string, color: Color3)
	local target: any = instance
	target[property] = color
end
function Registry.ref(
	token: string,
	base: Color3,
	requirements: { Tint.Guard }?,
	authored: boolean?
): ColorRef
	assert(
		(allowed :: { [string]: boolean })[token]
			or StudioPalette.light[token]
			or (accentTokens :: { [string]: boolean })[token],
		"Unknown theme token: " .. token
	)
	return { themeToken = token, base = base, guards = requirements, authored = authored }
end
local function find(object: Instance): Controller?
	local current: Instance? = object
	while current do
		local owner = owners[current]
		if owner then
			return owner
		end
		current = current.Parent
	end
	return nil
end
function Registry.paint(object: Instance, property: string, value: Color3 | ColorRef)
	local owner = find(object)
	if owner then
		owner.paint(object, property, value)
	else
		assign(
			object,
			property,
			if typeof(value) == "Color3" then value :: Color3 else (value :: ColorRef).base
		)
	end
end
function Registry.invalidate(object: Instance, mode: string?)
	local owner = find(object)
	if owner and (not mode or owner.mode() == mode) then
		owner.invalidate()
	end
end
function Registry.textMinimum(object: Instance, minimum: number)
	assert(minimum == 3 or minimum == 4.5, "Text contrast policy must be 3 or 4.5")
	local owner = find(object)
	if owner then
		owner.textMinimum(object, minimum)
	end
end
function Registry.diagnostics(object: Instance): any
	local owner = find(object)
	return if owner then owner.stats() else nil
end
function Registry.observe(object: Instance, callback: () -> ()): RBXScriptConnection?
	local owner = find(object)
	return if owner then owner.changed:Connect(callback) else nil
end
function Registry.highlight(object: Instance): Color3
	local owner = find(object)
	return if owner then owner.accentColor() else DarkInk.accent
end
function Registry.new(
	root: Instance,
	initial: Defaults.Tint,
	studioPort: StudioPalette.Port?,
	absoluteContrast: boolean?
): Controller
	assert(not owners[root], "Theme root already has an owner")
	local setting = Defaults.tint(initial)
	-- A native parent retains the object, not its Lua wrapper in a weak-key table.
	-- Keep live bindings until the descendant actually leaves this theme root.
	local rows: { [Instance]: { [string]: Binding } } = {}
	local textMinimums: { [Instance]: number } = {}
	local accentId: AccentPalette.Id = "Mint"
	local accentCustom = AccentPalette.custom(nil)
	local accentKey = AccentPalette.key(accentId, accentCustom)
	local mode = "Dark"
	local lightBrightness: LightPalette.Step = "Soft"
	local lightTintCache: { [string]: Color3 } = {}
	local colors: StudioPalette.Colors? = nil
	local studioColors: StudioPalette.Colors? = nil
	local inks: typeof(StudioPalette.text(root, {}))? = nil
	local signal: RBXScriptConnection? = nil
	local closed = false
	local themeChanged = Instance.new("BindableEvent")
	local dirty, amount = true, 1
	local reconcile: () -> ()
	local tintRecheck: thread? = nil
	local tintRechecks = 0
	local appearance = if absoluteContrast
		then ThemeInk.new(root, function()
			-- A reduced tint was solved against the preceding ink. Re-evaluate once
			-- accessible text has painted; full tint needs no recovery work.
			if closed or colors or setting.preset == "Slate" or amount == 1 then
				return
			end
			dirty = true
			if not tintRecheck then
				tintRecheck = task.defer(function()
					tintRecheck = nil
					if not closed then
						tintRechecks += 1
						reconcile()
					end
				end)
			end
		end)
		else nil
	local visited, changed = 0, 0
	local droppedBindings: { any } = {}
	local lastStudioHighlight: Color3? = nil
	local syncedAccent: Defaults.Tint? = nil
	local contrastCache: { [string]: Color3 }? = nil
	local function rehue(color: Color3, base: Color3, token: string): Color3
		if
			not AccentPalette.isFamily(base)
			and not (
				mode == "Studio"
				and (accentTokens :: { [string]: boolean })[token]
				and AccentPalette.isFamily(color)
			)
		then
			return color
		end
		if mode == "Studio" and accentId == "Studio" and colors and colors.PFXStudioHighlight then
			if not AccentPalette.isFamily(color) then
				return color
			end
			local highlight = colors.PFXStudioHighlight
			if lastStudioHighlight ~= highlight then
				lastStudioHighlight = highlight
				syncedAccent =
					Defaults.tint({ preset = "Custom", hue = highlight:ToHSV() * 360, strength = "Medium" })
			end
			return AccentPalette.rehue(color, "Custom", syncedAccent)
		end
		return AccentPalette.rehue(color, accentId, accentCustom)
	end
	local function background(node: Instance?): Color3
		if not node then
			return DarkInk.black
		end
		if node:IsA("GuiObject") and node.BackgroundTransparency == 0 then
			return node.BackgroundColor3
		end
		local under = background(node.Parent)
		return if node:IsA("GuiObject")
			then Tint.composite(node.BackgroundColor3, under, node.BackgroundTransparency)
			else under
	end
	local function nativeControlColor(
		instance: Instance,
		property: string,
		token: string,
		color: Color3,
		requirements: { Tint.Guard }?
	): Color3
		if mode ~= "Studio" then
			return color
		end
		local minimum: number? = nil
		local alpha = 0
		local under: Color3? = nil
		local backgrounds: { Color3 }? = nil
		local separator = token == "divider" or token == "menuDivider" or token == "footerLine"
		-- A panel-colored stroke masks the underlying track.
		if property == "Color" and instance:IsA("UIStroke") and token ~= "panel" then
			local parent = instance.Parent
			if parent and parent:IsA("GuiObject") and instance.Transparency < 1 then
				minimum, alpha = 1.35, instance.Transparency
				under = background(
					if instance.BorderStrokePosition == Enum.BorderStrokePosition.Inner
						then parent
						else parent.Parent
				)
				local layers: { Color3 } = { background(parent) }
				if colors and colors.PFXButton then
					table.insert(layers, colors.PFXButton)
				end
				for _, guard in ipairs(requirements or emptyGuards) do
					table.insert(layers, guard.color)
				end
				backgrounds = layers
			end
		elseif property == "BackgroundColor3" and instance:IsA("GuiObject") then
			if
				instance:IsA("GuiButton")
				or instance:IsA("TextBox")
				or instance:GetAttribute("PFXControlKind") == "Knob"
			then
				minimum = 1.12
			elseif separator then
				minimum = 1.35
			end
			alpha = instance.BackgroundTransparency
			if minimum and alpha < 1 then
				under = background(instance.Parent)
			end
		end
		if minimum and under then
			local layers: { Color3 } = backgrounds or {}
			table.insert(layers, under)
			local cache = contrastCache
			if cache then
				local key = string.pack("ddddd", color.R, color.G, color.B, minimum, alpha)
				for _, layer in layers do
					key ..= string.pack("ddd", layer.R, layer.G, layer.B)
				end
				local existing = cache[key]
				if existing then
					return existing
				end
				local resolved = StudioPalette.contrastColors(color, layers, minimum, alpha)
				cache[key] = resolved
				return resolved
			end
			return StudioPalette.contrastColors(color, layers, minimum, alpha)
		end
		return color
	end
	local function accentContainerColor(
		instance: Instance,
		property: string,
		token: string,
		color: Color3
	): Color3
		if property ~= "BackgroundColor3" or token ~= "accent" then
			return color
		end
		local ink = if colors then colors.onAccent or DarkInk.onAccent else DarkInk.onAccent
		local layers: { number } = {}
		for _, child in instance:GetChildren() do
			local row = rows[child]
			local entry = if row then row.BackgroundColor3 else nil
			if entry and entry.ref.themeToken == "onAccent" and child:IsA("GuiObject") then
				table.insert(layers, child.BackgroundTransparency)
			end
		end
		if #layers == 0 then
			return color
		end
		local function ratio(fill: Color3): number
			local minimum = Tint.contrast(ink, fill)
			for _, alpha in layers do
				minimum = math.min(minimum, Tint.contrast(ink, Tint.composite(ink, fill, alpha)))
			end
			return minimum
		end
		if ratio(color) >= 4.5 then
			return color
		end
		local black, white = DarkInk.black, DarkInk.white
		local endpoint = if ratio(white) >= ratio(black) then white else black
		local low, high = 0, 1
		for _ = 1, 12 do
			local mid = (low + high) / 2
			if ratio(color:Lerp(endpoint, mid)) >= 4.5 then
				high = mid
			else
				low = mid
			end
		end
		return color:Lerp(endpoint, high)
	end
	local function sameGuards(a: { Tint.Guard }?, b: { Tint.Guard }?): boolean
		if a == b then
			return true
		end
		if not a or not b or #a ~= #b then
			return false
		end
		for i, guard in a do
			local other = b[i]
			if
				guard.color ~= other.color
				or guard.minimum ~= other.minimum
				or guard.transparency ~= other.transparency
			then
				return false
			end
		end
		return true
	end
	local function surface(palette: StudioPalette.Colors, ref: ColorRef, property: string): Color3
		local token, base = ref.themeToken, ref.base
		if
			palette.PFXStudioHighlight
			and token ~= "text"
			and (accentTokens :: { [string]: boolean })[token]
		then
			if token == "primaryText" or token == "onAccent" then
				return palette.PFXSelectionText or base
			end
			return if property == "BackgroundColor3"
					or token == "selection"
					or token == "replay"
				then palette.PFXSelectionFill
				else palette.PFXSelectionStroke
		end
		-- A4 raw-write provenance preserves the exact pre-accent Mint baseline.
		if ref.authored then
			return base
		end
		local role = if mode == "Light"
			then LightPalette.surfaceRole[token] or StudioPalette.role(token)
			else StudioPalette.role(token)
		local resolved = palette[role] or base
		if mode ~= "Light" or setting.preset == "Slate" or not (allowed :: { [string]: boolean })[token] then
			return resolved
		end
		local cached = lightTintCache[role]
		if not cached then
			cached = LightPalette.tint(resolved, role, setting.hue, setting.strength)
			lightTintCache[role] = cached
		end
		-- Guard the backdrop of explicitly translucent ink in its own role.
		-- The rest of the Light palette still uses the requested hue.
		for _, guard in ref.guards or emptyGuards do
			local transparency = guard.transparency
			if transparency then
				local baseline = Tint.contrast(Tint.composite(guard.color, resolved, transparency), resolved)
				local tinted = Tint.contrast(Tint.composite(guard.color, cached, transparency), cached)
				if tinted < math.min(guard.minimum, baseline) then
					return resolved
				end
			end
		end
		return cached
	end
	local function paint(object: Instance, property: string, value: Color3 | ColorRef)
		if typeof(value) == "Color3" then
			local row = rows[object]
			local previous = (object :: any)[property]
			if
				(row and row[property])
				or (not colors and setting.preset ~= "Slate" and previous ~= value)
			then
				dirty = true
			end
			if row then
				row[property] = nil
			end
			local color = value :: Color3
			if
				previous ~= color
				and not (appearance and appearance.ownsInk(object, property, color, previous))
			then
				assign(object, property, color)
			end
			return
		end
		assert(
			property == "BackgroundColor3" or property == "Color" or property == "ScrollBarImageColor3",
			"Only neutral surfaces, strokes and scrollbars may be tinted"
		)
		local ref = value :: ColorRef
		local row = rows[object] or {}
		local prior = row[property]
		if
			prior
			and prior.ref.themeToken == ref.themeToken
			and prior.ref.base == ref.base
			and prior.ref.authored == ref.authored
			and prior.accent == accentKey
			and sameGuards(prior.ref.guards, ref.guards)
			and (object :: any)[property] == prior.applied
		then
			return
		end
		local color, _, baseline = Tint.safe(
			ref.base,
			setting,
			ref.guards or (if isSeparatorRule(property, ref.themeToken) then emptyGuards else guards),
			amount
		)
		if not (allowed :: { [string]: boolean })[ref.themeToken] then
			color, baseline = ref.base, 0
		end
		if colors then
			color, baseline = surface(colors, ref, property), 0
		end
		local mint = color
		color = nativeControlColor(
			object,
			property,
			ref.themeToken,
			rehue(color, ref.base, ref.themeToken),
			ref.guards
		)
		color = accentContainerColor(object, property, ref.themeToken, color)
		row[property] = { ref = ref, applied = color, mint = mint, baseline = baseline, accent = accentKey }
		rows[object] = row
		assign(object, property, color)
		if (mode == "Studio" and property == "BackgroundColor3") or ref.themeToken == "onAccent" then
			dirty = true
		end
		if not colors and setting.preset ~= "Slate" and property == "BackgroundColor3" then
			-- Strokes do not participate in layered text/background contrast.
			dirty = true
		end
	end
	reconcile = function()
		if closed or not dirty then
			if appearance then
				appearance.flush()
			end
			return
		end
		dirty = false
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
							mode = mode,
							time = os.clock(),
						})
					end
					row[property] = nil
				end
			end
		end
		if colors then
			visited, changed = 0, 0
			-- Equal live inputs share the same contrast solve during this pass.
			-- Backgrounds are still read after each parent's final color.
			contrastCache = if mode == "Studio" then {} else nil
			local ordered: { Instance } = {}
			local depths: { [Instance]: number } = {}
			for instance in rows do
				table.insert(ordered, instance)
				if mode == "Studio" then
					local depth, cursor = 0, instance.Parent
					while cursor do
						depth += 1
						cursor = cursor.Parent
					end
					depths[instance] = depth
				end
			end
			if mode == "Studio" then
				table.sort(ordered, function(a, b)
					return depths[a] < depths[b]
				end)
			end
			for _, instance in ordered do
				local row = rows[instance]
				for property, entry in row do
					local color = surface(colors, entry.ref, property)
					entry.mint = color
					color = nativeControlColor(
						instance,
						property,
						entry.ref.themeToken,
						rehue(color, entry.ref.base, entry.ref.themeToken),
						entry.ref.guards
					)
					color = accentContainerColor(instance, property, entry.ref.themeToken, color)
					visited += 1
					if color ~= entry.applied then
						assign(instance, property, color)
						changed += 1
					end
					entry.applied, entry.baseline, entry.accent = color, 0, accentKey
				end
			end
			contrastCache = nil
			if appearance then
				appearance.flush()
			end
			return
		end
		-- Slate is the authored baseline; returning to it requires no relative-contrast search.
		if setting.preset == "Slate" then
			visited, changed, amount = 0, 0, 1
			for object, row in rows do
				for property, entry in row do
					visited += 1
					entry.mint = entry.ref.base
					local color = if AccentPalette.isFamily(entry.ref.base)
						then AccentPalette.rehue(entry.ref.base, accentId, accentCustom)
						else entry.ref.base
					color = accentContainerColor(object, property, entry.ref.themeToken, color)
					if entry.applied ~= color then
						assign(object, property, color)
						changed += 1
					end
					entry.applied, entry.accent = color, accentKey
				end
			end
			if appearance then
				appearance.flush()
			end
			return
		end

		-- The exact same inputs give the same local guard result at every search
		-- step. Batch them for this reconcile, keeping the layered contrast check live.
		local batches: { TintBatch } = {}
		local batchOf: { [Binding]: TintBatch } = {}
		local palettes: { [{ Tint.Guard }]: { [string]: TintBatch } } = {}
		for _, row in rows do
			for property, entry in row do
				local ref = entry.ref
				if not (allowed :: { [string]: boolean })[ref.themeToken] then
					continue
				end
				local requirements = ref.guards
					or (if isSeparatorRule(property, ref.themeToken) then emptyGuards else guards)
				local palette = palettes[requirements]
				if not palette then
					palette = {}
					palettes[requirements] = palette
				end
				local base = ref.base
				local key = string.pack("ddd", base.R, base.G, base.B)
				local existing: TintBatch? = palette[key]
				local batch: TintBatch = existing
					or { base = base, guards = requirements, entries = {}, color = base, violations = 0 }
				if not existing then
					palette[key] = batch
					table.insert(batches, batch)
				end
				table.insert(batch.entries, entry)
				batchOf[entry] = batch
			end
		end
		local valid = Contrast.new(root, function(instance, baseline)
			local row = rows[instance]
			local entry = if row then row.BackgroundColor3 else nil
			if not entry then
				return instance.BackgroundColor3
			end
			local batch: TintBatch? = if baseline then nil else batchOf[entry]
			return if batch then batch.color else entry.ref.base
		end, function(instance)
			-- ThemeInk deliberately keeps unavailable controls at 45% opacity.
			-- Use the disabled contrast floor instead of retinting the whole panel.
			if instance:GetAttribute("PFXDisabledInk") == true then
				return 2
			end
			return textMinimums[instance] or 4.5
		end)
		local function candidate(limit: number)
			for _, batch in batches do
				local full = batch.entries[1].full
				local color: Color3, violations: number
				if
					limit == 1
					and full
					and full.setting == setting
					and full.base == batch.base
					and sameGuards(full.guards, batch.guards)
				then
					color, violations = full.color, full.baseline
				else
					local safe, _, baseline = Tint.safe(batch.base, setting, batch.guards, limit)
					color, violations = safe, baseline
					if limit == 1 then
						local snapshot: { Tint.Guard } = {}
						for _, guard in batch.guards do
							table.insert(snapshot, table.clone(guard))
						end
						full = {
							setting = setting,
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
		candidate(1)
		amount = 1
		if not valid() then
			local low, high = 0, 1
			for _ = 1, 16 do
				local middle = (low + high) / 2
				candidate(middle)
				if valid() then
					low = middle
				else
					high = middle
				end
			end
			amount = low
			candidate(amount)
		end
		visited, changed = 0, 0
		for instance, row in rows do
			for property, entry in row do
				local batch = batchOf[entry]
				local color = if batch then batch.color else entry.ref.base
				entry.mint = color
				entry.baseline = if batch then batch.violations else 0
				if AccentPalette.isFamily(entry.ref.base) then
					color = AccentPalette.rehue(color, accentId, accentCustom)
				end
				color = accentContainerColor(instance, property, entry.ref.themeToken, color)
				visited += 1
				if color ~= entry.applied then
					assign(instance, property, color)
					changed += 1
				end
				entry.applied, entry.accent = color, accentKey
			end
		end
		if appearance then
			appearance.flush()
		end
	end
	local object: Controller
	object = {
		changed = themeChanged.Event,
		paint = paint,
		textMinimum = function(instance, minimum)
			if (textMinimums[instance] or 4.5) ~= minimum then
				textMinimums[instance] = minimum
				dirty = true
			end
		end,
		invalidate = function()
			dirty = true
		end,
		reconcile = reconcile,
		mode = function()
			return mode
		end,
		accentColor = function()
			if colors and colors.PFXStudioHighlight then
				return colors.PFXStudioHighlight
			end
			return AccentPalette.dot(accentId, mode == "Light", accentCustom, lightBrightness)
		end,
		setMode = function(nextMode)
			if
				closed
				or nextMode == mode
				or (nextMode ~= "Dark" and nextMode ~= "Studio" and nextMode ~= "Light")
			then
				return
			end
			if signal then
				signal:Disconnect()
				signal = nil
			end
			if inks then
				inks.close()
				inks = nil
			end
			mode, colors = nextMode, nil
			studioColors = nil
			lightTintCache = {}
			if nextMode == "Studio" then
				local port = studioPort or StudioPalette.native()
				local function refresh()
					if closed or mode ~= "Studio" then
						return
					end
					local rawColors = port.read()
					studioColors = rawColors
					local current = StudioPalette.highlight(rawColors, accentId == "Studio")
					colors = current
					if appearance then
						appearance.update(current)
					elseif inks then
						inks.update(current)
					else
						inks = StudioPalette.text(root, current)
					end
					dirty = true
					reconcile()
					themeChanged:Fire()
				end
				signal = port.listen(refresh)
				refresh()
			elseif nextMode == "Light" then
				local current = LightPalette.roles(lightBrightness)
				colors = current
				if appearance then
					appearance.update(current, lightBrightness)
				else
					inks = StudioPalette.text(root, current)
				end
				dirty = true
				reconcile()
			else
				if appearance then
					appearance.update(nil)
				end
				dirty = true
				reconcile()
			end
			themeChanged:Fire()
		end,
		setLightBrightness = function(step)
			local nextStep = LightPalette.normalizeStep(step)
			if closed or lightBrightness == nextStep then
				return
			end
			lightBrightness = nextStep :: LightPalette.Step
			lightTintCache = {}
			if mode == "Light" then
				local current = LightPalette.roles(lightBrightness)
				colors = current
				if appearance then
					appearance.update(current, lightBrightness)
				elseif inks then
					inks.update(current)
				end
				dirty = true
			end
			themeChanged:Fire()
		end,
		setAccent = function(value, custom)
			local nextId: AccentPalette.Id = AccentPalette.normalize(value)
			local nextCustom = AccentPalette.custom(custom)
			local nextKey = AccentPalette.key(nextId, nextCustom)
			if closed or accentKey == nextKey then
				return
			end
			-- Finish pending surface work before changing ink. Accent alone must not
			-- repeat the neutral Tint search against ink from the preceding hue.
			reconcile()
			local nativeTransition = mode == "Studio" and (accentId == "Studio" or nextId == "Studio")
			accentId, accentCustom, accentKey = nextId, nextCustom, nextKey
			if nativeTransition and studioColors then
				local current = StudioPalette.highlight(studioColors, nextId == "Studio")
				colors = current
				if appearance then
					appearance.setAccent(nextId, nextCustom)
					appearance.update(current)
				elseif inks then
					inks.update(current)
				end
				dirty = true
				reconcile()
				themeChanged:Fire()
				return
			end
			if mode == "Studio" then
				-- Contrast guards must see the new parent fill, as in a full theme change.
				if appearance then
					appearance.setAccent(nextId, nextCustom)
				end
				dirty = true
				reconcile()
				themeChanged:Fire()
				return
			end
			visited, changed = 0, 0
			for instance, row in rows do
				if not instance:IsDescendantOf(root) then
					rows[instance] = nil
					continue
				end
				for property, entry in row do
					-- Keep the same ownership boundary as full reconcile.
					if (instance :: any)[property] ~= entry.applied then
						row[property] = nil
						continue
					end
					local source = if mode == "Studio" and colors
						then surface(colors, entry.ref, property)
						else entry.mint
					local color = nativeControlColor(
						instance,
						property,
						entry.ref.themeToken,
						rehue(source, entry.ref.base, entry.ref.themeToken),
						entry.ref.guards
					)
					color = accentContainerColor(instance, property, entry.ref.themeToken, color)
					visited += 1
					if color ~= entry.applied then
						assign(instance, property, color)
						changed += 1
					end
					entry.applied, entry.accent = color, accentKey
				end
			end
			if appearance then
				appearance.setAccent(nextId, nextCustom)
				appearance.flush()
			end
			themeChanged:Fire()
		end,
		setTint = function(nextSetting)
			if closed then
				return
			end
			if
				setting.preset == nextSetting.preset
				and setting.hue == nextSetting.hue
				and setting.strength == nextSetting.strength
			then
				return
			end
			setting = Defaults.tint(nextSetting)
			lightTintCache = {}
			dirty = true
			reconcile()
			themeChanged:Fire()
		end,
		close = function()
			if closed then
				return
			end
			closed = true
			if tintRecheck then
				task.cancel(tintRecheck)
				tintRecheck = nil
			end
			themeChanged:Destroy()
			if appearance then
				appearance.close()
			end
			if signal then
				signal:Disconnect()
			end
			if inks then
				inks.close()
			end
			if owners[root] == object then
				owners[root] = nil
			end
			table.clear(rows)
			table.clear(textMinimums)
		end,
		stats = function()
			local entries, objects, violations = 0, 0, 0
			for instance, row in rows do
				if not instance:IsDescendantOf(root) then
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
				visited = visited,
				changed = changed,
				baselineViolations = violations,
				tintAmount = amount,
				tintRechecks = tintRechecks,
				pendingTintRecheck = tintRecheck ~= nil,
				droppedBindings = table.clone(droppedBindings),
			}
		end,
	}
	local removing = root.DescendantRemoving:Connect(function(descendant)
		rows[descendant], textMinimums[descendant] = nil, nil
	end)
	local close = object.close
	object.close = function()
		removing:Disconnect()
		close()
	end
	owners[root] = object
	return object
end
return Registry
