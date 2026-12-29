--!strict
local Tint = require(script.Parent.Parent.editor.ThemeTint)
local ThemeTokens = require(script.Parent.ThemeTokens)

local Palette = {}
Palette.light = ThemeTokens.lightRoles

type Ink = { base: Color3, applied: Color3?, role: string?, link: RBXScriptConnection? }
export type Colors = { [string]: Color3 }
export type Port = { read: () -> Colors, listen: (() -> ()) -> RBXScriptConnection }

local roles = {
	text = "MainText",
	background = "MainBackground",
	canvas = "MainBackground",
	lifeSamples = "InputFieldBackground",
	panel = "Titlebar",
	timelineBg = "MainBackground",
	cardFill = "Titlebar",
	cardBg = "Titlebar",
	streamBlockBg = "Titlebar",
	burstBlockBg = "Titlebar",
	insetField = "InputFieldBackground",
	border = "PFXBorder",
	divider = "PFXBorder",
	menuDivider = "PFXBorder",
	chipStroke = "PFXBorder",
	streamBlockStroke = "PFXBorder",
	burstBlockStroke = "PFXBorder",
	footerLine = "PFXBorder",
	segFill = "PFXButton",
	buttonFill = "PFXButton",
	modeBtnFill = "PFXButton",
	menuFill = "Titlebar",
	presetRowHover = "PFXButton",
	grid = "Border",
	buttonHover = "PFXButton",
	presetMorePressed = "PFXButton",
	presetSubMenu = "Titlebar",
	presetMissingPicture = "InputFieldBackground",
	presetQuietPlusHover = "PFXButton",
	checkerLight = "PFXCheckerLight",
	checkerDark = "PFXCheckerDark",
}

function Palette.role(token: string): string
	return roles[token] or token
end

function Palette.surface(colors: Colors, token: string, base: Color3): Color3
	return colors[roles[token] or token] or base
end

function Palette.selection(): Colors
	local theme = settings().Studio.Theme

	return {
		PFXSelectionFill = theme:GetColor(
			Enum.StudioStyleGuideColor.Item,
			Enum.StudioStyleGuideModifier.Selected
		),
		PFXSelectionStroke = theme:GetColor(
			Enum.StudioStyleGuideColor.InputFieldBorder,
			Enum.StudioStyleGuideModifier.Selected
		),
		PFXSelectionText = theme:GetColor(
			Enum.StudioStyleGuideColor.MainText,
			Enum.StudioStyleGuideModifier.Selected
		),
	}
end

function Palette.highlight(colors: Colors, active: boolean): Colors
	if not active or not colors.PFXSelectionFill or not colors.PFXSelectionStroke then
		return colors
	end

	local result = table.clone(colors)
	result.accent, result.selectedStroke, result.selStroke =
		colors.PFXSelectionStroke, colors.PFXSelectionStroke, colors.PFXSelectionStroke
	result.selection, result.replay = colors.PFXSelectionFill, colors.PFXSelectionFill
	result.onAccent, result.primaryText = colors.PFXSelectionText, colors.PFXSelectionText
	result.PFXStudioHighlight = colors.PFXSelectionStroke

	return result
end

function Palette.controls(colors: Colors): Colors
	colors.PFXBorder = if Tint.contrast(colors.Border, colors.Titlebar) < 1.35
		then colors.Titlebar:Lerp(colors.MainText, 0.20)
		else colors.Border

	colors.PFXButton = if Tint.contrast(colors.Button, colors.Titlebar) < 1.12
		then colors.Titlebar:Lerp(colors.MainText, 0.08)
		else colors.Button
	local well = colors.InputFieldBackground
	local lightTheme = 0.2126 * well.R + 0.7152 * well.G + 0.0722 * well.B > 0.5
	colors.PFXCheckerLight = well:Lerp(colors.MainText, if lightTheme then 0.05 else 0.09)
	colors.PFXCheckerDark = well:Lerp(colors.MainText, if lightTheme then 0.15 else 0.02)

	return colors
