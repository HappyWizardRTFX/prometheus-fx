--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local Context = require(script.Parent.EmitterContext)
local Cell = require(script.Parent.EmitterNumber)
local Action = require(script.Parent.ActionLease)
local Timing = require(script.Parent.Parent.studio.SpawnTiming)
local Format = require(script.Parent.Parent.editor.NumberFormat)
local T = require(script.Parent.DesignTokens).colors
local Tooltip = require(script.Parent.Tooltip)
local Model = require(script.Parent.Parent.studio.SpawnModel)

local Footer = {}

local TextService = game:GetService("TextService")

local function measure(text: string, font: Enum.Font, padding: number): number
	return math.ceil(TextService:GetTextSize(text, 12, font, Vector2.new(4096, 28)).X) + padding
end

local doneCaptionWidth = measure("When done", Enum.Font.Gotham, 8)
local fadeWidth = measure("Fade out", Enum.Font.GothamMedium, 20)
local vanishWidth = measure("Vanish", Enum.Font.GothamMedium, 20)
local doneWidth = doneCaptionWidth + fadeWidth + 4 + vanishWidth
function Footer.new(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	changed: () -> (),
	settle: (() -> boolean)?,
	_rowHeight: (() -> number)?
)
	local root = Gui.frame(
		parent,
		{ Name = "EmitterFooter", Size = UDim2.new(1, 0, 0, 31), BackgroundTransparency = 1 }
	)

	local muted = Gui.label(
		root,
		{ Name = "Muted", Size = UDim2.new(1, 0, 0, 14), TextSize = 12, TextColor3 = T.mutedText }
	)

	local line = Gui.frame(root, {
		Name = "Divider",
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Gui.tint("footerLine", T.footerLine),
	})

	local content = Gui.frame(root, {
		Name = "Content",
		Size = UDim2.new(1, 0, 0, 24),
		Position = UDim2.fromOffset(0, 7),
		BackgroundTransparency = 1,
	})

	local caption = Gui.label(
		content,
		{ Text = "Effect", Size = UDim2.fromOffset(58, 28), TextSize = 12, TextColor3 = Gui.colors.muted }
	)

	local effect = Gui.label(content, {
		Name = "Effect",
		Position = UDim2.fromOffset(58, 0),
		Size = UDim2.new(1, -216, 0, 24),
		Font = Enum.Font.Gotham,
		TextSize = 12,
	})

	local forever = Gui.label(content, {
		Name = "Forever",
		Position = UDim2.fromOffset(58, 0),
		Text = "Runs until stopped",
		Size = UDim2.fromScale(1, 1),
		TextSize = 12,
		TextColor3 = Gui.colors.dim,
		TextMinimum = 3,
	})

	local whenDone = Gui.frame(content, {
		Name = "WhenDone",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.fromScale(1, 0),
		Size = UDim2.fromOffset(184, 24),
		BackgroundTransparency = 1,
	})

	local doneCaption = Gui.label(
		whenDone,
		{ Text = "When done", Size = UDim2.fromOffset(60, 24), TextSize = 12, TextColor3 = Gui.colors.muted }
	)

	local buttons, actions, strokes = {}, {}, {}

	for i, mode in { "Complete", "Kill" } do
		local b = Gui.button(whenDone, if mode == "Kill" then "Vanish" else "Fade out", {
			Name = mode,
			Position = UDim2.fromOffset(60 + (i - 1) * 62, 0),
			Size = UDim2.fromOffset(60, 24),
			TextSize = 12,
		})
		buttons[mode], strokes[mode] = b, Gui.stroke(b, Gui.tint("selStroke", T.selStroke, nil, true))

		Tooltip.attach(
			b,
			if mode == "Kill"
				then "Vanish — Clear all remaining particles right away when the effect ends."
				else "Fade out — Let living particles finish naturally when the effect ends.",
			scope
		)

		actions[mode] = Action.bind(b, scope, input, function()
			return Context.read(binding, "finish")
		end, function()
			return 0
		end, function()
			if input.wheel then
				input.wheel.finish(false)
			end

			return not settle or settle()
		end, function()
			local ok = binding:setWhenDone(mode)
			changed()
			return ok
		end)
	end

	local registry = require(script.Parent.Parent.editor.CommandRegistry)

	for value, button in buttons do
		registry.tag(button, "Emitter.WhenDone", value)
	end

	local vanishRow =
		Gui.frame(root, { Name = "VanishRow", Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1 })

	local at = Gui.label(vanishRow, {
		Name = "At",
		Text = "at",
		Position = UDim2.new(1, -88, 0, 0),
		Size = UDim2.fromOffset(28, 22),
		TextSize = 12,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
	})

	local slot = Gui.frame(
		vanishRow,
		{ Position = UDim2.new(1, -56, 0, 0), Size = UDim2.fromOffset(56, 22), BackgroundTransparency = 1 }
	)

	local gesture = Context.gesture(binding, "Edit Vanish time")
	local vanish = Cell.new(slot, scope, input, {
		name = "VanishAt",
		unit = "s",
		kind = "Lifetime",
		low = 0.05,
		high = 3600,

		read = function()
			return if binding.config then binding.config.vanishAt else nil
		end,

		change = function(n)
			local ok = binding:setVanishAt(n)
			changed()
			return ok
		end,

		context = function()
			return Context.read(binding, "vanishAt")
		end,

		begin = gesture.begin,
		finish = gesture.finish,

		enabled = function()
			return binding.config ~= nil and not binding.readOnly and binding.config.onFinish == "Kill"
		end,
	})

	local hint = Gui.label(root, {
		Name = "AlreadyGone",
		Text = "Particles are already gone by then.",
		Size = UDim2.new(1, 0, 0, 14),
		TextSize = 10,
		TextColor3 = Gui.colors.dim,
		TextMinimum = 3,
		TextXAlignment = Enum.TextXAlignment.Right,
	})

	local function render(): number
		local config = binding.config
		root.Visible = config ~= nil and (config.stream ~= nil or #config.bursts > 0)
		if not config or not root.Visible then
			return 0
		end

		local timing = Timing.calculateV2(config, binding.lifetime)
		local height = 28
		local width = math.max(0, PanelScale.logicalSize(root).X)
		local stacked = width < 300
		local wrapDone = width < doneWidth
		local separate = width < fadeWidth + vanishWidth + 4
		local doneHeight = height + (if wrapDone then 18 else 0) + (if separate then height + 4 else 0)
		local n = binding:mutedCount()
		muted.Visible, muted.Text = n > 0, tostring(n) .. " muted in preview"

		local y = if n > 0 then 14 else 0
		line.Position, content.Position = UDim2.fromOffset(0, y), UDim2.fromOffset(0, y + 8)
		local visibleEnd = timing.visibleEnd or (if timing.infiniteSchedule then math.huge else 0)
		local finite = visibleEnd < math.huge
		forever.Visible, caption.Visible, effect.Visible = not finite, true, finite
		effect.Text = if finite
			then (if timing.estimated then "~" else "") .. Format.short(visibleEnd) .. " s"
			else ""

		local function zero(v: any): boolean
			local a, b = Model.valueSides(v)
			return a == 0 and b == 0
		end

		local burstsZero = #config.bursts > 0

		for _, burst in config.bursts do
			burstsZero = burstsZero and zero(burst.count)
		end

		local streamsZero = config.stream ~= nil and zero(config.stream.rate)
		if streamsZero and config.moreStreams then
			for _, extra in config.moreStreams do
				streamsZero = streamsZero and zero(extra.rate)
			end
		end

		local noParticles = if config.stream
				and streamsZero
				and (#config.bursts == 0 or burstsZero)
			then "Spawn rate is 0 — no particles."
			else if not config.stream and burstsZero then "Burst count is 0 — no particles." else nil
		if noParticles then
			forever.Visible, effect.Visible = false, true
			effect.Text = noParticles
		end

		local status = if effect.Visible then effect else forever
		local statusWidth = measure(status.Text, status.Font, 0)
		if effect.Visible and not timing.hasForever and statusWidth > width - 58 - doneWidth - 8 then
			stacked = true
		end

		Gui.paint(effect, "TextColor3", if noParticles then Gui.colors.warningText else Gui.colors.text)
		local compact = width < 150 or statusWidth + 1 > width - 58
		local effectY = if compact then 18 else 0

		local statusHeight = if compact
			then math.max(
				height,
				TextService:GetTextSize(status.Text, 12, status.Font, Vector2.new(math.max(1, width), 4096)).Y
					+ 2
			)
			else height
		local stateHeight = effectY + statusHeight

		whenDone.Visible = not timing.hasForever
		whenDone.Size = UDim2.fromOffset(math.min(doneWidth, width), doneHeight)
		whenDone.Position = UDim2.new(1, 0, 0, if stacked then stateHeight + 6 else 0)

		doneCaption.Size = if wrapDone
			then UDim2.new(1, 0, 0, 16)
			else UDim2.fromOffset(doneCaptionWidth, height)

		content.Size =
			UDim2.new(1, 0, 0, stateHeight + (if stacked and whenDone.Visible then 6 + doneHeight else 0))

		caption.Size = UDim2.fromOffset(58, if compact then 18 else height)
		local effectLeft = if compact then 0 else 58
		effect.Position = UDim2.fromOffset(effectLeft, effectY)
		effect.Size = UDim2.new(
			1,
			-effectLeft - (if stacked or not whenDone.Visible then 0 else doneWidth + 8),
			0,
			statusHeight
		)
		effect.TextWrapped, forever.TextWrapped = compact, compact

		forever.Position, forever.Size = effect.Position, effect.Size
		local index = 0

		for mode, b in buttons do
			index = if mode == "Complete" then 0 else 1
			b.Position = if separate
				then UDim2.fromOffset(0, 18 + index * (height + 4))
				elseif wrapDone then UDim2.new(index / 2, if index == 0 then 0 else 2, 0, 18)
				else UDim2.fromOffset(doneCaptionWidth + (if index == 1 then fadeWidth + 4 else 0), 0)

			b.Size = if separate
				then UDim2.new(1, 0, 0, height)
				elseif wrapDone then UDim2.new(0.5, -2, 0, height)
				else UDim2.fromOffset(if index == 0 then fadeWidth else vanishWidth, height)

			local selected = config.onFinish == mode
			b.Active = not binding.readOnly
			Gui.paint(
				b,
				"BackgroundColor3",
				if selected then Gui.tint("selection", T.selFill) else Gui.tint("segFill", T.segFill)
			)

			b.TextColor3 = if selected then Gui.colors.text else T.segText
			Gui.textMinimum(b, if selected then 4.5 else 3)
			strokes[mode].Enabled = selected
		end

		y += 8 + content.Size.Y.Offset
		vanishRow.Visible = whenDone.Visible and config.onFinish == "Kill"
		vanish.box.Visible = vanishRow.Visible
		vanishRow.Position = UDim2.fromOffset(0, y + 4)
		vanishRow.Size = UDim2.new(1, 0, 0, 30)
		slot.Size = UDim2.fromOffset(56, 30)

		at.Size = UDim2.fromOffset(28, 30)

		if vanishRow.Visible then
			y += 30 + 4
		end

		vanish.render()
		hint.Visible = vanishRow.Visible
			and config.vanishAt ~= nil
			and timing.naturalVisibleEnd ~= nil
			and config.vanishAt >= timing.naturalVisibleEnd
		hint.Position = UDim2.fromOffset(0, y + 4)
		if hint.Visible then
			y += 18
		end

		root.Size = UDim2.new(1, 0, 0, y)
		return y
	end

	return {
		root = root,
		effect = effect,
		muted = muted,
		whenDone = whenDone,
		buttons = buttons,
		actions = actions,
		vanish = vanish,
		vanishCaption = at,
		hint = hint,
		render = render,
		settle = vanish.settle,
		typing = vanish.typing,
		cancel = vanish.cancel,
	}
end

return Footer
