--!strict
local DesignColors = require(script.Parent.DesignTokens).colors
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Scale = require(script.Parent.PanelScale)
local Text = game:GetService("TextService")
local Commands = require(script.Parent.Parent.editor.CommandRegistry)

local Cards = {}
local measurements: { [GuiObject]: { key: string, height: number } } = setmetatable({}, { __mode = "k" }) :: any
function Cards.fitText(
	object: TextLabel | TextButton,
	minimum: number?,
	width: number?,
	preserveHeight: boolean?
): number
	local text: any = object
	text.TextWrapped, text.TextTruncate = true, Enum.TextTruncate.None
	local available = math.max(1, width or Scale.logicalSize(object).X)
	if available <= 1 then
		return math.max(minimum or 0, object.Size.Y.Offset)
	end

	local factor = Scale.scaleOf(object)
	local key = object.Text
		.. ":"
		.. object.TextSize
		.. ":"
		.. object.Font.Name
		.. ":"
		.. available
		.. ":"
		.. factor

	local old = measurements[object]
	local measured: number

	if old and old.key == key then
		measured = old.height
	else
		local font = if object.Font == Enum.Font.Unknown then Enum.Font.Gotham else object.Font
		local nextMeasurement = {
			key = key,
			-- Font raster rounding can move a word to a second line at scale2.
			-- Measure in native pixels, then cross the coordinate boundary once.
			height = math.ceil(
				Text:GetTextSize(
					object.Text,
					math.ceil(object.TextSize * factor),
					font,
					Vector2.new(math.max(1, math.floor(available * factor + 1e-5)), 10000)
				).Y / factor
			) + 1,
		}

		measurements[object] = nextMeasurement
		measured = nextMeasurement.height
	end

	local height = math.max(minimum or 0, measured)

	if not preserveHeight then
		text.Size = UDim2.new(object.Size.X.Scale, object.Size.X.Offset, 0, height)
	end

	return height
end

function Cards.masterTextSize(object: TextLabel | TextButton | TextBox, points: number, minimum: number?)
	object:SetAttribute("PFXMasterTextSize", points)
	local text: any = object
	text.TextSize = math.max(minimum or 10, math.floor(points))
end

function Cards.label(parent: Instance, text: string, y: number, height: number?): TextLabel
	return Gui.label(parent, {
		Text = text,
		Position = UDim2.fromOffset(10, y),
		Size = UDim2.new(1, -20, 0, height or 20),
		TextSize = 13,
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		ZIndex = 93,
	})
end

function Cards.new(parent: Instance, name: string, height: number): Frame
	local card = Gui.frame(parent, {
		Name = name,
		Size = UDim2.new(1, -6, 0, height),
		BackgroundColor3 = Gui.tint("cardBg", DesignColors.cardBg),
		ZIndex = 92,
	})
	Gui.corner(card, 6)

	return card
end

function Cards.switch(parent: Instance, compact: boolean?)
	local track = Gui.frame(parent, {
		Name = "Toggle",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -10, 0.5, 0),
		Size = if compact then UDim2.fromOffset(22, 12) else UDim2.fromOffset(36, 20),
		BackgroundColor3 = Gui.tint("border", Gui.colors.border),
		ZIndex = 93,
	})
	Gui.corner(track, 10)

	local knob = Gui.frame(track, {
		Name = "Knob",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = if compact then UDim2.fromOffset(1.5, 6) else UDim2.fromOffset(3, 10),
		Size = if compact then UDim2.fromOffset(9, 9) else UDim2.fromOffset(14, 14),
		BackgroundColor3 = Gui.tint("knobSurface", Gui.colors.text),
		ZIndex = 94,
	})
	Gui.corner(knob, 8)

	return {
		frame = track,
		knob = knob,

		render = function(enabled: boolean)
			Gui.paint(
				track,
				"BackgroundColor3",
				if enabled
					then Gui.tint("accent", Gui.colors.accent)
					else Gui.tint("border", Gui.colors.border)
			)

			knob.Position = if compact
				then UDim2.fromOffset(if enabled then 11.5 else 1.5, 6)
				else UDim2.fromOffset(if enabled then 19 else 3, 10)
		end,
	}
end

