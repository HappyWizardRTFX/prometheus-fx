--!strict
local PanelScale = require(script.Parent.PanelScale)
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local Gui = require(script.Parent.Gui)
local FieldOutline = require(script.Parent.FieldOutline)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Numeric = require(script.Parent.NumericControl)
local Draft = require(script.Parent.TextDraft)
local RangeText = require(script.Parent.Parent.editor.RangeText)
local WheelSteps = require(script.Parent.WheelSteps)

local Field = {}

export type Options = {
	name: string,
	caption: string,
	captionWidth: number?,
	low: number,
	high: number,
	integer: boolean?,
	step: number?,
	wheelKind: string?,
	steps: { number }?,
	range: boolean?,
	read: () -> RangeText.Range?,
	context: () -> Draft.Context?,
	change: (RangeText.Range) -> boolean,
	begin: () -> boolean,
	finish: (boolean, Draft.Context?) -> (),
	enabled: (() -> boolean)?,
	rangeAllowed: (() -> boolean)?,
	default: (() -> RangeText.Range?)?,
	hint: ((TextButton, string) -> ())?,
}

function Field.new(parent: Instance, scope: Scope.Scope, input: Input.Input, options: Options)
	local root =
		Gui.frame(parent, { Name = options.name, Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1 })

	local caption = Gui.button(root, options.caption, {
		Name = "Caption",
		Size = UDim2.fromOffset(options.captionWidth or 96, 28),
		BackgroundTransparency = 1,
		TextSize = 11,
		TextXAlignment = Enum.TextXAlignment.Left,
	})

	local area = Gui.frame(root, {
		Name = "Values",
		Position = UDim2.fromOffset(options.captionWidth or 96, 0),
		Size = UDim2.new(1, -(options.captionWidth or 96), 1, 0),
		BackgroundTransparency = 1,
	})

	local boxes = {
		Gui.textbox(area, { Name = "Min", Size = UDim2.new(1, -24, 1, 0), TextSize = 12 }),
		Gui.textbox(area, { Name = "Max", Size = UDim2.new(0.5, -18, 1, 0), TextSize = 12, Visible = false }),
	}

	local separator = Gui.textbox(area, {
		Name = "Separator",
		Text = "~",
		TextSize = 12,
		Size = UDim2.fromOffset(12, 28),
		BackgroundTransparency = 1,
		TextEditable = false,
		Visible = false,
	})

	local dice = Gui.button(area, "~", {
		Name = "RangeToggle",
		Position = UDim2.new(1, -20, 0, 0),
		Size = UDim2.fromOffset(20, 28),
		TextSize = 16,
		Visible = options.range ~= false,
	})

	if options.hint then
		options.hint(dice, "Toggle constant / random range")
	end

	local showRange = false
	local owner: Draft.Owner? = nil
	local epoch = -1
	local drafts: { any } = {}
	local render: () -> ()

	local function enabled(): boolean
		return not options.enabled or options.enabled()
	end

	local function rangeAllowed(): boolean
		return options.range ~= false and (not options.rangeAllowed or options.rangeAllowed())
	end

	local function message(text: string)
		local c = options.context()
		if c and c.owner then
			c.owner.message = text
			c.owner:emit()
		end
	end

	local function commit(side: number, text: string): boolean
		local current = options.read()
		if not current or not enabled() then
			return false
		end

		local value, warning, explicit = RangeText.evaluate(
			text,
			current,
			options.low,
			options.high,
			options.integer,
			if showRange then side else nil
		)

		if not value or (explicit and not rangeAllowed()) then
			if drafts[side] then
				drafts[side].lease.pending = true
			end

			message(
				if value
					then (if options.range == false
						then "This field takes a single value."
						else "This field does not take a range.")
					else warning or "Enter a valid value."
			)

			return false
		end

		local ok = options.change(value)
		if ok then
			if explicit then
				showRange = true
			end

			if warning then
				message(warning)
			end

			render()
		end

		return ok
	end

	for i, box in boxes do
		drafts[i] = Draft.bind(box, scope, options.context, function(text)
			return commit(i, text)
		end, function()
			local current = options.read()
			return if current then (if i == 1 then current.min else current.max) else nil
		end)
	end

	local function settle(): boolean
		for i, box in boxes do
			if box:IsFocused() or drafts[i].lease.pending then
				if not drafts[i].commit() then
					return false
				end
			end
		end

		return true
	end

	local function toggle(): boolean
		input:finish(false)

		if not enabled() or not rangeAllowed() or not settle() then
			return false
		end

		local current = options.read()
		if not current then
			return false
		end

		if
			showRange
			and current.min ~= current.max
			and not options.change({ min = current.min, max = current.min })
		then
			return false
		end

		showRange = not showRange
		render()

		-- Switching representation does not start a text edit.
		for _, box in boxes do
			if box:IsFocused() then
				box:ReleaseFocus(false)
			end

			box.SelectionStart = -1
		end

		return true
	end

	local function shift(delta: number): boolean
		local current = options.read()
		if not current or not enabled() then
			return false
		end

		local value = RangeText.shift(current, delta, options.low, options.high, options.integer)
		if not value then
			return false
		end

		local ok = options.change(value)
		if ok then
			render()
		end

		return ok
	end

	local function focusStep(from: number, backwards: boolean): boolean
		if not showRange or (from == 1 and backwards) or (from == 2 and not backwards) then
			return false
		end

		if not drafts[from].commit() then
			return false
		end

		boxes[from]:ReleaseFocus(false)
		Numeric.selectAll(boxes[if from == 1 then 2 else 1])
		return true
	end

	local numeric = {}

	for i, box in boxes do
		FieldOutline.attach(box, input, scope)
		numeric[i] = Numeric.attach(box, input, scope, {
			steps = options.steps,

			read = function()
				local v = options.read()
				return if v and enabled() then (if i == 1 then v.min else v.max) else nil
			end,

			step = function()
				return options.step or (if options.integer then 1 else 0.1)
			end,

			clamp = function(n)
				return math.clamp(n, options.low, options.high)
			end,

			begin = options.begin,

			change = function(n)
				local v = options.read()
				if not v then
					return false
				end

				if showRange then
					local a, b = if i == 1 then n else v.min, if i == 2 then n else v.max
					return options.change({ min = math.min(a, b), max = math.max(a, b) })
				end

				return options.change({ min = n, max = n })
			end,

			finish = function(cancel)
				options.finish(cancel)
				render()
			end,

			beforeDrag = function()
				drafts[i].cancel()
				box:ReleaseFocus(false)
			end,

			caption = if i == 1 then caption else nil,

			captionRight = function(): boolean
				local current = options.read()
				local default = if options.default then options.default() else nil

				return current ~= nil
					and default ~= nil
					and enabled()
					and (current.min ~= default.min or current.max ~= default.max)
					and options.change(default)
			end,
		})

		local initialRange: RangeText.Range? = nil
		local typed = table.clone(numeric[i].options)
		typed.begin = function()
			initialRange = options.read()
			return initialRange ~= nil and options.begin()
		end

		typed.change = function(n)
			if not initialRange then
				return false
			end

			local a = if showRange and i == 2 then initialRange.min else n
			local b = if showRange and i == 1 then initialRange.max else n
			return options.change({ min = math.min(a, b), max = math.max(a, b) })
		end

		drafts[i].enableLive(typed)
		scope:track(box.InputBegan:Connect(function(event)
			if event.KeyCode == Enum.KeyCode.Tab then
				input:captureModifiers(event)
				focusStep(i, input.modifiers.LeftShift == true or input.modifiers.RightShift == true)
			end
		end))

		scope:track(box.FocusLost:Connect(function()
			task.defer(render)
		end))
	end

	separator:SetAttribute("HintOnly", true)
	Numeric.attach(separator, input, scope, {
		steps = options.steps,

		read = function()
			local v = options.read()
			return if v and enabled() and showRange then v.min else nil
		end,

		step = function()
			return options.step or (if options.integer then 1 else 0.1)
		end,

		clamp = function(n)
			local v = options.read()
			if v and options.high - (v.max - v.min) < options.low then
				return v.min
			end

			return if v then math.clamp(n, options.low, options.high - (v.max - v.min)) else n
		end,

		begin = options.begin,

		change = function(n)
			local v = options.read()
			return if v then shift(n - v.min) else false
		end,

		finish = function(cancel)
			options.finish(cancel)
			render()
		end,

		gestureOnly = true,

		format = function()
			return "~"
		end,
	})

	scope:track(dice.Activated:Connect(function()
		toggle()
	end))

	render = function()
		if not root.Parent then
			return
		end

		local c, value = options.context(), options.read()
		if owner ~= (if c then c.owner else nil) or epoch ~= (if c then c.epoch else -1) then
			owner, epoch = if c then c.owner else nil, if c then c.epoch else -1
			showRange = value ~= nil and value.min ~= value.max and options.range ~= false

			for _, draft in drafts do
				draft.cancel()
			end
		end

		if value and value.min ~= value.max and options.range ~= false then
			showRange = true
		end

		local editable = value ~= nil and enabled()

		for i, box in boxes do
			box.TextEditable = editable and box:GetAttribute("NumericCapture") ~= true
			box.TextColor3 = if editable then Gui.colors.text else Gui.colors.dim
			Gui.textMinimum(box, if editable then 4.5 else 3)

			if not box:IsFocused() and not drafts[i].editing() and not drafts[i].retain() then
				box.Text = if value then Gui.number(if i == 1 then value.min else value.max) else "-"
			end
		end

		boxes[2].Visible, separator.Visible = showRange, showRange
		local right = if options.range == false then 0 else 24
		boxes[1].Size = if showRange then UDim2.new(0.5, -right / 2 - 6, 1, 0) else UDim2.new(1, -right, 1, 0)
		separator.Position = UDim2.new(0.5, -right / 2 - 6, 0, 0)

		boxes[2].Position, boxes[2].Size =
			UDim2.new(0.5, -right / 2 + 6, 0, 0), UDim2.new(0.5, -right / 2 - 6, 1, 0)

		dice.TextColor3 = if showRange then Gui.colors.curve else Gui.colors.muted
		Gui.textMinimum(dice, if showRange then 4.5 else 3)
		dice.Active = editable and rangeAllowed()
		dice.AutoButtonColor = dice.Active
		dice:SetAttribute(
			"Hint",
			if not rangeAllowed() and options.range ~= false
				then "This field does not take a range."
				else "Toggle constant / random range"
		)
	end

	render()
	local wheelEntry = nil

	if input.wheel then
		local initial: RangeText.Range? = nil
		local side = 0
		local captured: Draft.Context? = nil
		local function owns(): boolean
			local current = options.context()

			return captured ~= nil
				and current ~= nil
				and captured.owner == current.owner
				and captured.epoch == current.epoch
				and captured.keyId == current.keyId
				and captured.revision == current.revision
		end

		wheelEntry = input.wheel.attach({ boxes[1], boxes[2], caption, separator }, {
			steps = function()
				return WheelSteps.get(
					options.wheelKind or (if options.integer then "Integer" else "Lifetime")
				)
			end,

			prepare = function()
				if not enabled() or not settle() then
					return false
				end

				for i, box in boxes do
					drafts[i].cancel()
					box:ReleaseFocus(false)
				end

				side = 0

				if not MouseGestures.held("rangeSide", input.mouseSettings, input.modifiers) then
					local left = math.abs(input:position(boxes[1]).X - PanelScale.logicalSize(boxes[1]).X / 2)
					local right =
						math.abs(input:position(boxes[2]).X - PanelScale.logicalSize(boxes[2]).X / 2)
					side = if showRange and right < left then 2 else 1
				end

				return true
			end,

			read = function()
				local v = options.read()
				return if v and enabled() then (if side == 2 then v.max else v.min) else nil
			end,

			begin = function()
				if not options.begin() then
					return false
				end

				captured = options.context()
				local v = options.read()
				initial = if v then table.clone(v) else nil
				if not initial or not captured then
					options.finish(true, captured)
					captured, initial = nil, nil
					return false
				end

				return true
			end,

			valid = owns,

			clamp = function(n)
				if not initial then
					return n
				end

				if options.integer then
					n = math.round(n)
				end

				if side == 1 then
					return math.clamp(n, options.low, initial.max)
				end

				if side == 2 then
					return math.clamp(n, initial.min, options.high)
				end

				local shifted =
					RangeText.shift(initial, n - initial.min, options.low, options.high, options.integer)

				return if shifted then shifted.min else initial.min
			end,

			change = function(n)
				if not initial or not owns() then
					return false
				end

				local value = if side == 1
					then { min = n, max = initial.max }
					else if side == 2
						then { min = initial.min, max = n }
						else { min = n, max = n + (initial.max - initial.min) }
				local ok = options.change(value)
				if ok then
					captured = options.context()
					render()
				end

				return ok
			end,

			finish = function(cancel)
				local owned = captured
				local interrupted = not owns()
				captured, initial = nil, nil

				if owned then
					options.finish(cancel or interrupted, owned)
				end

				render()
			end,
		}, scope)
	end

	return {
		wheel = wheelEntry,
		root = root,
		caption = caption,
		boxes = boxes,
		separator = separator,
		dice = dice,
		drafts = drafts,
		numeric = numeric,
		render = render,
		settle = settle,
		toggle = toggle,
		applyText = commit,
		shift = shift,
		focusStep = focusStep,

		typing = function()
			return boxes[1]:IsFocused() or boxes[2]:IsFocused()
		end,

		isRange = function()
			return showRange
		end,

		cancel = function()
			for _, d in drafts do
				d.cancel()
			end

			input:finish(true)
			options.finish(true)
			render()
		end,
	}
end

return Field
