--!strict
-- Keeps text and controls readable on their background.
local DarkInk = require(script.Parent.Parent.ThemeTokens).dark
local Tint = require(script.Parent.Parent.Parent.editor.ThemeTint)
local Defaults = require(script.Parent.Parent.Parent.editor.NewEffectDefaults)
local StudioPalette = require(script.Parent.Parent.StudioPalette)
local LightPalette = require(script.Parent.Parent.LightPalette)
local AccentPalette = require(script.Parent.Parent.AccentPalette)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local ReadableColors = {}

-- Creates the functions that choose readable colors.
function ReadableColors.create(registry: Context.Context)
	local function rehue(color: Color3, base: Color3, token: string): Color3
		if
			not AccentPalette.isFamily(base)
			and not (
				registry.mode == "Studio"
				and (Helpers.accentTokens :: { [string]: boolean })[token]
				and AccentPalette.isFamily(color)
			)
		then
			return color
		end

		if
			registry.mode == "Studio"
			and registry.accentId == "Studio"
			and registry.colors
			and registry.colors.PFXStudioHighlight
		then
			if not AccentPalette.isFamily(color) then
				return color
			end

			local highlight = registry.colors.PFXStudioHighlight
			if registry.lastStudioHighlight ~= highlight then
				registry.lastStudioHighlight = highlight
				registry.syncedAccent =
					Defaults.tint({ preset = "Custom", hue = highlight:ToHSV() * 360, strength = "Medium" })
			end

			return AccentPalette.rehue(color, "Custom", registry.syncedAccent)
		end

		return AccentPalette.rehue(color, registry.accentId, registry.accentCustom)
	end
	registry.rehue = rehue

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
		if registry.mode ~= "Studio" then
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

				if registry.colors and registry.colors.PFXButton then
					table.insert(layers, registry.colors.PFXButton)
				end

				for _, guard in ipairs(requirements or Helpers.emptyGuards) do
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
			local cache = registry.contrastCache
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
	registry.nativeControlColor = nativeControlColor

	local function accentContainerColor(
		instance: Instance,
		property: string,
		token: string,
		color: Color3
	): Color3
		if property ~= "BackgroundColor3" or token ~= "accent" then
			return color
		end

		local ink = if registry.colors then registry.colors.onAccent or DarkInk.onAccent else DarkInk.onAccent
		local layers: { number } = {}

		for _, child in instance:GetChildren() do
			local row = registry.rows[child]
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
	registry.accentContainerColor = accentContainerColor
end

-- Creates surface.
function ReadableColors.createSurface(registry: Context.Context)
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
	registry.sameGuards = sameGuards

	local function surface(palette: StudioPalette.Colors, ref: Context.ColorRef, property: string): Color3
		local token, base = ref.themeToken, ref.base
		if
			palette.PFXStudioHighlight
			and token ~= "text"
			and (Helpers.accentTokens :: { [string]: boolean })[token]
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

		local role = if registry.mode == "Light"
			then LightPalette.surfaceRole[token] or StudioPalette.role(token)
			else StudioPalette.role(token)
		local resolved = palette[role] or base

		if
			registry.mode ~= "Light"
			or registry.setting.preset == "Slate"
			or not (Helpers.allowed :: { [string]: boolean })[token]
		then
			return resolved
		end

		local cached = registry.lightTintCache[role]
		if not cached then
			cached = LightPalette.tint(resolved, role, registry.setting.hue, registry.setting.strength)
			registry.lightTintCache[role] = cached
		end

		-- Guard the backdrop of explicitly translucent ink in its own role.
		-- The rest of the Light palette still uses the requested hue.
		for _, guard in ref.guards or Helpers.emptyGuards do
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
	registry.surface = surface
end

return ReadableColors