function Cards.favoriteNumber(
	targets: { GuiObject },
	id: string,
	title: string,
	read: () -> number,
	apply: (number) -> boolean,
	format: (number) -> string
)
	local registry = Commands.of(targets[1])
	if not registry then
		return
	end

	registry:register({
		id = "Settings." .. id,
		title = title,
		group = "Settings",
		kind = "action",

		poll = function(ctx, value)
			return ctx.settingsWritable ~= false
				and type(value) == "number"
				and value == value
				and math.abs(value) < math.huge
		end,

		run = function(_, value)
			return type(value) == "number" and apply(value)
		end,

		value = read,

		formatValue = function(value)
			return if type(value) == "number" then format(value) else "Unavailable"
		end,
	})

	for _, target in targets do
		registry:bind(target, "Settings." .. id, read)
	end
end

function Cards.toggle(
	parent: Instance,
	scope: Scope.Scope,
	name: string,
	title: string,
	help: string,
	icon: string,
	change: () -> ...any,
	ignorePress: ((InputObject?) -> boolean)?,
	style: string?
)
	local button = Gui.button(parent, "", {
		Name = name,
		Size = UDim2.new(1, -6, 0, 54),
		BackgroundColor3 = Gui.tint("cardBg", DesignColors.cardBg),
		ZIndex = 92,
	})
	local glyph = Icons.mount(button, icon, Gui.colors.muted, if style == "compactIcon" then 16 else nil)
	glyph.Position = UDim2.fromOffset(22, 26)

	local label = Cards.label(button, title, 5)
	label.Position = UDim2.fromOffset(42, 4)
	label.Size = UDim2.new(1, -96, 0, 22)
	local hint = Cards.label(button, help, 27)
	hint.TextColor3, hint.TextSize = Gui.colors.muted, 11
	Gui.textMinimum(hint, 4.5)

	hint.Position = UDim2.fromOffset(42, 27)
	hint.Size = UDim2.new(1, -98, 0, 20)
	local compact = style == "compact" or style == "recommended" or style == "compactIcon"
	local switch = Cards.switch(button, compact)

	if compact then
		button:SetAttribute("PFXSettingLayout", if style == "compactIcon" then "compact" else style)
		button.Size = UDim2.new(1, -6, 0, 30)
		glyph.Visible = false
		label.Position, label.Size = UDim2.fromOffset(10, 4), UDim2.new(1, -82, 0, 18)
		Cards.masterTextSize(label, 13)
		label.Font, label.TextWrapped = Enum.Font.GothamMedium, true

		hint.Position, hint.Size = UDim2.fromOffset(10, 22), UDim2.new(1, -82, 0, 12)
		Cards.masterTextSize(hint, 11)

		if style == "compactIcon" then
			glyph.Visible = true
			glyph.Position = UDim2.new(0, 18, 0.5, 0)
			label.Position, label.Size = UDim2.fromOffset(34, 4), UDim2.new(1, -106, 0, 18)
			hint.Position, hint.Size = UDim2.fromOffset(34, 22), UDim2.new(1, -106, 0, 12)
		end

		switch.frame.AnchorPoint = Vector2.new(1, 0.5)
		switch.frame.Position = UDim2.new(1, -10, 0.5, 0)
	end

	local titleY, hintY = label.Position.Y.Offset, hint.Position.Y.Offset
	local baseHeight = button.Size.Y.Offset
	local function layout(): number
		local width = Scale.logicalSize(button).X
		local titleHeight = Cards.fitText(label, 0, width * label.Size.X.Scale + label.Size.X.Offset)
		local nextHintY = math.max(hintY, titleY + titleHeight + 4)
		hint.Position = UDim2.new(hint.Position.X.Scale, hint.Position.X.Offset, 0, nextHintY)
		local hintHeight = Cards.fitText(hint, 0, width * hint.Size.X.Scale + hint.Size.X.Offset)
		local height = math.max(baseHeight, nextHintY + hintHeight + 6)
		button.Size = UDim2.new(button.Size.X.Scale, button.Size.X.Offset, 0, height)

		return height
	end

	scope:track(button.Activated:Connect(function(event)
		if not ignorePress or not ignorePress(event) then
			change()
		end
	end))

	local lastValue = false
	local registry = Commands.of(button)
	if registry then
		local id = "Settings." .. name
		if not registry.commands[id] then
			registry:register({
				id = id,
				title = title,
				icon = icon,
				group = "Settings",
				kind = "toggle",

				poll = function(ctx)
					return ctx.settingsWritable ~= false,
						if ctx.settingsWritable == false
							then "Newer settings version is read-only; original preserved."
							else nil
				end,

				run = function()
					return change() ~= false
				end,

				value = function()
					return lastValue
				end,
			})
		end

		registry:bind(button, id)
	end

	return {
		button = button,
		glyph = glyph,
		title = label,
		hint = hint,
		layout = layout,

		render = function(value: boolean)
			lastValue = value
			switch.render(value)
		end,
	}
