--!strict
local Help = require(script.Parent.HelpContent)

local modeHelp = assert(Help.working("Value mode"))

local PanelScale = require(script.Parent.PanelScale)
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Model = require(script.Parent.Parent.studio.SpawnModel)
local Cell = require(script.Parent.EmitterNumber)
local Context = require(script.Parent.EmitterContext)
local Action = require(script.Parent.ActionLease)
local Numeric = require(script.Parent.NumericControl)
local Format = require(script.Parent.Parent.editor.NumberFormat)
local RangeText = require(script.Parent.Parent.editor.RangeText)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)
local Steps = require(script.Parent.WheelSteps)
local Tokens = require(script.Parent.DesignTokens).colors
local ChangedMark = require(script.Parent.ChangedMark)
local ChanceRow = require(script.Parent.ValueChanceRow)
local ScrollFieldClip = require(script.Parent.ScrollFieldClip)
local EdgeMarker = require(script.Parent.FieldEdgeMarker)
local Tooltip = require(script.Parent.Tooltip)

local Field = {}
local defaultHold = 0.25

local defaultHoldHint =
	"New pick every: the stream keeps each picked rate this long, then picks again. Default: 0.25 s."

local changedHoldHint = "Default: 0.25 s. Right-click to reset."

local function same(a: Schema.Value?, b: Schema.Value?): boolean
	if not a or not b then
		return a == b
	end

	local function bounds(v: Schema.Value): (number, number, number, number)
		if v.kind == "Fixed" then
			return 1, v.a, v.a, 0
		elseif v.kind == "Between" then
			local left, right = Model.valueSides(v)
			return 2, left, right, 0
		end

		return 3, v.a, v.b, v.pick
	end

	local ka, a1, a2, ap = bounds(a)
	local kb, b1, b2, bp = bounds(b)
	return ka == kb and a1 == b1 and a2 == b2 and ap == bp
end

type HoldOptions = { read: () -> number?, write: (number) -> boolean, enabled: () -> boolean }

export type Options = {
	caption: string,
	captionWidth: number?,
	modeCommand: string?,
	trackTitle: string?,
	unit: string?,
	kind: string,
	min: number,
	max: number,
	integer: boolean?,
	field: string,
	track: () -> string | number,
	read: () -> Schema.Value?,
	native: () -> boolean,
	life: boolean?,
	icon: string?,
	eye: boolean?,
	hint: (TextButton, string) -> (),
	changed: (() -> ())?,
	settle: (() -> boolean)?,
	rowHeight: (() -> number)?,
	hold: HoldOptions?,
	-- Value a new emitter / new track starts with; shows the changed dot (E3).
	default: (() -> Schema.Value?)?,
}

