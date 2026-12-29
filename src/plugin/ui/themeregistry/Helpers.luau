--!strict
-- Small functions that several of these parts use.
local DarkInk = require(script.Parent.Parent.ThemeTokens).dark
local Tint = require(script.Parent.Parent.Parent.editor.ThemeTint)
local Context = require(script.Parent.Context)

local Helpers = {}

Helpers.owners = (setmetatable({}, { __mode = "k" }) :: any) :: { [Instance]: Context.Controller }

Helpers.allowed = table.freeze({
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

Helpers.accentTokens = table.freeze({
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

Helpers.guards = {
	{ color = DarkInk.text, minimum = 4.5 },
	{ color = DarkInk.muted, minimum = 3 },
	{ color = DarkInk.dim, minimum = 3 },
} :: { Tint.Guard }

Helpers.emptyGuards = {} :: { Tint.Guard }

function Helpers.isSeparatorRule(property: string, token: string): boolean
	return property == "Color" or token == "divider" or token == "menuDivider" or token == "footerLine"
end

function Helpers.assign(instance: Instance, property: string, color: Color3)
	local target: any = instance
	target[property] = color
end

return Helpers
