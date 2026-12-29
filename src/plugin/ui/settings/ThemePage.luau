--!strict
-- The Theme page: theme, grid, colors and the look of new effects.
local Gui = require(script.Parent.Parent.Gui)
local Cards = require(script.Parent.Parent.SettingsCards)
local Tooltip = require(script.Parent.Parent.Tooltip)
local Tokens = require(script.Parent.Parent.DesignTokens)
local NewEffects = require(script.Parent.Parent.Parent.editor.NewEffectDefaults)
local TintCard = require(script.Parent.Parent.TintCard)
local AccentCard = require(script.Parent.Parent.AccentCard)
local AccentPalette = require(script.Parent.Parent.AccentPalette)
local ThemeChoices = require(script.Parent.Parent.ThemeChoices)
local LightBrightness = require(script.Parent.Parent.LightBrightness)
local Context = require(script.Parent.Context)

local ThemePage = {}

-- Theme, brightness, grid and colors.
function ThemePage.create(window: Context.Context)
	local scope = window.scope
	local prefs = window.prefs
	local action = window.action
	local input = window.input
	local card = window.card
	local invoke = window.invoke

	local modeCard = card("Theme", "ThemeMode", 96)
	window.modeCard = modeCard
	Cards.label(modeCard, "Theme", 5)

	window.appearance = ThemeChoices.modes(modeCard, scope, function(value)
		invoke("ThemeMode", value)
	end, function()
		return prefs.lightBrightness
	end, function()
		return prefs.accent
	end, function()
		return prefs.accentCustom
	end)

	window.brightness = LightBrightness.new(modeCard, scope, function()
		return prefs.lightBrightness
	end, function(value, commit)
		return invoke("LightBrightness", { value = value, commit = commit })
	end, function()
		return AccentPalette.normalize(prefs.accent), prefs.accentCustom
	end)

	local envelopeCard = card("Theme", "EnvelopeFill", 66)
	Cards.label(envelopeCard, "Envelope fill", 4)
	window.examples.register("EnvelopeFill", envelopeCard, false)

	window.envelopeChoices = Cards.choices(
		envelopeCard,
		scope,
		"EnvelopeFill",
		{
			{ "Default", "Theme default" },
			{ "Filled", "Filled" },
			{ "Outline", "Outline" },
		},
		30,
		function(value)
			return invoke("EnvelopeFill", value)
		end
	)

	local gridCard = card("Theme", "GridStyle", 66)
	Cards.label(gridCard, "Curve grid", 4)

	window.gridChoices = Cards.choices(
		gridCard,
		scope,
		"GridStyle",
		{
			{ "Open", "Open" },
			{ "Rulers", "Rulers" },
			{ "Original", "Original" },
		},
		30,
		function(value)
			return invoke("GridStyle", value)
		end
	)

	local tintRoot = card("Theme", "PanelColor", 94)
	window.tint = TintCard.new(tintRoot, scope, function()
		return prefs.themeTint
	end, function(value)
		return invoke("ThemeTint", value)
	end, function(value)
		return action("ThemeTint", value) ~= false
	end, input)

	local accentRoot = card("Theme", "AccentColor", 94)
	window.accent = AccentCard.new(accentRoot, scope, function()
		return prefs.accent
	end, function(value)
		return invoke("Accent", value)
	end, function()
		return prefs.accentCustom
	end, function(value)
		return invoke("AccentCustom", value)
	end, function(value)
		return action("AccentCustom", value) ~= false
	end, input)
end

-- The texture of new effects.
function ThemePage.createNewEffects(window: Context.Context)
	local scope = window.scope

	local newEffects = window.card("Theme", "NewEffects", 116)
	window.newEffects = newEffects
	Cards.label(newEffects, "Texture for new effects", 6)
	local textureButtons: { [string]: TextButton } = {}
	window.textureButtons = textureButtons
	local textureStrokes: { [string]: UIStroke } = {}
	window.textureStrokes = textureStrokes
	local textureLabels: { TextLabel } = {}
	window.textureLabels = textureLabels

	for i, option in NewEffects.options do
		local button = Gui.button(newEffects, "", {
			Name = "TextureChoice" .. i,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new((i - 0.5) / #NewEffects.options, 0, 0, 34),
			Size = UDim2.fromOffset(40, 40),
			BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
			ZIndex = 93,
		})

		Tooltip.attach(
			button,
			"Default texture: " .. option.label .. " — Use this picture when creating new effects.",
			scope
		)

		local image = Instance.new("ImageLabel")
		image.Name, image.BackgroundTransparency, image.BorderSizePixel = "Thumbnail", 1, 0
		image.Position, image.Size = UDim2.fromOffset(2, 2), UDim2.new(1, -4, 1, -4)
		image.Image, image.ScaleType, image.ZIndex, image.Interactable =
			option.texture, Enum.ScaleType.Fit, 94, false
		image.Parent = button

		Gui.corner(image, 4)
		local stroke = Gui.stroke(button, Gui.tint("selStroke", Tokens.colors.selStroke, nil, true))
		stroke.Enabled = false

		local caption = Gui.label(newEffects, {
			Text = option.label,
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.new((i - 0.5) / #NewEffects.options, 0, 0, 78),
			Size = UDim2.fromOffset(44, 12),
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextColor3 = Gui.colors.muted,
			TextMinimum = 3,
			ZIndex = 93,
		})
		caption.Name = "TextureLabel" .. i
		caption.TextTruncate = Enum.TextTruncate.AtEnd

		textureLabels[i] = caption
		textureButtons[option.texture], textureStrokes[option.texture] = button, stroke

		scope:track(button.Activated:Connect(function()
			window.invoke("NewEffectTexture", option.texture)
		end))
	end

	local newHelp = Cards.label(newEffects, "New effects start with Rate 10 and this texture.", 94, 16)
	window.newHelp = newHelp
	newHelp.TextSize, newHelp.TextColor3 = 10, Gui.colors.dim
	Gui.textMinimum(newHelp, 3)
end

return ThemePage