end

function Cards.choices(
	parent: Frame,
	scope: Scope.Scope,
	name: string,
	options: { { string } },
	y: number,
	choose: (string) -> ...any,
	heading: string?
)
	local buttons: { [string]: TextButton } = {}
	local currentValue = ""

	for i, option in options do
		local button = Gui.button(parent, option[2], {
			Name = name .. option[1],
			Position = UDim2.new((i - 1) / #options, 6, 0, y),
			Size = UDim2.new(1 / #options, -12, 0, 30),
			TextSize = 12,
			ZIndex = 93,
		})
		Cards.masterTextSize(button, 12.5)

		local corner = button:FindFirstChildOfClass("UICorner")
		if corner then
			corner.CornerRadius = UDim.new(0, 5)
		end

		local stroke = Gui.stroke(button, Gui.tint("selStroke", DesignColors.selStroke), 1.5)
		stroke.Name, stroke.BorderStrokePosition, stroke.Enabled =
			"ChoiceStroke", Enum.BorderStrokePosition.Inner, false

		scope:track(button.MouseEnter:Connect(function()
			if currentValue ~= option[1] then
				Gui.paint(button, "BackgroundColor3", Gui.tint("buttonFill", Gui.colors.button))
			end
		end))

		scope:track(button.MouseLeave:Connect(function()
			if currentValue ~= option[1] then
				Gui.paint(button, "BackgroundColor3", Gui.tint("panel", Gui.colors.panel))
			end
		end))

		buttons[option[1]] = button
		scope:track(button.Activated:Connect(function()
			choose(option[1])
		end))
	end

	local registry = Commands.of(parent)
	local titleLabel = parent:FindFirstChildWhichIsA("TextLabel")
	local title = heading or (if titleLabel then titleLabel.Text else nil)
	if registry and title and title ~= "" then
		local id, choiceOptions = "Settings.Choice." .. name, {}

		for _, option in options do
			table.insert(choiceOptions, { value = option[1], title = option[2] })
		end

		if not registry.commands[id] then
			registry:register({
				id = id,
				title = title,
				icon = "Settings",
				group = "Settings",
				kind = "choice",
				options = choiceOptions,

				poll = function(ctx, value)
					return ctx.settingsWritable ~= false
						and (
							value == nil
							or (type(value) == "string" and buttons[value] and buttons[value].Active)
						),
						if ctx.settingsWritable == false
							then "Newer settings version is read-only; original preserved."
							else nil
				end,

				run = function(_, value)
					if type(value) ~= "string" or not buttons[value] then
						return false
					end

					return choose(value) ~= false
				end,

				value = function()
					return currentValue
				end,
			})
		end

		for value, button in buttons do
			registry:bind(button, id, value)
		end
	end

	return {
		buttons = buttons,

		render = function(value: string, primary: Color3?, secondary: Color3?)
			currentValue = value

			for key, button in buttons do
				(button:FindFirstChild("ChoiceStroke") :: UIStroke).Enabled = key == value
				Gui.paint(
					button,
					"BackgroundColor3",
					if key == value
						then Gui.tint("selection", DesignColors.selFill)
						else Gui.tint("panel", Gui.colors.panel)
				)

				button.TextColor3 = if key == value
					then (primary or Gui.colors.text)
					else (secondary or Gui.colors.muted)
				Gui.textMinimum(button, if key == value then 4.5 else 3)
			end
		end,
	}
end

return Cards
