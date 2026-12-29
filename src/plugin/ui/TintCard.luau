--!strict
local Gui = require(script.Parent.Gui)
local Cards = require(script.Parent.SettingsCards)
local Tokens = require(script.Parent.ThemeTokens)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Defaults = require(script.Parent.Parent.editor.NewEffectDefaults)
local Tint = require(script.Parent.Parent.editor.ThemeTint)
local Tooltip = require(script.Parent.Tooltip)

local Card = {}
function Card.new(
	root: Frame,
	scope: Scope.Scope,
	read: () -> Defaults.Tint,
	commit: (Defaults.Tint) -> boolean,
	preview: (Defaults.Tint) -> boolean,
	input: Input.Input?
)
	Cards.label(root, "Theme color", 6)
	local buttons: { [string]: TextButton } = {}
	local strokes: { [string]: UIStroke } = {}
	local before: Defaults.Tint? = nil
	local last: Defaults.Tint? = nil

	local function same(a: Defaults.Tint, b: Defaults.Tint): boolean
		return a.preset == b.preset and a.hue == b.hue and a.strength == b.strength
	end

	local function owned(): boolean
		return not scope.destroyed and (last == nil or same(read(), last :: Defaults.Tint))
	end

	local function begin(): boolean
		if scope.destroyed or read().preset ~= "Custom" then
			return false
		end

		before, last = Defaults.tint(read()), Defaults.tint(read())
		return true
	end

	local function finish(cancel: boolean)
		if cancel and before and last and owned() then
			preview(before)
		end

		before, last = nil, nil
	end

	local function setHue(hue: number): boolean
		if not owned() or read().preset ~= "Custom" or hue ~= hue or math.abs(hue) == math.huge then
			return false
		end

		local setting = Defaults.tint(read())
		setting.hue = math.clamp(hue, 0, 360)
		local ok = preview(setting)
		if ok and last then
			last = Defaults.tint(read())
		end

		return ok
	end

	local function settleInput()
		if input then
			if input.wheel then
				input.wheel.finish(false)
			end

			input:finish(false)
		end
	end

	local function choose(preset: string): boolean
		if scope.destroyed or not buttons[preset] then
			return false
		end

		settleInput()
		local value = Defaults.tint({ preset = preset, hue = read().hue, strength = read().strength })
		return commit(value)
	end

	for i, name in { "Slate", "Midnight", "Forest", "Plum", "Ember", "Custom" } do
		local value = Defaults.tint({ preset = name })
		local button = Gui.button(root, "", {
			Name = name,
			Position = UDim2.fromOffset(10 + (i - 1) * 32, 30),
			Size = UDim2.fromOffset(28, 28),
			BackgroundColor3 = Tint.color(Gui.colors.panel, value),
			AutoButtonColor = false,
			ZIndex = 93,
		})

		Tooltip.attach(
			button,
			if name == "Slate"
				then "Slate — Default neutral dark panel color."
				elseif
					name == "Custom"
				then "Custom tint — Pick your own hue and strength for the editor panels."
				else name
					.. " tint — Tint the dark editor panels with a soft "
					.. string.lower(name)
					.. " shade.",
			scope
		)

		buttons[name], strokes[name] = button, Gui.stroke(button, Gui.tint("border", Gui.colors.border))
		scope:track(button.Activated:Connect(function()
			choose(name)
		end))
	end

	local function chooseStrength(strength: string): boolean
		if scope.destroyed or read().preset ~= "Custom" or (strength ~= "Soft" and strength ~= "Medium") then
			return false
		end

		settleInput()
		local value = Defaults.tint(read())
		value.strength = strength

		return commit(value)
	end

	local hue = require(script.Parent.CustomHue).new(root, scope, input, {
		read = read,
		begin = begin,
		finish = finish,
		setHue = setHue,
		owned = owned,
		before = settleInput,
		chooseStrength = chooseStrength,
	})

	local help = Cards.label(root, "Changes panel shades. Text and meaning colors stay the same.", 64, 24)
	help.TextSize, help.TextColor3, help.TextWrapped = 10, Gui.colors.dim, true
	Gui.textMinimum(help, 3)

	local function render(light: boolean?): number
		local setting = read()
		local isCustom = setting.preset == "Custom"

		for name, button in buttons do
			Gui.paint(
				strokes[name],
				"Color",
				if name == setting.preset
					then Gui.tint("accent", Gui.colors.accent)
					else Gui.tint("border", Gui.colors.border)
			)

			strokes[name].Thickness = if name == setting.preset then 2 else 1

			local swatch = if name == "Custom"
				then Defaults.tint({ preset = "Custom", hue = setting.hue, strength = setting.strength })
				else Defaults.tint({ preset = name })

			local base = if light then Tokens.light.background else Gui.colors.panel
			button:SetAttribute("PFXUserColor", true)
			Gui.paint(button, "BackgroundColor3", Tint.color(base, swatch))
		end

		hue.render(light)
		help.Position = UDim2.fromOffset(10, if isCustom then 128 else 64)
		local height = if isCustom then 158 else 94
		root.Size = UDim2.new(1, -6, 0, height)

		return height
	end

	return {
		root = root,
		buttons = buttons,
		custom = hue.root,
		bar = hue.bar,
		hit = hue.hit,
		marker = hue.marker,
		strengthButtons = hue.strengthButtons,
		choose = choose,
		setHue = setHue,
		chooseStrength = chooseStrength,
		press = hue.press,
		render = render,
	}
end

return Card
