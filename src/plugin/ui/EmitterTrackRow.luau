--!strict
local Gui = require(script.Parent.Gui)
local PanelScale = require(script.Parent.PanelScale)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local Model = require(script.Parent.Parent.studio.SpawnModel)
local TrackFields = require(script.Parent.TrackFields)
local Context = require(script.Parent.EmitterContext)
local Action = require(script.Parent.ActionLease)
local FieldEdgeMarker = require(script.Parent.FieldEdgeMarker)
local T = require(script.Parent.DesignTokens).colors
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local TextService = game:GetService("TextService")

local Row = {}
function Row.new(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	layout: string,
	options: TrackFields.Options
)
	local isStream = Model.isStream(options.track())
	local extraStream = isStream and options.track() ~= "stream"
	local cardsBurst = layout == "Cards" and not isStream

	local root = Gui.frame(parent, {
		Name = if extraStream
			then "StreamBlock" .. tostring(Model.streamNumber(options.track()))
			elseif isStream then "StreamBlock"
			else "BurstRow",
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
	})

	local body = Instance.new("CanvasGroup")
	body.Name, body.Size, body.BackgroundColor3 =
		"Body", UDim2.fromScale(1, 1), if isStream then T.streamBlockBg else T.burstBlockBg
	body.BorderSizePixel, body.Parent = 0, root
	Gui.paint(
		body,
		"BackgroundColor3",
		if isStream
			then Gui.tint("streamBlockBg", T.streamBlockBg)
			else Gui.tint("burstBlockBg", T.burstBlockBg)
	)

	Gui.corner(body, 6)
	Gui.stroke(
		body,
		if isStream
			then Gui.tint("streamBlockStroke", T.streamBlockStroke)
			else Gui.tint("burstBlockStroke", T.burstBlockStroke)
	)

	-- The bar on the left edge of a Burst, cut to the visible part of the list.
	local function addBurstBar()
		local bar = FieldEdgeMarker.new(body, Gui.tint("burst", T.burstBar))
		bar.Name = "BurstBar"
		local shape = bar:FindFirstChild("Shape") :: Frame
		local viewport: Instance? = parent
		while viewport and not viewport:IsA("ScrollingFrame") do
			viewport = viewport.Parent
		end

		if viewport and viewport:IsA("ScrollingFrame") then
			local scroll = viewport
			local function clipAccent()
				if scope.destroyed or not bar.Parent then
					return
				end

				local position = PanelScale.logicalPosition(scroll, body)
				local extent = PanelScale.logicalSize(scroll, body)
				local height = PanelScale.logicalSize(body).Y
				local low = math.max(0, position.Y)
				local high = math.min(height, position.Y + extent.Y)
				local visibleHeight = high - low
				bar.Visible = visibleHeight > 0

				if visibleHeight > 0 then
					-- Newly clipped edges may land between logical pixels at a fractional panel scale.
					bar.Position = UDim2.fromScale(0, low / height)
					bar.Size = UDim2.new(0, 3, visibleHeight / height, 0)
					shape.Position = UDim2.fromScale(0, -low / visibleHeight)
					shape.Size = UDim2.new(0, 12, height / visibleHeight, 0)
				end
			end

			for _, key in { "CanvasPosition", "AbsolutePosition", "AbsoluteSize" } do
				scope:track(scroll:GetPropertyChangedSignal(key):Connect(clipAccent))
			end

			for _, key in { "AbsolutePosition", "AbsoluteSize" } do
				scope:track(body:GetPropertyChangedSignal(key):Connect(clipAccent))
			end

			clipAccent()
		end
	end

	if not isStream then
		addBurstBar()
	end

	local header = Gui.button(body, "", {
		Name = "TrackHeader",
		Size = UDim2.new(1, 0, 0, 30),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
	})

	local icon = Icons.mount(
		header,
		if isStream then "ModeStream" else "ModeBurst",
		if isStream then Gui.colors.muted else Gui.colors.curve,
		16
	)
	icon.Position = UDim2.fromOffset(if layout == "Stack" then 38 elseif cardsBurst then 42 else 36, 15)

	-- With two or more bursts the burst icon becomes the lane number shown on the timeline (TL2).
	local badge = Gui.frame(header, {
		Name = "BurstNumber",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = icon.Position,
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = Gui.tint("curve", Gui.colors.curve),
		BackgroundTransparency = 0.8,
		Visible = false,
	})
	Gui.corner(badge, 4)

	local badgeText = Gui.label(badge, {
		Name = "Number",
		Size = UDim2.fromScale(1, 1),
		TextSize = 10,
		Font = Enum.Font.GothamBold,
		TextColor3 = Gui.colors.curve,
		TextXAlignment = Enum.TextXAlignment.Center,
	})

	local title = Gui.label(header, {
		Name = "Title",
		Position = UDim2.fromOffset(if layout == "Stack" then 52 elseif cardsBurst then 56 else 50, 0),
		Size = UDim2.new(1, -110, 0, 30),
		TextSize = 11,
		Font = Enum.Font.GothamMedium,
	})

	local subtitle = Gui.label(header, {
		Name = "Summary",
		Position = UDim2.fromOffset(52, 17),
		Size = UDim2.new(1, -100, 0, 14),
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
	})

	local indexCircle = Gui.frame(header, {
		Name = "IndexCircle",
		Position = UDim2.fromOffset(if cardsBurst then 12 else 6, 7),
		Size = UDim2.fromOffset(16, 16),
		BackgroundColor3 = Gui.tint("noticeSurface", T.burstIndexBg),
	})
	Gui.corner(indexCircle, 16)

	local indexLabel = Gui.label(indexCircle, {
		Position = UDim2.fromOffset(0, 0),
		AnchorPoint = Vector2.zero,
		TextYAlignment = Enum.TextYAlignment.Center,
		TextTruncate = Enum.TextTruncate.None,
		Text = tostring(options.track()),
		Size = UDim2.fromScale(1, 1),
		TextSize = 10,
		Font = Enum.Font.GothamBold,
		TextColor3 = T.burstIndexText,
		TextXAlignment = Enum.TextXAlignment.Center,
	})

	local mutedTag = Gui.label(header, {
		Name = "MutedTag",
		Text = "Muted in preview",
		AnchorPoint = Vector2.new(1, 0),
		Position = UDim2.new(1, -62, 0, 6),
		Size = UDim2.fromOffset(98, 18),
		TextSize = 10,
		Font = Enum.Font.GothamBold,
		TextColor3 = T.mutedText,
		BackgroundColor3 = Gui.tint("noticeSurface", T.mutedFill),
		BackgroundTransparency = 0,
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})

	Gui.corner(mutedTag, 9)

	local eye = Gui.button(
		root,
		"",
		{ Name = "Mute", Size = UDim2.fromOffset(20, 24), BackgroundTransparency = 1, ZIndex = 3 }
	)

	local eyeOn, eyeOff =
		Icons.mount(eye, "Eye", Gui.colors.muted, 20), Icons.mount(eye, "EyeOff", T.mutedText, 20)

	local close = Gui.button(header, "", {
		Name = "DeleteTrack",
		Size = UDim2.fromOffset(12, 20),
		Position = UDim2.new(1, -34, 0, 5),
		BackgroundTransparency = 1,
		ZIndex = 3,
	})
	Icons.mount(close, "Close", T.burstClose, 12)

	local chevron = Gui.frame(header, {
		Name = "Chevron",
		Position = UDim2.new(1, -17, 0, 8),
		Size = UDim2.fromOffset(14, 14),
		BackgroundTransparency = 1,
	})

	local down, right =
		Icons.mount(chevron, "ChevronDown", Gui.colors.muted, 14),
		Icons.mount(chevron, "ChevronRight", Gui.colors.muted, 14)

	local trackTitle = if extraStream
		then "Stream " .. tostring(Model.streamNumber(options.track()))
		elseif isStream then "Stream"
		else "Burst " .. tostring(options.track())

	-- Extra streams have no Quick-command ids of their own.
	local commandPrefix: string? = if extraStream
		then nil
		else "Emitter.Track." .. (if isStream then "Stream" else "Burst" .. tostring(options.track()))

	local fields = TrackFields.new(body, scope, input, binding, {
		track = options.track,
		commandPrefix = commandPrefix,
		trackTitle = trackTitle,
		eye = layout == "Cards",
		hint = options.hint,
		changed = options.changed,
		settle = options.settle,
		rowHeight = options.rowHeight,
	})

	local function context(kind: string)
		return Context.read(binding, (binding:trackId(options.track()) or "missing") .. ":" .. kind)
	end

	local function before(): boolean
		if input.wheel then
			input.wheel.finish(false)
		end

		return fields.settle() and (not options.settle or options.settle())
	end

	-- Clicks on the header, Delete and the eye.
	local function bindActions()
		return {
			expand = Action.bind(
				header,
				scope,
				input,
				function()
					return context("expand")
				end,
				function()
					return 0
				end,
				before,
				function()
					-- Each card opens and closes on its own; others keep their state (E1).
					local id = binding:trackId(options.track())
					if id then
						if binding.collapsed[id] then
							binding.collapsed[id] = nil
							binding.expandedId = id
						else
							binding.collapsed[id] = true

							if binding.expandedId == id then
								binding.expandedId = nil
							end
						end
					end

					binding.selectedId = id
					options.changed()
					return true
				end
			),
			delete = Action.bind(
				close,
				scope,
				input,
				function()
					return context("delete")
				end,
				function()
					return 0
				end,
				before,
				function()
					local ok = if isStream
						then binding:deleteStream(options.track() :: string)
						else binding:deleteBurst(options.track() :: number)

					options.changed()
					return ok
				end
			),
			mute = Action.bind(
				eye,
				scope,
				input,
				function()
					return context("mute")
				end,
				function()
					return 0
				end,
				before,
				function()
					local ok = binding:muteTrack(options.track())
					options.changed()
					return ok
				end
			),
		}
	end

	local actions = bindActions()

	local registry = Registry.of(root)
	if registry then
		for _, control in { header, close } do
			registry:exclude(control, trackTitle, "EmitterTrack")
		end

		Registry.tag(eye, "Emitter.MuteAllInPreview")
	end

	options.hint(eye, "Mute in preview")
	options.hint(close, "Delete track. Ctrl+Z restores it.")
	local measuredSummary = ""
	local summaryWidth = 0
	local lastTitle, lastTitleWidth, lastTitleHeight = "", -1, 20

	local function render(single: boolean?): number
		local config = binding.config
		local track = if not config
			then nil
			elseif isStream then Model.streamAt(config, options.track())
			else config.bursts[options.track() :: number]
		root.Visible = track ~= nil

		if not track then
			return 0
		end

		-- P500: with several Streams each Stream card gets the Burst header (number, eye, Delete).
		local plain = layout == "Cards"
			and (if isStream then Model.streamCount(config) <= 1 else single == true)

		local width = PanelScale.logicalSize(root).X
		local stackedHeader = not plain and width < 150
		local separateEye = plain and width < 150
		local ownId = binding:trackId(options.track())
		local expanded = plain or (ownId ~= nil and not binding.collapsed[ownId])
		local focused = ownId ~= nil and binding.expandedId == ownId
		local muted = binding:isMuted(options.track())

		-- Muted keeps full contrast; the orange eye and the tag say it (E2).
		Gui.groupOpacity(body, 0)
		header.Visible = not plain
		indexCircle.Visible = layout == "Cards" and not plain

		local number = if isStream then Model.streamNumber(options.track()) else options.track()
		indexLabel.Text = tostring(number)
		local numbered = layout == "Stack" and not isStream and config ~= nil and #config.bursts >= 2
		icon.Visible = not numbered
		badge.Visible = numbered
		badgeText.Text = tostring(number)

		badge.BackgroundTransparency = if numbered and focused then 0 else 0.8
		badgeText.TextColor3 = if numbered and focused then Gui.colors.onBurst else Gui.colors.curve
		local summary = Model.summary(track)

		if layout == "Cards" and not plain and not stackedHeader then
			if measuredSummary ~= summary then
				measuredSummary = summary
				summaryWidth =
					TextService:GetTextSize(summary, 11, Enum.Font.GothamMedium, Vector2.new(4096, 30)).X
			end

			local leftInset = if cardsBurst then 56 else 50
			local reserved = if muted then leftInset + 88 + 98 + 6 else leftInset + 88
			stackedHeader = width < reserved + summaryWidth
		end

		local countText = if config and not isStream
			then Model.valueText(config.bursts[options.track() :: number].count)
			else ""

		local streamTitle = if config and Model.streamCount(config) >= 2
			then "Stream " .. tostring(number)
			else "Stream"
		title.Text = if layout == "Cards" then summary else if isStream then streamTitle else countText

		subtitle.Text = if muted
			then "muted in preview"
			else if isStream then summary else string.sub(summary, #countText + 3)
		subtitle.TextColor3 = if muted then T.mutedText else Gui.colors.muted
		Gui.textMinimum(subtitle, 3)
		subtitle.Visible = layout == "Stack" and not expanded

		title.Position = UDim2.fromOffset(
			if layout == "Stack" then 52 elseif cardsBurst then 56 else 50,
			if layout == "Stack" and not expanded then 1 else 0
		)

		title.Size = UDim2.new(
			1,
			if layout == "Stack"
				then -105
				else (if expanded then -118 else -101) - (if cardsBurst then 6 else 0),
			0,
			if subtitle.Visible then 17 else 30
		)

		close.Visible, close.Active = not plain and (layout == "Stack" or expanded), not binding.readOnly
		down.Visible, right.Visible = expanded, not expanded
		eye.Size = UDim2.fromOffset(20, if layout == "Stack" then 20 else 24)
		eye.Position = if layout == "Stack"
			then UDim2.fromOffset(4, if expanded then 5 else 8)
			else if plain then UDim2.new(1, -28, 0, 7) else UDim2.new(1, -84, 0, 3)
		eye.Active = not binding.readOnly and (binding.controlled or binding:canMuteNative())
		eye.BackgroundTransparency = if muted then 0 else 1

		Gui.paint(eye, "BackgroundColor3", Gui.tint("noticeSurface", T.mutedFill))
		eyeOn.Visible, eyeOff.Visible = not muted, muted
		eye:SetAttribute("Hint", if muted then "Unmute in preview" else "Mute in preview")
		fields.root.Visible = expanded

		local titleLeft = if layout == "Stack" then 28 elseif cardsBurst then 56 else 50
		local stackedTitleWidth = math.max(1, width - titleLeft - 6)
		local extraTitleHeight = 0

		title.TextWrapped = stackedHeader

		if stackedHeader then
			if lastTitle ~= title.Text or lastTitleWidth ~= stackedTitleWidth then
				lastTitle, lastTitleWidth = title.Text, stackedTitleWidth
				lastTitleHeight = math.max(
					20,
					TextService:GetTextSize(
						title.Text,
						11,
						Enum.Font.GothamMedium,
						Vector2.new(stackedTitleWidth, 1000)
					).Y
				)
			end

			extraTitleHeight = lastTitleHeight - 20
		end

		local top = if plain
			then (if separateEye then 30 else 7)
			elseif stackedHeader then (if subtitle.Visible then 63 else 54) + extraTitleHeight
			elseif expanded then 30
			elseif layout == "Stack" then 36
			else 30

		mutedTag.Visible = muted and not plain and not subtitle.Visible
		if stackedHeader and mutedTag.Visible then
			top += 22
		end

		header.Size = UDim2.new(1, 0, 0, if plain then 30 else top)
		local left = if cardsBurst then 12 else 8
		fields.root.Position, fields.root.Size =
			UDim2.fromOffset(left, top), UDim2.new(1, -left - 8, 0, fields.root.Size.Y.Offset)

		if not isStream then
			fields.value.setIcon(plain)
		end

		fields.value.setTrailing(if plain and not separateEye then 56 else 28)
		local height = top + (if expanded then fields.render() + 8 else 0)
		eye.Size = UDim2.fromOffset(24, 24)

		if separateEye then
			eye.Position = UDim2.new(1, -32, 0, 3)
		elseif plain then
			eye.Position = UDim2.new(
				1,
				-32,
				0,
				top
					+ fields.value.area.Position.Y.Offset
					+ math.max(0, (fields.value.modeButton.Size.Y.Offset - 24) / 2)
			)
		end

		close.Size = UDim2.fromOffset(24, 24)
		close.Position = UDim2.new(1, -56, 0, 3)
		chevron.Position, chevron.Size = UDim2.new(1, -28, 0, 3), UDim2.fromOffset(24, 24)

		-- The muted tag sits left of the eye (Cards) or of Delete (Stack) and the
		-- title stops before it; a collapsed Stack card already says it in its subtitle.
		local tagRight = if layout == "Stack" then 60 else 88
		mutedTag.Position = if stackedHeader
			then UDim2.fromOffset(math.min(104, width - 6), 56 + extraTitleHeight)
			else UDim2.new(1, -tagRight, 0, 6)

		mutedTag.Size =
			UDim2.fromOffset(if stackedHeader then math.max(1, math.min(98, width - 12)) else 98, 18)

		-- The title's width is relative to the header, so its left offset counts too.
		local reserve = if mutedTag.Visible
			then title.Position.X.Offset + tagRight + mutedTag.Size.X.Offset + 6
			elseif layout == "Stack" then 112
			elseif cardsBurst then 144
			else 138
		title.Size = UDim2.new(1, -reserve, 0, if subtitle.Visible then 17 else 30)

		local iconLeft = if layout == "Stack"
			then (if stackedHeader then 16 else 38)
			elseif cardsBurst then 42
			else 36
		icon.Position = UDim2.fromOffset(iconLeft, if stackedHeader then 41 else 15)
		badge.Position = icon.Position

		indexCircle.Position = UDim2.fromOffset(if cardsBurst then 12 else 6, if stackedHeader then 33 else 7)
		subtitle.Position = UDim2.fromOffset(52, 17)
		subtitle.Size = UDim2.new(1, -100, 0, 14)

		if stackedHeader then
			eye.Position = UDim2.fromOffset(4, 3)
			title.Position, title.Size =
				UDim2.fromOffset(titleLeft, 31), UDim2.new(1, -titleLeft - 6, 0, 20 + extraTitleHeight)

			subtitle.Position, subtitle.Size =
				UDim2.fromOffset(titleLeft, 48 + extraTitleHeight), UDim2.new(1, -titleLeft - 6, 0, 14)
		end

		root.Size = UDim2.new(1, 0, 0, height)
		return height
	end

	return {
		root = root,
		body = body,
		fields = fields,
		header = header,
		title = title,
		subtitle = subtitle,
		eye = eye,
		close = close,
		actions = actions,
		render = render,
		settle = fields.settle,
		typing = fields.typing,
		cancel = fields.cancel,
	}
end

return Row
