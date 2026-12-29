--!strict
local Scale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Draft = require(script.Parent.TextDraft)
local Numeric = require(script.Parent.NumericControl)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)
local Tokens = require(script.Parent.DesignTokens).colors
local Danger = require(script.Parent.DesignTokens).presets.dangerText
local TextService = game:GetService("TextService")
local EdgeMarker = require(script.Parent.FieldEdgeMarker)
local Tooltip = require(script.Parent.Tooltip)

local Row = {}

export type Options = {
	read: () -> number?,
	change: (number) -> boolean,
	enabled: () -> boolean,
	context: (string) -> Draft.Context?,
	begin: () -> boolean,
	finish: (boolean) -> (),
	before: () -> boolean,
	trailing: () -> number,
}

function Row.new(parent: Frame, scope: Scope.Scope, input: Input.Input, options: Options)
	local root = Gui.frame(
		parent,
		{ Name = "ChanceRow", BackgroundTransparency = 1, Visible = false, Size = UDim2.new(1, 0, 0, 30) }
	)

	local caption = Gui.label(root, {
		Name = "Caption",
		Text = "Chance",
		TextSize = 12,
		TextMinimum = 3,
		TextColor3 = Gui.colors.dim,
		Size = UDim2.fromOffset(84, 30),
		Interactable = false,
	})

	local area =
		Gui.frame(root, { Name = "Values", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })

	local bar = Gui.button(area, "", {
		Name = "ChanceBar",
		Size = UDim2.new(1, 0, 0, 20),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		ZIndex = area.ZIndex + 3,
	})
	bar:SetAttribute("PFXCoordinateCanvas", "Chance")
	bar:SetAttribute("HintOnly", true)
	bar:SetAttribute("PFXLongHintDelay", true)

	Tooltip.attach(
		bar,
		"Chance — Drag to set how often the left number is picked instead of the right number.",
		scope
	)

	local track = Gui.frame(bar, {
		Name = "Track",
		AnchorPoint = Vector2.new(0, 0.5),
		Position = UDim2.fromScale(0, 0.5),
		Size = UDim2.new(1, 0, 0, 6),
		BackgroundColor3 = Gui.tint("secondaryInk", Gui.colors.dim),
		Interactable = false,
		ZIndex = bar.ZIndex,
	})
	Gui.corner(track, 3)

	local fill = Gui.frame(track, {
		Name = "PickA",
		Size = UDim2.fromScale(0.5, 1),
		BackgroundColor3 = Gui.tint("chanceA", Tokens.chanceA, nil, true),
		Interactable = false,
		ZIndex = bar.ZIndex + 1,
	})
	Gui.corner(fill, 3)

	local midpoint = Gui.frame(bar, {
		Name = "Midpoint",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(1, 16),
		BackgroundColor3 = Gui.colors.dim,
		Interactable = false,
		ZIndex = bar.ZIndex + 1,
	})

	local handle = Gui.frame(bar, {
		Name = "PickHandle",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(6, 18),
		BackgroundColor3 = Gui.colors.text,
		Interactable = false,
		ZIndex = bar.ZIndex + 2,
	})
	Gui.corner(handle, 3)

	handle:SetAttribute("PFXControlKind", "Knob")
	local card: Instance? = parent
	while card and (not card:IsA("GuiObject") or card.BackgroundTransparency == 1) do
		card = card.Parent
	end

	local background = if card and card:IsA("GuiObject") then card else nil
	local border = Gui.stroke(handle, if background then background.BackgroundColor3 else Gui.colors.panel, 2)
	border:SetAttribute("PFXBackdropMask", true)

	if background then
		scope:track(background:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
			if border.Parent then
				border.Color = background.BackgroundColor3
			end
		end))
	end

	local boxes: { TextBox } = {}

	type PercentDraft = {
		enableLive: (Draft.LiveNumber) -> (),
		capture: () -> (),
		commit: () -> boolean,
		cancel: () -> (),
		editing: () -> boolean,
		retain: () -> boolean,
	}

	local drafts: { PercentDraft } = {}
	local strokes: { UIStroke } = {}
	local hovered: { boolean } = {}
	local units: { TextLabel } = {}
	local chipNumbers: { Numeric.Control } = {}
	local function paintChip(side: number)
		if scope.destroyed then
			return
		end

		local box = boxes[side]
		local blocked = not options.enabled() or input:modalBlocked(box)
		local focused = box:IsFocused() and not blocked
		Gui.paint(
			strokes[side],
			"Color",
			if focused or (not blocked and chipNumbers[side] and chipNumbers[side].pressed)
				then Gui.tint("selectedStroke", Gui.colors.accent)
				elseif drafts[side] and drafts[side].retain() then Danger
				elseif hovered[side] and not blocked then Gui.tint("selectedStroke", Gui.colors.accent)
				else Gui.tint("chipStroke", Tokens.chipStroke)
		)

		box.TextColor3 = if focused
			then Gui.colors.text
			elseif side == 1 then Gui.colors.accent
			else Gui.colors.muted
		Gui.textMinimum(box, if side == 2 and not focused then 3 else 4.5)
	end

	local function placeUnit(side: number)
		local width =
			TextService:GetTextSize(boxes[side].Text, 12, Enum.Font.RobotoMono, Vector2.new(1000, 24)).X
		units[side].Position = UDim2.fromOffset(4 + (48 - 14) / 2 + width / 2 + 2, 0)
	end

	local function setHover(side: number, value: boolean)
		hovered[side] = value and not input:modalBlocked(boxes[side])
		paintChip(side)
	end

	local function sideValue(side: number): number?
		local n = options.read()
		return if n then (if side == 1 then math.round(n) else 100 - math.round(n)) else nil
	end

	local function writeSide(side: number, text: string): boolean
		local n = Arithmetic.evaluate(text:gsub("%%$", ""), sideValue(side))
		if not n or not options.enabled() then
			return false
		end

		n = math.clamp(math.round(n), 0, 100)
		return options.change(if side == 1 then n else 100 - n)
	end

	-- Adds the percent field of one side.
	local function addSide(side: number)
		local box = Gui.textbox(area, {
			Name = if side == 1 then "LeftPercent" else "RightPercent",
			TextEditable = false,
			Text = "50",
			TextSize = 12,
			Font = Enum.Font.RobotoMono,
			TextXAlignment = Enum.TextXAlignment.Center,
			BackgroundTransparency = 0,
			BackgroundColor3 = Gui.tint("insetField", Tokens.insetField),
			Size = UDim2.fromOffset(48, 24),
			ZIndex = bar.ZIndex + 3,
		})
		box:SetAttribute("PFXCoordinateCanvas", "Chance")

		boxes[side] = box
		box:SetAttribute("PFXOwnHoverStroke", true)
		box:SetAttribute("PFXLongHintDelay", true)

		Tooltip.attach(
			box,
			if side == 1
				then "Left value chance — Percent chance to pick the first number."
				else "Right value chance — Percent chance to pick the second number.",
			scope
		)

		strokes[side] = Gui.stroke(box, Gui.tint("chipStroke", Tokens.chipStroke))
		EdgeMarker.new(
			box,
			if side == 1
				then Gui.tint("chanceA", Tokens.chanceA, nil, true)
				else Gui.tint("secondaryInk", Gui.colors.dim),
			4 -- Preserve the existing TextBox padding; align only the edge band.
		)

		local padding = Instance.new("UIPadding")
		padding.PaddingLeft, padding.PaddingRight = UDim.new(0, 4), UDim.new(0, 10)
		padding.Parent = box

		units[side] = Gui.label(box, {
			Name = "Unit",
			Text = "%",
			TextSize = 11,
			TextMinimum = 3,
			TextColor3 = Gui.colors.dim,
			Size = UDim2.fromOffset(10, 24),
			Interactable = false,
			TextTruncate = Enum.TextTruncate.None,
			ZIndex = box.ZIndex + 1,
		})

		scope:track(box:GetPropertyChangedSignal("Text"):Connect(function()
			placeUnit(side)
		end))

		scope:track(box.MouseEnter:Connect(function()
			setHover(side, true)
		end))

		scope:track(box.MouseLeave:Connect(function()
			setHover(side, false)
		end))

		local owned = side
		drafts[side] = Draft.bind(box, scope, function()
			return options.context("chance" .. owned)
		end, function(text)
			return writeSide(owned, text)
		end, function()
			return sideValue(owned)
		end, function()
			return 1
		end)
	end

	for side = 1, 2 do
		addSide(side)
	end

	scope:track(input.modalChanged.Event:Connect(function()
		for side, box in boxes do
			if hovered[side] or box:IsFocused() or (chipNumbers[side] and chipNumbers[side].pressed) then
				setHover(side, hovered[side] == true)
			end
		end
	end))

	local function settle(): boolean
		for i, box in boxes do
			if box:IsFocused() or drafts[i].editing() or drafts[i].retain() then
				if not drafts[i].commit() then
					return false
				end

				box:ReleaseFocus(false)
				box.TextEditable = false
			end
		end

		return true
	end

	local render: (number, number) -> number
	local press: (InputObject) -> ()
	local lastLeft, lastHeight = 84, 30

	local function focus(side: number): boolean
		local box = boxes[side]

		if not options.enabled() then
			return false
		end

		if box:IsFocused() then
			return true
		end

		if not options.before() then
			return false
		end

		if input.wheel then
			input.wheel.finish(false)
		end

		local n = sideValue(side)
		if n == nil then
			return false
		end

		box.Text = tostring(math.round(n))
		box.TextEditable = true
		Numeric.selectAll(box)

		return true
	end

	for side, box in boxes do
		local wheelLease: Draft.Context? = nil

		local function context(): Draft.Context?
			return options.context("chance" .. side)
		end

		local function change(n: number): boolean
			local ok = options.change(if side == 1 then n else 100 - n)
			if ok then
				wheelLease = context()
			end

			return ok
		end

		chipNumbers[side] = Numeric.attach(box, input, scope, {
			visualChanged = function()
				paintChip(side)
			end,

			read = function()
				return sideValue(side)
			end,

			clamp = function(n)
				return math.clamp(math.round(n), 0, 100)
			end,

			step = function()
				return 1
			end,

			steps = { 10, 1 },
			initialStep = 1,

			format = function(n)
				return string.format("%d", n)
			end,

			context = context,

			beforeDrag = function()
				drafts[side].cancel()
				box:ReleaseFocus(false)
			end,

			begin = function()
				local ok = options.enabled() and options.begin()
				if ok then
					wheelLease = context()
				end

				return ok
			end,

			change = change,

			finish = function(cancel)
				options.finish(cancel)
				wheelLease = nil
			end,

			wheel = {
				steps = function()
					return { base = 2, shift = 10, ctrl = 1 }
				end,

				prepare = options.before,

				valid = function()
					if not options.enabled() then
						return false
					end

					if not wheelLease then
						return true
					end

					local current = context()

					return current ~= nil
						and current.owner == wheelLease.owner
						and current.epoch == wheelLease.epoch
						and current.revision == wheelLease.revision
						and current.keyId == wheelLease.keyId
				end,

				pending = function()
					return drafts[side].retain()
				end,
			},
		})

		drafts[side].enableLive(chipNumbers[side].options)
		scope:track(box.Focused:Connect(function()
			paintChip(side)
		end))

		scope:track(box.FocusLost:Connect(function()
			task.defer(function()
				if not scope.destroyed then
					render(lastLeft, lastHeight)
				end
			end)
		end))
	end

	local function changeAt(position: Vector2): boolean
		local n = math.clamp(position.X / math.max(1, Scale.logicalSize(bar).X) * 100, 0, 100)
		return options.change(if math.abs(n - 50) <= 2 then 50 else math.round(n))
	end

	local function hitTarget(position: Vector2): number
		for side, box in boxes do
			local p = Scale.mapPoint(position, bar, box)
			local size = Scale.logicalSize(box)
			if p.X >= 0 and p.X <= size.X and p.Y >= 0 and p.Y <= size.Y then
				return side
			end
		end

		return 0
	end

	press = function(event: InputObject)
		if Input.isButton(event, "Right") and input.active and input.activeSurface == bar then
			input:finish(true)
			input:blockPress(event)
			return
		end

		if
			event.UserInputType == Enum.UserInputType.MouseButton1
			and input.state == "Wheel"
			and input.wheel
		then
			input.wheel.finish(false)
		end

		if
			event.UserInputType ~= Enum.UserInputType.MouseButton1
			or input.active
			or not options.enabled()
		then
			return
		end

		local point = input:position(bar)
		local side = hitTarget(point)
		if input:isBlocked(event, if side == 0 then bar else boxes[side]) then
			return
		end

		if side ~= 0 then
			local numeric = chipNumbers[side]
			if numeric and numeric.press then
				numeric.press(event)
			end

			return
		end

		if not options.before() then
			return
		end

		if input.wheel then
			input.wheel.finish(false)
		end

		local lease = options.context("chancebar")
		local started = false
		local function move(position: Vector2)
			local current = options.context("chancebar")
			if
				not lease
				or not current
				or current.epoch ~= lease.epoch
				or current.keyId ~= lease.keyId
				or current.revision ~= lease.revision
			then
				input:finish(true)
				return
			end

			if not started then
				started = options.begin()
				if not started then
					input:finish(true)
					return
				end
			end

			if changeAt(position) then
				lease = options.context("chancebar")
			end
		end

		input:begin(event, bar, move, function(cancel)
			if started then
				options.finish(cancel)
			end
		end)

		move(input:position(bar))
	end

	scope:track(bar.InputBegan:Connect(press))
	local wheelLease: Draft.Context? = nil
	local wheelSpec = {
		visual = track,
		hoverColor = Gui.tint("selectedStroke", Gui.colors.accent),
		read = options.read,

		begin = function(): boolean
			local ok = options.enabled() and options.begin()
			if ok then
				wheelLease = options.context("chancewheel")
			end

			return ok
		end,

		change = function(n: number): boolean
			local ok = options.change(math.round(n))
			if ok then
				wheelLease = options.context("chancewheel")
			end

			return ok
		end,

		finish = function(cancel: boolean)
			options.finish(cancel)
			wheelLease = nil
		end,

		clamp = function(n: number): number
			return math.clamp(math.round(n), 0, 100)
		end,

		steps = function()
			return { base = 2, shift = 10, ctrl = 1 }
		end,

		prepare = options.before,

		valid = function(): boolean
			if not options.enabled() then
				return false
			end

			if not wheelLease then
				return true
			end

			local c = options.context("chancewheel")

			return c ~= nil
				and c.owner == wheelLease.owner
				and c.epoch == wheelLease.epoch
				and c.revision == wheelLease.revision
				and c.keyId == wheelLease.keyId
		end,

		format = function(n: number): string
			return tostring(math.round(n)) .. "%"
		end,
	}

	local wheel = if input.wheel then input.wheel.attach({ bar }, wheelSpec, scope) else nil

	render = function(left: number, height: number): number
		lastLeft, lastHeight = left, height
		local stacked = left == 0
		local top = if stacked then 18 else 0
		local trailing = options.trailing()
		local width = Scale.logicalSize(root).X - left - trailing
		local narrow = width < 124
		local stackChips = width < 100
		local barWidth = math.max(24, width - 116)
		local barY = if stackChips then 56 elseif narrow then 28 else height / 2 - 10
		local bodyHeight = math.max(height, barY + 20)
		root.Size = UDim2.new(1, 0, 0, top + bodyHeight)

		caption.Size = if stacked then UDim2.new(1, 0, 0, 16) else UDim2.fromOffset(left, height)
		area.Position, area.Size = UDim2.fromOffset(left, top), UDim2.new(1, -left - trailing, 0, bodyHeight)
		bar.AnchorPoint = Vector2.new(0.5, 0)
		bar.Position, bar.Size = UDim2.new(0.5, 0, 0, barY), UDim2.fromOffset(barWidth, 20)
		midpoint.Size = UDim2.new(1.5 / barWidth, 0, 0, 16)

		local pick = options.read() or 50
		fill.Size, handle.Position = UDim2.fromScale(pick / 100, 1), UDim2.fromScale(pick / 100, 0.5)

		for side, box in boxes do
			box.AnchorPoint = Vector2.new(if side == 1 then 0 else 1, 0)
			local chipY = if not narrow then height / 2 - 12 elseif side == 2 and stackChips then 28 else 0
			box.Position = UDim2.new(if side == 1 then 0 else 1, 0, 0, chipY)
			box.Size = UDim2.fromOffset(48, 24)
			box.TextEditable = options.enabled() and box:GetAttribute("NumericCapture") ~= true
			if
				not box:IsFocused()
				and not drafts[side].editing()
				and not drafts[side].retain()
				and not chipNumbers[side].dragging
			then
				box.Text = tostring(if side == 1 then math.round(pick) else 100 - math.round(pick))
			end

			paintChip(side)
			placeUnit(side)
		end

		return root.Size.Y.Offset
	end

	return {
		root = root,
		caption = caption,
		area = area,
		bar = bar,
		track = track,
		fill = fill,
		handle = handle,
		midpoint = midpoint,
		box = boxes[1],
		rightBox = boxes[2],
		draft = drafts[1],
		rightDraft = drafts[2],
		focus = focus,
		hover = setHover,
		press = press,
		hitTarget = hitTarget,
		render = render,
		settle = settle,
		numeric = { wheel = wheel, options = wheelSpec },
		chips = chipNumbers,

		typing = function()
			for i, box in boxes do
				if box:IsFocused() or drafts[i].editing() or drafts[i].retain() then
					return true
				end
			end

			return false
		end,

		cancel = function()
			for i, box in boxes do
				drafts[i].cancel()
				box:ReleaseFocus(false)
				box.TextEditable = false
			end
		end,
	}
end

return Row
