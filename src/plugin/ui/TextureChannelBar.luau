--!strict
local Action = require(script.Parent.ActionLease)
local Feedback = require(script.Parent.ButtonFeedback)
local Draft = require(script.Parent.TextDraft)
local Gui = require(script.Parent.Gui)
local Input = require(script.Parent.InputAdapter)
local PanelScale = require(script.Parent.PanelScale)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Pixels = require(script.Parent.TextureChannelPixels)
local Scope = require(script.Parent.Scope)
local palette = require(script.Parent.ThemeTokens).textureChannels

local Bar = {}

local items = {
	{ letter = "R", name = "Red", bit = Pixels.R, ink = palette.R },
	{ letter = "G", name = "Green", bit = Pixels.G, ink = palette.G },
	{ letter = "B", name = "Blue", bit = Pixels.B, ink = palette.B },
	{ letter = "A", name = "Alpha", bit = Pixels.A, ink = palette.A },
}

local buttonFill = Gui.tint("buttonFill", Gui.colors.button)
local excludedFill = Gui.tint("insetField", Gui.colors.panel)

type Channel = {
	button: TextButton,
	letter: TextLabel,
	indicator: TextLabel,
	border: UIStroke,
	feedbackBorder: UIStroke,
	feedback: (boolean, boolean) -> (),
}

type Commands = { isolate: (number) -> boolean, toggle: (number) -> boolean }

export type Bar = {
	layout: (number) -> (),
	source: (any) -> (),
	paint: (number) -> (),
	close: () -> boolean,
}

local function centeredLetter(button: TextButton, name: string, text: string, ink: Color3): TextLabel
	local letter = Gui.label(button, {
		Name = name,
		Text = text,
		Font = Enum.Font.GothamBold,
		TextSize = 13,
		TextColor3 = Gui.colors.dim,
		BackgroundColor3 = ink,
		TextTruncate = Enum.TextTruncate.None,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextYAlignment = Enum.TextYAlignment.Center,
		Size = UDim2.fromScale(1, 1),
		Interactable = false,
	})

	Gui.corner(letter, 6)

	if text == "R" then
		-- A one-unit right inset moves the centered glyph half a unit left
		-- without moving the square, wash, outline or pointer target.
		local inset = Instance.new("UIPadding")
		inset.PaddingRight = UDim.new(0, 1)
		inset.Parent = letter
	end

	return letter
end