function Field.new(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	options: Options
)
	local root =
		Gui.frame(parent, { Name = options.field, Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1 })

	local captionWidth = options.captionWidth or 84
	local caption = Gui.button(root, options.caption, {
		Name = "Caption",
		Size = UDim2.fromOffset(captionWidth, 24),
		BackgroundTransparency = 1,
		TextSize = 12,
		Font = Enum.Font.Gotham,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutoButtonColor = false,
	})

	local captionPadding = Instance.new("UIPadding")
	captionPadding.Name, captionPadding.Parent = "TargetPadding", caption
	local captionIcon: Frame? = nil
	local captionText: TextLabel? = nil

	local function addCaptionIcon(name: string)
		caption.Text = ""
		captionText = Gui.label(caption, {
			Name = "CaptionText",
			Text = options.caption,
			TextSize = 12,
			TextColor3 = Gui.colors.muted,
			Position = UDim2.fromOffset(18, 0),
			Size = UDim2.new(1, -18, 1, 0),
		})

		local icon = Icons.mount(caption, name, Gui.colors.muted, 14)
		icon.AnchorPoint, icon.Position = Vector2.new(0, 0.5), UDim2.fromScale(0, 0.5)
		captionIcon = icon
	end

	if options.icon then
		addCaptionIcon(options.icon)
	end

	local trailing = if options.eye then 56 else 28
	local area = Gui.frame(root, {
		Name = "Values",
		Position = UDim2.fromOffset(captionWidth, 0),
		Size = UDim2.new(1, -captionWidth - trailing, 0, 24),
		BackgroundTransparency = 1,
	})

	local modeButton = Gui.button(root, "", {
		Name = "ValueMode",
		Position = UDim2.new(1, -trailing + 4, 0, 0),
		Size = UDim2.fromOffset(22, 24),
		BackgroundColor3 = Gui.tint("modeBtnFill", Tokens.modeBtnFill),
	})
	ScrollFieldClip.track(modeButton, scope)

	local modeIcons: { [string]: Frame } = {}

	for _, kind in { "Fixed", "Between", "Either" } do
		modeIcons[kind] = Icons.mount(
			modeButton,
			if kind == "Fixed"
				then "ValueFixed"
				else if kind == "Between" then "ValueBetween" else "ValueEither",
			Gui.colors.muted,
			16
		)
	end

	local dash = Gui.frame(area, {
		Name = "BetweenDash",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		Size = UDim2.fromOffset(8, 1.5),
		BackgroundColor3 = Gui.tint("secondaryInk", Gui.colors.dim),
	})

	local either = Gui.label(area, {
		Name = "Or",
		Text = if options.life then "/" else "or",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		Size = UDim2.fromOffset(12, 24),
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Center,
		TextColor3 = Gui.colors.dim,
		TextMinimum = 3,
	})

	local cells: { any } = {}
	local generation = 0
	local renderedKey = ""

	local function key(): string
		return if options.life
			then "life"
			else (binding:trackId(options.track()) or "missing") .. ":" .. options.field
	end

	local function context(side: string)
		return Context.read(binding, key() .. ":" .. side)
	end

	local function raw(): Schema.Value?
		return options.read()
	end

	local function mode(): string
		local v = raw()
		return if v then v.kind else "Fixed"
	end

	local function value(): Schema.Value?
		return raw()
	end

	local function enabled(): boolean
		return not scope.destroyed
			and binding.target ~= nil
			and (options.life == true or not binding.readOnly)
			and value() ~= nil
	end

	local function changed()
		if options.changed then
			options.changed()
		end
	end

	local function apply(v: Schema.Value): boolean
		local ok = if options.life
			then binding:setLife(v)
			else binding:setValue(options.track(), options.field, v)
		if ok then
			changed()
		end

		return ok
	end

	local function readSide(side: number): number?
		local v = value()
		if not v then
			return nil
		end

		local left, right = Model.valueSides(v)
		return Format.native(if side == 1 then left else right)
	end

	local function writeSide(side: number, n: number): boolean
		local v = value()
		if not v then
			return false
		end

		if v.kind == "Fixed" then
			return apply({ kind = "Fixed", a = n })
		end

		if v.kind == "Either" then
			return apply({
				kind = "Either",
				a = if side == 1 then n else v.a,
				b = if side == 2 then n else v.b,
				pick = v.pick,
			})
		end

		local left, right = Model.valueSides(v)
		return apply(Model.between(if side == 1 then n else left, if side == 2 then n else right))
	end

	local function message(text: string)
		binding.message = text
		binding:emit()
	end

	local function applyText(side: number, text: string): boolean
		local v = value()
		if not v or not enabled() then
			return false
		end

		local explicit = string.find(text, "~", 1, true) ~= nil
		if not explicit and v.kind ~= "Between" and not string.find(text, "..", 1, true) then
			local n, err = Arithmetic.evaluate(text, readSide(side))
			if n == nil then
				message(err or "Enter a finite number.")
				return false
			end

			return writeSide(
				side,
				math.clamp(if options.integer then math.round(n) else n, options.min, options.max)
			)
		end

		local bounds, warning = RangeText.evaluate(text, {
			min = readSide(1) or 0,
			max = readSide(2) or 0,
		}, options.min, options.max, options.integer, if v.kind == "Fixed" then nil else side, true)
		if not bounds then
			message(warning or "Enter a valid range.")
			return false
		end

		local ok = apply(
			if v.kind == "Either"
				then { kind = "Either", a = bounds.min, b = bounds.max, pick = v.pick }
				else Model.between(bounds.min, bounds.max)
		)
		if ok and warning then
			message(warning)
		end

		return ok
	end

	local function shifted(delta: number): RangeText.Range?
		local v = value()
		if not v or v.kind == "Fixed" then
			return nil
		end

		local a, b = Model.valueSides(v)

		return RangeText.shift(
			{ min = Format.native(a), max = Format.native(b) },
			delta,
			options.min,
			options.max,
			options.integer
		)
	end

	local function shift(delta: number): boolean
		local v = value()
		local bounds = shifted(delta)

		return enabled()
			and bounds ~= nil
			and v ~= nil
			and apply(
				if v.kind == "Either"
					then { kind = "Either", a = bounds.min, b = bounds.max, pick = v.pick }
					else Model.between(bounds.min, bounds.max)
			)
	end

	local function defaultValue(): Schema.Value?
		local default = if options.default then options.default() else nil
		local current = raw()
		if not default or not current then
			return nil
		end

		local a, b = Model.valueSides(default)

		return if current.kind == "Fixed"
			then { kind = "Fixed", a = a }
			else if current.kind == "Between"
				then Model.between(a, b)
				else {
					kind = "Either",
					a = a,
					b = b,
					pick = if default.kind == "Either" then default.pick else 50,
				}
	end

	local function isDefault(): boolean
		local default = defaultValue()
		return default ~= nil and same(raw(), default)
	end

	local mark: ChangedMark.Mark? = nil

	-- Adds the number field of one side.
	local function addCell(i: number)
		local gesture = Context.gesture(binding, "Edit " .. options.caption)
		cells[i] = Cell.new(area, scope, input, {
			name = if i == 1 then "A" else "B",
			unit = options.unit,
			kind = options.kind,
			low = options.min,
			high = options.max,
			integer = options.integer,

			context = function()
				return context(tostring(i))
			end,

			read = function()
				return readSide(i)
			end,

			change = function(n)
				return writeSide(i, n)
			end,

			wheelChange = function(n)
				return if mode() ~= "Fixed"
						and MouseGestures.held("rangeSide", input.mouseSettings, input.modifiers)
					then shift(n - (readSide(i) or n))
					else writeSide(i, n)
			end,

			wheelClamp = function(n)
				if
					mode() ~= "Fixed"
					and MouseGestures.held("rangeSide", input.mouseSettings, input.modifiers)
				then
					local bounds = shifted(n - (readSide(i) or n))
					if bounds then
						return if i == 1 then bounds.min else bounds.max
					end
				end

				return n
			end,

			applyText = function(text)
				return applyText(i, text)
			end,

			begin = gesture.begin,
			finish = gesture.finish,
			enabled = enabled,
			native = options.native,

			muted = function()
				return isDefault()
			end,

			caption = if i == 1 then caption else nil,

			captionHit = function()
				return options.icon == "ModeBurst" or captionIcon == nil or not input:inside(captionIcon)
			end,

			captionRight = if i == 1
				then function(): boolean
					return mark ~= nil and mark.right()
				end
				else nil,
		})
	end

	for i = 1, 2 do
		addCell(i)
	end

	mark = if options.default
		then ChangedMark.attach(caption, function()
			return options.default ~= nil and not isDefault()
		end, function()
			local default = defaultValue()
			return default ~= nil and enabled() and apply(default)
		end, function()
			local default = defaultValue()
			return if default then Model.valueText(default) .. (options.unit or "") else ""
		end)
		else nil

	-- A drag on the dash between two values moves both of them.
	local function addRangeShift()
		local separator = Gui.textbox(area, {
			Name = "RangeShift",
			Text = "",
			AnchorPoint = Vector2.new(0.5, 0),
			Position = UDim2.fromScale(0.5, 0),
			Size = UDim2.fromOffset(16, 24),
			BackgroundTransparency = 1,
			TextEditable = false,
			Visible = false,
		})

		local rangeGesture = Context.gesture(binding, "Shift " .. options.caption)
		local rangeNumeric = Numeric.attach(separator, input, scope, {
			gestureOnly = true,

			context = function()
				return context("range")
			end,

			read = function()
				return if mode() == "Between" and enabled() then readSide(1) else nil
			end,

			step = function()
				return Steps.get(options.kind).base
			end,

			steps = if options.integer then { 100, 10, 1 } else { 1, 0.1, 0.01 },
			initialStep = if options.integer then 1 else 0.1,

			clamp = function(n)
				local bounds = shifted(n - (readSide(1) or n))
				return if bounds then bounds.min else (readSide(1) or n)
			end,

			begin = rangeGesture.begin,

			change = function(n)
				return shift(n - (readSide(1) or n))
			end,

			finish = rangeGesture.finish,
			format = Format.short,
		})

		return separator, rangeNumeric
	end

	local separator, rangeNumeric = addRangeShift()

	local markers = {}

	for i = 1, 2 do
		markers[i] = EdgeMarker.new(
			cells[i].box,
			if i == 1
				then Gui.tint("chanceA", Tokens.chanceA, nil, true)
				else Gui.tint("secondaryInk", Gui.colors.dim)
		)
	end

	local function makeHold(details: HoldOptions)
		local chip = Gui.frame(root, {
			Name = "HoldChip",
			Size = UDim2.fromOffset(64, 30),
			BackgroundTransparency = 1,
			Visible = false,
		})

		local hit = Gui.button(chip, "", {
			Name = "HoldCaption",
			Size = UDim2.fromOffset(18, 30),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
		})

		local gesture = Context.gesture(binding, "Edit New pick every")

		local function canEdit(): boolean
			return mode() ~= "Fixed" and details.enabled() and enabled()
		end

		local cell = Cell.new(chip, scope, input, {
			name = "Hold",
			unit = "s",
			kind = "Hold",
			low = 0.05,
			high = 5,
			integer = false,
			leftInset = 18,
			read = details.read,
			change = details.write,

			muted = function()
				local current = details.read()
				return current == nil or current == defaultHold
			end,

			caption = hit,

			captionRight = function()
				local current = details.read()
				return current ~= nil and current ~= defaultHold and canEdit() and details.write(defaultHold)
			end,

			begin = gesture.begin,
			finish = gesture.finish,
			enabled = canEdit,

			context = function()
				return context("hold")
			end,
		})

		hit.ZIndex = cell.box.ZIndex + 5
		local glyph = Icons.mount(hit, "Timer", Gui.colors.muted, 12, nil, true)
		glyph.AnchorPoint, glyph.Position = Vector2.new(0, 0.5), UDim2.new(0, 6, 0.5, 0)
		hit:SetAttribute("HintOnly", true)
		options.hint(hit, defaultHoldHint)
		Tooltip.gestures(cell.box, "", defaultHoldHint, scope)

		return { chip = chip, caption = hit, icon = glyph, cell = cell, read = details.read }
	end

	local holdControl = if options.hold then makeHold(options.hold) else nil
	local settle: () -> boolean
	local chanceGesture = Context.gesture(binding, "Edit chance")

	local function readPick(): number?
		local v = value()
		return if v and v.kind == "Either" then v.pick else nil
	end

	local function writePick(n: number): boolean
		local v = value()
		return v ~= nil and v.kind == "Either" and apply({ kind = "Either", a = v.a, b = v.b, pick = n })
	end

	local chance = ChanceRow.new(root, scope, input, {
		read = readPick,
		change = writePick,
		enabled = enabled,
		context = context,
		begin = chanceGesture.begin,
		finish = chanceGesture.finish,

		before = function()
			return settle()
		end,

		trailing = function()
			return trailing
		end,
	})

	settle = function(): boolean
		for _, cell in cells do
			if not cell.settle() then
				return false
			end
		end

		if holdControl and not holdControl.cell.settle() then
			return false
		end

		return chance.settle()
	end

	local registry = Registry.of(root)
	if registry then
		registry:exclude(caption, options.caption, "Number")

		for _, cell in cells do
			registry:exclude(cell.box, options.caption, "Number")
		end

		registry:exclude(separator, options.caption, "Number")
		registry:exclude(chance.box, "Chance", "Number")
		registry:exclude(chance.rightBox, "Chance", "Number")

		if holdControl then
			registry:exclude(holdControl.cell.box, "New pick every", "Number")
			registry:exclude(holdControl.caption, "New pick every", "Number")
		end
	end

	local function cycle(): boolean
		if input.wheel then
			input.wheel.finish(false)
		end

		if not settle() or (options.settle and not options.settle()) or not enabled() then
			return false
		end

		local v = value()
		if not v then
			return false
		end

		local nextValue = Model.cycleValue(v, options.integer)
		if
			options.life
			and nextValue.kind == "Either"
			and (
				not binding.features.lifeEitherBurst
				or (binding.config and binding.config.stream and not binding.features.lifeEitherStream)
			)
		then
			nextValue = { kind = "Fixed", a = nextValue.a }
		end

		local ok = apply(nextValue)
		if ok and nextValue.kind == "Between" then
			cells[2].setVisible(true)

			-- A mode change preserves the value without entering a numeric draft.
			cells[2].box.SelectionStart = -1
		end

		return ok
	end

	local action = Action.bind(modeButton, scope, input, function()
		return context("mode")
	end, function()
		return generation
	end, function()
		return settle()
	end, cycle)

	if options.modeCommand == "Emitter.Track.Stream.ValueMode" then
		Registry.tag(modeButton, options.modeCommand)
	elseif registry then
		registry:exclude(modeButton, options.caption, "EmitterTrack")
	end

	local function render(): number
		if renderedKey ~= key() then
			renderedKey = key()
			generation += 1

			for _, cell in cells do
				cell.cancel()
			end

			if holdControl then
				holdControl.cell.cancel()
			end

			chance.cancel()
		end

		local kind = mode()
		local split = kind ~= "Fixed"
		local holdVisible = holdControl ~= nil and split
		local reserve = if holdVisible then 70 else 0
		local height = if options.rowHeight then options.rowHeight() else 30
		local width = math.max(0, PanelScale.logicalSize(root).X)
		local inline = width - captionWidth - trailing - reserve >= (if split then 128 else 56)
		local left, top = if inline then captionWidth else 0, if inline then 0 else 20
		local ownLine = holdVisible and not inline and width - left - trailing - reserve < 56
		local areaInset = left + trailing + (if ownLine then 0 else reserve)
		local areaWidth = width - areaInset
		local vertical = split and areaWidth < 128
		local valuesHeight = if vertical then height * 2 + 18 else height
		local rowsHeight = top + valuesHeight + (if ownLine then height + 6 else 0)

		captionPadding.PaddingBottom = UDim.new(0, if inline then 0 else 4)
		caption:SetAttribute("PFXTransparentTarget", not inline)

		caption.Size =
			UDim2.fromOffset(if inline then captionWidth else width, if inline then height else top)

		area.Position, area.Size = UDim2.fromOffset(left, top), UDim2.new(1, -areaInset, 0, valuesHeight)
		modeButton.Position, modeButton.Size =
			UDim2.new(1, -trailing + 4, 0, top), UDim2.fromOffset(24, height)

		either.Size, separator.Size =
			UDim2.fromOffset(12, if vertical then 18 else height),
			UDim2.fromOffset(16, if vertical then 18 else height)

		either.Position, separator.Position =
			UDim2.new(0.5, 0, 0, if vertical then height else 0),
			UDim2.new(0.5, 0, 0, if vertical then height else 0)

		dash.Position = if vertical then UDim2.new(0.5, 0, 0, height + 9) else UDim2.fromScale(0.5, 0.5)
		chance.root.Position = UDim2.fromOffset(0, rowsHeight + 4)
		local chanceHeight = if kind == "Either" then chance.render(left, height) else 0
		root.Size = UDim2.new(1, 0, 0, rowsHeight + (if kind == "Either" then chanceHeight + 4 else 0))

		if holdControl then
			holdControl.chip.Visible = holdVisible
			holdControl.cell.setVisible(holdVisible)

			if holdVisible then
				holdControl.chip.Position = if ownLine
					then UDim2.fromOffset(left + areaWidth - 64, top + valuesHeight + 6)
					else UDim2.fromOffset(left + areaWidth + 6, top)
				holdControl.chip.Size = UDim2.fromOffset(64, height)
				holdControl.caption.Size = UDim2.fromOffset(18, height)
				local current = holdControl.read()
				local isChanged = current ~= nil and current ~= defaultHold
				Icons.color(holdControl.icon, if isChanged then Gui.colors.accent else Gui.colors.muted)

				local hint = if isChanged then changedHoldHint else defaultHoldHint
				holdControl.caption:SetAttribute("Hint", hint)
				holdControl.cell.box:SetAttribute("Hint", hint)
				holdControl.cell.render()
			else
				holdControl.cell.cancel()
			end
		end

		if mark then
			mark.render()
		end

		for i, cell in cells do
			cell.box.Size = if vertical
				then UDim2.new(1, 0, 0, height)
				else if split then UDim2.new(0.5, -8, 1, 0) else UDim2.fromScale(1, 1)

			cell.box.Position = if i == 1
				then UDim2.fromOffset(0, 0)
				else if vertical then UDim2.fromOffset(0, height + 18) else UDim2.new(0.5, 8, 0, 0)
			cell.setVisible(i == 1 or split)
			markers[i].Visible = kind == "Either"
			cell.render()
		end

		dash.Visible, either.Visible = kind == "Between", kind == "Either"
		separator.Visible = kind == "Between"

		for name, icon in modeIcons do
			icon.Visible = name == kind
			Icons.color(icon, Gui.colors.muted)
		end

		modeButton.Active = enabled()
		Gui.paint(modeButton, "BackgroundColor3", Gui.tint("modeBtnFill", Tokens.modeBtnFill))
		chance.root.Visible = kind == "Either"

		return root.Size.Y.Offset
	end

	local help = modeHelp

	if options.field == "rate" then
		help = table.clone(modeHelp)
		help.paragraphs = {
			{
				text = "Between and Either pick a rate and hold it for the time in the timer field next to the numbers (0.25 s by default), then pick again. Either 5 at 80% and 50 at 20% mostly flows at 5 with short bursts of 50.",
			},
		}
		help.width = 252
	end

	options.hint(modeButton, Help.plain(help))
	Help.apply(modeButton, help)

	local function visibleNumericCount(): number
		return if mode() == "Fixed" then 1 else if holdControl then 3 else 2
	end

	local function focusStep(from: number, backwards: boolean): boolean
		local numbers = visibleNumericCount()
		local last = numbers + (if mode() == "Either" then 2 else 0)
		local destination = from + (if backwards then -1 else 1)
		if from < 1 or from > last or destination < 1 or destination > last then
			return false
		end

		local settled = if from > numbers
			then chance.settle()
			else if from == 3 and holdControl then holdControl.cell.settle() else cells[from].settle()
		if not settled then
			return false
		end

		if destination > numbers then
			return chance.focus(destination - numbers)
		end

		Numeric.selectAll(
			if destination == 3 and holdControl then holdControl.cell.box else cells[destination].box
		)

		return true
	end

	for i, cell in cells do
		scope:track(cell.box.InputBegan:Connect(function(event)
			if event.KeyCode == Enum.KeyCode.Tab then
				input:captureModifiers(event)
				focusStep(i, input.modifiers.LeftShift == true or input.modifiers.RightShift == true)
			end
		end))
	end

	if holdControl then
		scope:track(holdControl.cell.box.InputBegan:Connect(function(event)
			if event.KeyCode == Enum.KeyCode.Tab then
				input:captureModifiers(event)
				focusStep(3, input.modifiers.LeftShift == true or input.modifiers.RightShift == true)
			end
		end))
	end

	for side, box in { chance.box, chance.rightBox } do
		scope:track(box.InputBegan:Connect(function(event)
			if event.KeyCode == Enum.KeyCode.Tab then
				input:captureModifiers(event)
				focusStep(
					side + visibleNumericCount(),
					input.modifiers.LeftShift == true or input.modifiers.RightShift == true
				)
			end
		end))
	end

	return {
		root = root,
		caption = caption,

		setIcon = function(visible: boolean)
			if captionIcon and captionText then
				local inset = if visible then 18 else 0
				captionIcon.Visible = visible
				captionText.Position = UDim2.fromOffset(inset, 0)
				captionText.Size = UDim2.new(1, -inset, 1, 0)
			end
		end,

		area = area,

		setTrailing = function(width: number)
			trailing = width
		end,

		boxes = { cells[1].box, cells[2].box },
		cells = cells,
		drafts = { cells[1].draft, cells[2].draft },
		modeButton = modeButton,
		action = action,
		cycle = cycle,
		chance = chance,
		hold = holdControl,
		mode = mode,
		applyText = applyText,
		shift = shift,
		separator = separator,
		rangeNumeric = rangeNumeric,
		focusStep = focusStep,
		render = render,
		settle = settle,

		typing = function()
			return cells[1].typing()
				or cells[2].typing()
				or (holdControl ~= nil and holdControl.chip.Visible and holdControl.cell.typing())
				or chance.typing()
		end,

		cancel = function()
			if input.activeSurface and input.activeSurface:IsDescendantOf(root) then
				input:finish(true)
			end

			for _, cell in cells do
				cell.cancel()
			end

			if holdControl then
				holdControl.cell.cancel()
			end

			chance.cancel()
		end,
	}
end

return Field
