--!strict
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Cards = require(script.Parent.SettingsCards)
local Studio = require(script.Parent.StudioPalette)
local Icons = require(script.Parent.Icons)
local Accent = require(script.Parent.AccentPalette)
local Light = require(script.Parent.LightPalette)
local Tooltip = require(script.Parent.Tooltip)
local Defaults = require(script.Parent.Parent.editor.NewEffectDefaults)

local Choices = {}
local modeHints: { [string]: string } = {
	Dark = "Dark — Classic dark editor look.",
	Studio = "Studio — Match your Roblox Studio dark or light theme.",
	Light = "Light — Bright paper look with Grey, Soft or White brightness.",
}

function Choices.modes(
	parent: Frame,
	scope: Scope.Scope,
	choose: (string) -> (),
	lightBrightness: (() -> Light.Step)?,
	accent: (() -> string)?,
	custom: (() -> Defaults.Tint)?
)
	local port = Studio.native()
	local samples: { [string]: { bg: Frame, surface: Frame, line: Frame, accent: Frame } } = {}
	local buttons: { [string]: TextButton } = {}
	local strokes: { [string]: UIStroke } = {}
	local lightLabel: TextLabel? = nil

	for i, name in { "Dark", "Studio", "Light" } do
		local b = Gui.button(parent, "", {
			Name = "Theme" .. name,
			Position = UDim2.new((i - 1) / 3, 5, 0, 30),
			Size = UDim2.new(1 / 3, -10, 0, 58),
			ZIndex = 93,
		})

		local sample = Gui.frame(b, {
			Name = "Preview",
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.new(1, -8, 0, 31),
			ZIndex = 94,
			Interactable = false,
		})
		sample:SetAttribute("PFXFixedPalette", true)

		local surface = Gui.frame(sample, {
			Name = "Panel",
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.new(1, -8, 1, -8),
			ZIndex = 95,
			Interactable = false,
		})

		local line = Gui.frame(surface, {
			Name = "TextSample",
			Position = UDim2.fromOffset(3, 4),
			Size = UDim2.new(0.58, 0, 0, 2),
			ZIndex = 96,
			Interactable = false,
		})

		local accentPreview = Gui.frame(surface, {
			Name = "Accent",
			Position = UDim2.fromOffset(3, 11),
			Size = UDim2.new(0.33, 0, 0, 6),
			BackgroundColor3 = Accent.dot("Mint", name == "Light"),
			ZIndex = 96,
			Interactable = false,
		})

		local label = Cards.label(b, name, 35, 20)
		label.TextXAlignment, label.TextSize = Enum.TextXAlignment.Center, 11

		if name == "Light" then
			lightLabel = label
			label.TextTruncate = Enum.TextTruncate.AtEnd
		end

		buttons[name], samples[name], strokes[name] =
			b,
			{ bg = sample, surface = surface, line = line, accent = accentPreview },
			Gui.stroke(b, Gui.tint("accent", Gui.colors.accent, nil, true), 2)

		scope:track(b.Activated:Connect(function()
			choose(name)
		end))

		Tooltip.attach(b, modeHints[name] or name, scope)
	end

	local function palette()
		local studio = port.read()
		local step = if lightBrightness then lightBrightness() else "Soft"
		local id = Accent.normalize(if accent then accent() else "Mint")
		local customColor = if custom then custom() else nil

		for name, s in samples do
			s.accent.BackgroundColor3 = Accent.dot(
				id :: Accent.Id,
				name == "Light",
				if name == "Light" then customColor else nil,
				step
			)

			local colors: { [string]: Color3 } = if name == "Studio"
				then studio
				else if name == "Light"
					then Light.roles(step)
					else {
						MainBackground = Gui.colors.background,
						Titlebar = Gui.colors.panel,
						MainText = Gui.colors.text,
					}

			s.bg.BackgroundColor3, s.surface.BackgroundColor3, s.line.BackgroundColor3 =
				colors.MainBackground,
				if name == "Light" then colors.PFXCard else colors.Titlebar,
				colors.MainText
		end
	end

	scope:track(port.listen(palette))
	palette()

	local shownAccent =
		Accent.key(Accent.normalize(if accent then accent() else "Mint"), if custom then custom() else nil)

	local shownStep = if lightBrightness then lightBrightness() else "Soft"

	return {
		buttons = buttons,

		render = function(active: string)
			local step = if lightBrightness then lightBrightness() else "Soft"
			local id = Accent.key(
				Accent.normalize(if accent then accent() else "Mint"),
				if custom then custom() else nil
			)
			if step ~= shownStep or id ~= shownAccent then
				shownStep, shownAccent = step, id
				palette()
			end

			local label = lightLabel
			if label then
				label.Text = if active == "Light" then "Light · " .. step else "Light"
			end

			for name, stroke in strokes do
				stroke.Enabled = name == active
				buttons[name]:SetAttribute("Selected", name == active)
			end
		end,
	}
end

function Choices.pins(parent: Frame, scope: Scope.Scope, choose: (string) -> ())
	local choices =
		Cards.choices(parent, scope, "PinHighlight", { { "Icon", "" }, { "Blue", "" } }, 32, choose)
	for id, b in choices.buttons do
		b.Size = UDim2.new(0.5, -12, 0, 43)
		local glyph = Icons.mount(
			b,
			if id == "Blue" then "Pin" else "PinOn",
			if id == "Blue" then Gui.colors.blue else Gui.colors.muted,
			16
		)
		glyph.Position = UDim2.new(0.5, 0, 0, 11)

		local label = Cards.label(b, if id == "Blue" then "Pin turns blue" else "Pin stands up", 21, 19)
		label.TextSize, label.TextXAlignment = 10, Enum.TextXAlignment.Center
	end

	return choices
end

return Choices