function Bar.new(
	root: Frame,
	title: TextLabel,
	scope: Scope.Scope,
	input: Input.Input,
	hint: ((TextButton, string) -> ())?,
	actions: { [TextButton]: any },
	commands: Commands
): Bar
	local controls: { Channel } = {}
	local key: any = nil
	local revision = 0
	local mask = Pixels.Original
	local compact = false

	local trigger = Gui.button(root, "", {
		Name = "ChannelSelector",
		Position = UDim2.new(1, -70, 0, 8),
		Size = UDim2.fromOffset(26, 26),
		Visible = false,
		Active = false,
		Feedback = false,
	})

	-- A second wash behind the channel ink would lower its contrast. Use
	-- the existing inner Highlight stroke for both hover and press.
	local triggerFeedback = Feedback.attach(trigger, scope, "Outline")
	local highlight = Gui.stroke(trigger, Gui.tint("accent", Gui.colors.accent))
	highlight.Name = "ChannelHighlight"
	highlight.Enabled = false

	if hint then
		hint(trigger, "Preview channels · Choose red, green, blue or alpha.")
	end

	local shield = Gui.frame(PanelScale.panelRoot(root) or root, {
		Name = "ChannelMenuShield",
		Size = UDim2.fromScale(1, 1),
		Active = true,
		InputSink = Enum.InputSink.All,
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 64,
	})
	scope:own(shield)

	local menu = Gui.frame(root, {
		Name = "ChannelMenu",
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Position = UDim2.new(1, -87, 0, 37),
		Size = UDim2.fromOffset(60, 60),
		Visible = false,
		Active = true,
		ZIndex = 65,
	})
	Gui.corner(menu, 6)
	Gui.stroke(menu, Gui.tint("border", Gui.colors.border))

	input:addModal(shield, menu, scope)

	local function resetFeedback()
		triggerFeedback.state(false, false)

		for _, control in controls do
			control.feedback(false, false)
		end
	end

	local function close(): boolean
		if not menu.Visible then
			return false
		end

		revision += 1
		menu.Visible, shield.Visible, highlight.Enabled = false, false, false
		triggerFeedback.stroke.Enabled = true
		resetFeedback()

		return true
	end

	local function context(): Draft.Context?
		return if key ~= nil then { epoch = revision, revision = revision } else nil
	end

	local function generation()
		return revision
	end

	local registry = Registry.of(trigger)
	if registry then
		registry:exclude(trigger, "Preview channels", "Helper")
	end

	actions[trigger] = Action.bind(trigger, scope, input, context, generation, function()
		return compact and root.Visible and key ~= nil and not input:modalBlocked(trigger)
	end, function()
		triggerFeedback.state(false, false)
		menu.Visible, shield.Visible, highlight.Enabled = true, true, true
		triggerFeedback.stroke.Enabled = false

		return true
	end)

	scope:track(shield.InputBegan:Connect(function(event)
		if menu.Visible and Input.isPress(event.UserInputType) and not input:inside(menu) then
			input:blockPress(event)
			close()
		end
	end))

	scope:track(input.widget.WindowFocusReleased:Connect(close))

	local function paint(requested: number)
		mask = requested
		local original = mask == Pixels.Original
		local solo = key ~= nil and Pixels.single(mask)

		Gui.paint(
			trigger,
			"BackgroundColor3",
			if key ~= nil and mask == Pixels.None then excludedFill else buttonFill
		)

		for i, control in controls do
			local item = items[i]
			local lit = key ~= nil and not original and bit32.btest(mask, item.bit)
			local excluded = key ~= nil and not original and not lit
			local ink = if lit then item.ink elseif key and original then Gui.colors.muted else Gui.colors.dim
			local indicator = control.indicator
			indicator.Visible = not solo or lit
			indicator.TextSize = if solo then 13 else 10
			indicator.Size = if solo then UDim2.fromScale(1, 1) else UDim2.fromOffset(12, 12)
			indicator.Position = if solo
				then UDim2.new()
				else UDim2.fromOffset(1 + (i - 1) % 2 * 12, 1 + math.floor((i - 1) / 2) * 12)
			Gui.paint(indicator, "TextColor3", ink)
			Gui.paint(control.button, "BackgroundColor3", if excluded then excludedFill else buttonFill)

			control.border.Enabled = lit
			control.feedbackBorder.Enabled = not lit
			control.letter.BackgroundTransparency = if lit then 0.88 else 1
			Gui.paint(control.letter, "TextColor3", ink)
		end
	end

	for _, item in items do
		local button = Gui.button(root, "", {
			Name = "Channel" .. item.letter,
			Active = false,
			Feedback = false,
			AnchorPoint = Vector2.new(0, 0.5),
		})
		local feedback = Feedback.attach(button, scope, "Outline")

		-- The neutral surface uses the same theme role as Settings. A translucent
		-- channel wash preserves that surface while inspecting a partial mask.
		local letter = centeredLetter(button, "Letter", item.letter, item.ink)
		local indicator = centeredLetter(trigger, "Selection" .. item.letter, item.letter, item.ink)
		local border = Gui.stroke(button, letter.TextColor3)
		border.Enabled = false

		-- ThemeInk resolves the semantic letter for light paper and native Studio.
		scope:track(letter:GetPropertyChangedSignal("TextColor3"):Connect(function()
			border.Color = letter.TextColor3
		end))

		table.insert(controls, {
			button = button,
			letter = letter,
			indicator = indicator,
			border = border,
			feedbackBorder = feedback.stroke,
			feedback = feedback.state,
		})

		button:SetAttribute("PFXLongHintDelay", true)

		if hint then
			hint(
				button,
				item.name
					.. " ("
					.. item.letter
					.. ") — Click to view only this channel. Right-click to hide or show it."
			)
		end

		actions[button] = Action.bind(button, scope, input, context, generation, function()
			return root.Visible and key ~= nil and (not compact or menu.Visible)
		end, function()
			return commands.isolate(item.bit)
		end, function()
			return commands.toggle(item.bit)
		end)

		Registry.control(
			button,
			scope,
			"Texture.Channel" .. item.letter,
			item.name .. " channel",
			"Texture",
			nil,
			function()
				return commands.isolate(item.bit)
			end,
			function()
				return root.Visible and key ~= nil
			end
		)
	end

	paint(mask)

	return {
		paint = paint,
		close = close,

		source = function(nextKey)
			if nextKey == key then
				return
			end

			-- A press on an old texture cannot complete on a new one.
			if not close() and key ~= nil then
				resetFeedback()
			end

			key = nextKey
			revision += 1
			trigger.Active = key ~= nil
			trigger:SetAttribute("Disabled", key == nil)

			for _, control in controls do
				control.button.Active = key ~= nil
				control.button:SetAttribute("Disabled", key == nil)
			end

			paint(mask)
		end,

		layout = function(width)
			-- Match Settings (26 px, y = 8) and reserve its right-hand slot.
			local gap = if width >= 178 then 6 else 3
			local side = math.min(math.floor((width - 50 - 4 * gap) / 4), 26)

			-- Keep the direct targets at least as tall as the zoom controls. At
			-- smaller widths move the same four actions into a two-row picker.
			if compact ~= (side < 22) then
				if not close() then
					resetFeedback()
				end

				revision += 1
				compact = side < 22
				trigger.Visible = compact

				for _, control in controls do
					control.button.Parent = if compact then menu else root
					control.button.ZIndex = if compact then 66 else 1
					control.letter.ZIndex = control.button.ZIndex + 1
				end
			end

			if compact then
				title.Visible = false

				for i, control in controls do
					control.button.Size = UDim2.fromOffset(24, 24)
					control.button.Position =
						UDim2.fromOffset(4 + (i - 1) % 2 * 28, 16 + math.floor((i - 1) / 2) * 28)
				end

				return
			end

			local left = 38 + 4 * (side + gap)

			for i, control in controls do
				local button = control.button
				button.Size = UDim2.fromOffset(side, side)

				-- Keep the center exact even for odd sides. UDim offsets truncate half units.
				button.Position = UDim2.new(1, -left + (i - 1) * (side + gap), 0, 21)
			end

			-- Keep the title edge attached to the buttons even before a deferred
			-- AbsoluteSize handler runs after resizing the panel.
			local reserved = left + 18
			title.Visible = width - reserved >= 58
			title.Size = UDim2.new(1, -reserved, 0, 24)
		end,
	}
end

return Bar
