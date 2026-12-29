--!strict
local Gui = require(script.Parent.Gui)
local Cards = require(script.Parent.SettingsCards)
local Scope = require(script.Parent.Scope)
local Palette = require(script.Parent.AccentPalette)
local Defaults = require(script.Parent.Parent.editor.NewEffectDefaults)
local Input = require(script.Parent.InputAdapter)
local CustomHue = require(script.Parent.CustomHue)
local PanelScale = require(script.Parent.PanelScale)
local StudioPalette = require(script.Parent.StudioPalette)
local Tooltip = require(script.Parent.Tooltip)

local Card = {}
function Card.new(
	root: Frame,
	scope: Scope.Scope,
	read: () -> string,
	choose: (string) -> boolean,
	readCustom: () -> Defaults.Tint,
	commitCustom: (Defaults.Tint) -> boolean,
	previewCustom: (Defaults.Tint) -> boolean,
	input: Input.Input?
)
	Cards.label(root, "Highlight color", 6)
	local buttons: { [string]: TextButton } = {}
	local dots: { [string]: Frame } = {}
	local strokes: { [string]: UIStroke } = {}
	local currentMode = "Dark"

	local divider = Gui.frame(root, {
		Name = "StudioDivider",
		Visible = false,
		Position = UDim2.fromOffset(46, 28),
		Size = UDim2.fromOffset(1, 28),
		BackgroundColor3 = Gui.tint("border", Gui.colors.border),
		ZIndex = 93,
	})

	local choices: { string } = { "Studio" }
	for _, id in Palette.choices do
		table.insert(choices, id)
	end

	for i, id in choices do
		local b = Gui.button(root, "", {
			Name = "Accent" .. id,
			Position = UDim2.fromOffset(10 + (i - 1) * 32, 30),
			Size = UDim2.fromOffset(28, 28),
			BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
			AutoButtonColor = false,
			ZIndex = 93,
			Visible = id ~= "Studio",
		})

		Tooltip.attach(
			b,
			if id == "Studio"
				then "Studio highlight — Use the same highlight color as Roblox Studio."
				elseif id == "Custom" then "Custom highlight — Pick any accent color on the hue bar."
				else id .. " highlight — Use " .. string.lower(id) .. " for active buttons and selections.",
			scope
		)

		buttons[id], strokes[id] = b, Gui.stroke(b, Gui.tint("border", Gui.colors.border))

		local dot = Gui.frame(b, {
			Name = "Dot",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(14, 14),
			ZIndex = 94,
			Interactable = false,
		})
		Gui.corner(dot, 7)

		dot:SetAttribute("PFXFixedPalette", true)
		dots[id] = dot

		scope:track(b.Activated:Connect(function()
			if id ~= "Studio" or currentMode == "Studio" then
				choose(id)
			end
		end))
	end

	local before: Defaults.Tint? = nil
	local last: Defaults.Tint? = nil
	local function owned(): boolean
		return not scope.destroyed
			and (last == nil or Palette.key("Custom", readCustom()) == Palette.key("Custom", last))
	end

	local function begin(): boolean
		if scope.destroyed or read() ~= "Custom" then
			return false
		end

		before, last = Palette.custom(readCustom()), Palette.custom(readCustom())
		return true
	end

	local function finish(cancel: boolean)
		if cancel and before and last and owned() then
			previewCustom(before)
		end

		before, last = nil, nil
	end

	local function setHue(hue: number): boolean
		if not owned() or read() ~= "Custom" or hue ~= hue or math.abs(hue) == math.huge then
			return false
		end

		local value = Palette.custom(readCustom())
		value.hue = math.clamp(hue, 0, 360)
		local ok = previewCustom(value)
		if ok and last then
			last = Palette.custom(readCustom())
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

	local function chooseStrength(value: string): boolean
		if scope.destroyed or read() ~= "Custom" or (value ~= "Soft" and value ~= "Medium") then
			return false
		end

		settleInput()
		local setting = Palette.custom(readCustom())
		setting.strength = value

		return commitCustom(setting)
	end

	local hue = CustomHue.new(root, scope, input, {
		read = readCustom,
		begin = begin,
		finish = finish,
		setHue = setHue,
		owned = owned,
		before = settleInput,
		chooseStrength = chooseStrength,
	})

	local help = Cards.label(root, "Outlines, icons and main buttons.", 64, 24)
	help.TextSize, help.TextColor3, help.TextWrapped = 10, Gui.colors.dim, true
	Gui.textMinimum(help, 3)

	return {
		root = root,
		divider = divider,
		buttons = buttons,
		dots = dots,
		strokes = strokes,
		custom = hue.root,
		bar = hue.bar,
		hit = hue.hit,
		marker = hue.marker,
		strengthButtons = hue.strengthButtons,
		press = hue.press,
		setHue = setHue,
		chooseStrength = chooseStrength,

		choose = function(id: string): boolean
			if not buttons[id] or scope.destroyed or (id == "Studio" and currentMode ~= "Studio") then
				return false
			end

			settleInput()
			return choose(id)
		end,

		render = function(mode: string): number
			currentMode = mode
			local studio = mode == "Studio"
			divider.Visible = studio

			local columns = if studio
				then math.min(7, math.max(2, math.floor((PanelScale.logicalSize(root).X - 32) / 32)))
				else 6

			local shown = if studio then 7 else 6
			local extra = (math.ceil(shown / columns) - 1) * 32
			local native = if studio then StudioPalette.selection() else nil
			local chosen = if read() == "Studio" and not studio then "Mint" else read()

			for i, id in choices do
				local button = buttons[id]
				button.Visible, button.Active = id ~= "Studio" or studio, id ~= "Studio" or studio
				local index = i - (if studio then 1 else 2)

				if button.Visible then
					button.Position = UDim2.fromOffset(
						10 + (index % columns) * 32 + (if studio and index % columns > 0 then 16 else 0),
						30 + math.floor(index / columns) * 32
					)
				end

				local selected = chosen == id or (chosen == "Silver" and id == "Custom")
				Gui.paint(
					strokes[id],
					"Color",
					if selected
						then Gui.tint("accent", Gui.colors.accent)
						else Gui.tint("border", Gui.colors.border)
				)

				strokes[id].Thickness = if selected then 2 else 1
				dots[id].BackgroundColor3 = if id == "Studio" and native
					then native.PFXSelectionStroke
					else Palette.dot(
						if id == "Custom" and read() == "Silver" then "Silver" else Palette.normalize(id),
						mode == "Light",
						readCustom()
					)
			end

			local active = read() == "Custom"
			hue.render(mode == "Light", active)
			hue.root.Position = UDim2.fromOffset(10, 66 + extra)
			help.Position = UDim2.fromOffset(10, (if active then 128 else 64) + extra)

			local height = (if active then 158 else 94) + extra
			root.Size = UDim2.new(1, -6, 0, height)
			return height
		end,
	}
end

return Card