end

function Palette.contrastColors(
	color: Color3,
	backgrounds: { Color3 },
	minimum: number,
	transparency: number
): Color3
	local function ratio(value: Color3): number
		local result = math.huge

		for _, background in backgrounds do
			result =
				math.min(result, Tint.contrast(Tint.composite(value, background, transparency), background))
		end

		return result
	end

	if ratio(color) >= minimum then
		return color
	end

	local black, white = ThemeTokens.dark.black, ThemeTokens.dark.white
	local endpoint = if ratio(white) >= ratio(black) then white else black
	local low, high = 0, 1

	for _ = 1, 12 do
		local mid = (low + high) / 2
		if ratio(color:Lerp(endpoint, mid)) >= minimum then
			high = mid
		else
			low = mid
		end
	end

	return color:Lerp(endpoint, high)
end

function Palette.native(): Port
	local studio = settings().Studio

	return {
		read = function()
			local theme = studio.Theme
			local colors: Colors = {}

			for _, id in
				{
					"MainBackground",
					"Titlebar",
					"InputFieldBackground",
					"Border",
					"MainText",
					"SubText",
					"Button",
					"ButtonText",
					"ScrollBar",
				}
			do
				colors[id] = theme:GetColor(
					(Enum.StudioStyleGuideColor :: any)[id],
					Enum.StudioStyleGuideModifier.Default
				)
			end

			for key, color in Palette.selection() do
				colors[key] = color
			end

			return Palette.controls(colors)
		end,

		listen = function(callback)
			return studio.ThemeChanged:Connect(callback)
		end,
	}
end

-- Remember the authored color while a live native palette owns the visible ink.
-- Semantic curve/key colors, authored swatches and the PFX accent keep their own roles.
local ink: { [string]: string } = {
	ebeff4 = "MainText",
	a6b2c2 = "SubText",
	["798595"] = "SubText",
	e8ecf2 = "MainText",
	["8b95a7"] = "SubText",
	["7f8796"] = "SubText",
	bff3e6 = "MainText",
	c9d2de = "MainText",
}

function Palette.text(root: Instance, initial: Colors)
	local colors = initial
	local entries: { [Instance]: Ink } = {}
	local closed = false

	local function paint(object: Instance)
		local row = entries[object]
		if not row then
			return
		end

		local target: any = object
		local actual = target.TextColor3
		if actual ~= row.applied then
			row.base = actual
			row.role = ink[string.lower(actual:ToHex())]
			if row.role == "MainText" and object:IsA("TextButton") then
				row.role = "ButtonText"
			end
		end

		local resolved = if row.role then colors[row.role] or row.base else row.base
		row.applied = resolved

		if actual ~= resolved then
			target.TextColor3 = resolved
		end
	end

	local function add(object: Instance)
		if
			entries[object]
			or not (object:IsA("TextLabel") or object:IsA("TextButton") or object:IsA("TextBox"))
		then
			return
		end

		local row: Ink = { base = (object :: any).TextColor3, applied = nil, role = nil, link = nil }
		entries[object] = row
		paint(object)

		row.link = object:GetPropertyChangedSignal("TextColor3"):Connect(function()
			paint(object)
		end)
	end

	local function remove(object: Instance)
		local row = entries[object]
		if not row then
			return
		end

		entries[object] = nil

		if row.link then
			row.link:Disconnect()
		end

		if row.applied and (object :: any).TextColor3 == row.applied then
			(object :: any).TextColor3 = row.base
		end
	end

	local added = root.DescendantAdded:Connect(function(object)
		if not closed then
			add(object)
		end
	end)

	local removed = root.DescendantRemoving:Connect(remove)

	for _, object in root:GetDescendants() do
		add(object)
	end

	return {
		update = function(nextColors: Colors)
			colors = nextColors

			for object in entries do
				paint(object)
			end
		end,

		close = function()
			closed = true
			added:Disconnect()
			removed:Disconnect()

			for object in entries do
				remove(object)
			end
		end,
	}
end

return Palette
