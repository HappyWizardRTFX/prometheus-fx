--!strict
-- Shared verbatim geometry from the approved Theme color Custom controls.
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Cards = require(script.Parent.SettingsCards)
local Tokens = require(script.Parent.ThemeTokens)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Defaults = require(script.Parent.Parent.editor.NewEffectDefaults)

local Control = {}

export type Options = {
	read: () -> Defaults.Tint,
	begin: () -> boolean,
	finish: (boolean) -> (),
	setHue: (number) -> boolean,
	owned: () -> boolean,
	before: () -> (),
	chooseStrength: (string) -> boolean,
}

function Control.new(root: Frame, scope: Scope.Scope, input: Input.Input?, options: Options)
	local begin, finish, setHue, owned, settleInput, chooseStrength =
		options.begin, options.finish, options.setHue, options.owned, options.before, options.chooseStrength

	local custom = Gui.frame(root, {
		Name = "CustomTint",
		Position = UDim2.fromOffset(10, 66),
		Size = UDim2.new(1, -20, 0, 56),
		BackgroundTransparency = 1,
		ZIndex = 93,
	})

	local bar = Instance.new("ImageLabel")
	bar.Name, bar.Image, bar.BorderSizePixel = "Hue", "", 0
	bar.BackgroundColor3, bar.Size, bar.ZIndex = Gui.colors.white, UDim2.new(1, 0, 0, 14), 93
	bar.Parent = custom
	Gui.corner(bar, 4)

	local gradient = Instance.new("UIGradient")
	local points = {}

	for i = 0, 6 do
		table.insert(points, ColorSequenceKeypoint.new(i / 6, Color3.fromHSV(i / 6, 1, 1)))
	end

	gradient.Color, gradient.Parent = ColorSequence.new(points), bar

	local marker = Gui.frame(bar, {
		Name = "HueMarker",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(2, 18),
		Position = UDim2.fromScale(0, 0.5),
		BackgroundColor3 = Gui.colors.white,
		ZIndex = 94,
	})
	Gui.stroke(marker, Gui.colors.black)

	local hit = Gui.button(bar, "", {
		Name = "HueHit",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		ZIndex = 95,
	})
	hit:SetAttribute("Hint", "Click or drag to change the hue")

	local strength = Cards.choices(
		custom,
		scope,
		"TintStrength",
		{ { "Soft", "Soft" }, { "Medium", "Medium" } },
		24,
		chooseStrength
	)

	local function press(event: InputObject)
		if
			not input
			or event.UserInputType ~= Enum.UserInputType.MouseButton1
			or input:isBlocked(event, hit)
		then
			return
		end

		settleInput()

		if not begin() then
			return
		end

		local function move(position: Vector2)
			if not owned() or not setHue(position.X / math.max(1, PanelScale.logicalSize(hit).X) * 360) then
				input:finish(true)
			end
		end

		input:begin(event, hit, move, finish)
		move(input:position(hit))
	end

	scope:track(hit.InputBegan:Connect(press))

	local function render(light: boolean?, visible: boolean?)
		local setting = options.read()
		custom.Visible = setting.preset == "Custom" and visible ~= false
		marker.Position = UDim2.fromScale(setting.hue / 360, 0.5)

		strength.render(
			setting.strength,
			if light then Tokens.light.text else nil,
			if light then Tokens.light.secondary else nil
		)
	end

	return {
		root = custom,
		bar = bar,
		hit = hit,
		marker = marker,
		strengthButtons = strength.buttons,
		press = press,
		render = render,
	}
end

return Control
