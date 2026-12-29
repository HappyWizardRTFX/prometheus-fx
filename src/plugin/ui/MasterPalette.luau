--!strict
-- One role adapter for the sealed examples and Ring masters.
local Gui = require(script.Parent.Gui)
local LightPalette = require(script.Parent.LightPalette)
local Tokens = require(script.Parent.DesignTokens).colors
local Palette = require(script.Parent.StudioPalette)

local Master = {}
local classicGraphic =
	{ canvas = true, grid = true, curve = true, key = true, sel = true, env = true, envedge = true }

local roles = {
	panel = "panel",
	panel2 = "cardFill",
	canvas = "canvas",
	border = "border",
	grid = "grid",
	curve = "curve",
	key = "key",
	sel = "selectedStroke",
	selfill = "selection",
	text = "MainText",
	muted = "SubText",
	btn = "buttonFill",
	btnpress = "buttonFill",
	accentfill = "selection",
	onaccent = "onAccent",
	field = "insetField",
	keyfill = "selection",
	keyline = "selectedStroke",
	keytext = "onAccent",
	chip = "buttonFill",
	chipline = "border",
	env = "curve",
	envedge = "curve",
	particle = "curve",
	emitter = "accent",
}

local bases = {
	sel = Gui.colors.accent,
	keyline = Gui.colors.accent,
	emitter = Gui.colors.accent,
	selfill = Tokens.selFill,
	keyfill = Tokens.selFill,
	accentfill = Tokens.selFill,
	keytext = Gui.colors.onAccent,
	onaccent = Gui.colors.onAccent,
}

function Master.new(parent: Frame, prefs: any)
	local root = Gui.frame(parent, { Name = "RolePalette", Visible = false, BackgroundTransparency = 1 })
	local swatches: { [string]: Frame } = {}

	local function styleName(): string
		return if prefs.themeMode == "Light"
			then "t-light"
			elseif prefs.themeMode == "Studio" and prefs.accent == "Studio" then "t-classic"
			else "t-dark"
	end

	local function resolve(role: string, base: Color3): Color3
		if role == "texture-arrow" then
			return if prefs.themeMode == "Light" and prefs.lightBrightness == "White"
				then LightPalette.textureExampleArrow
				else base
		end

		-- The Studio-classic graph is the owner's explicit fixed-palette exception.
		-- Preserve each master's own graph colours, including miniature artwork.
		if
			prefs.themeMode == "Studio"
			and prefs.accent == "Studio"
			and (classicGraphic :: { [string]: boolean })[role]
		then
			return base
		end

		local token = (roles :: { [string]: string })[role]
		if not token then
			return base
		end

		local swatch = swatches[role]
		if not swatch then
			swatch = Gui.frame(root, { Name = role, BackgroundTransparency = 0 })
			swatches[role] = swatch
		end

		Gui.paint(swatch, "BackgroundColor3", Gui.tint(token, (bases :: { [string]: Color3 })[role] or base))

		if role == "keytext" or role == "onaccent" then
			local fill = resolve(if role == "keytext" then "keyfill" else "accentfill", Tokens.selFill)
			Gui.paint(
				swatch,
				"BackgroundColor3",
				Palette.contrastColors(swatch.BackgroundColor3, { fill }, 4.5, 0)
			)
		end

		return swatch.BackgroundColor3
	end

	return { styleName = styleName, resolve = resolve }
end

return Master
