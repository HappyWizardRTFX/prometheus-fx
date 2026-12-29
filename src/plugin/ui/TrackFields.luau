--!strict
local PanelScale = require(script.Parent.PanelScale)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local ValueField = require(script.Parent.ValueField)
local Cell = require(script.Parent.EmitterNumber)
local Context = require(script.Parent.EmitterContext)
local Action = require(script.Parent.ActionLease)
local T = require(script.Parent.DesignTokens).colors
local ChangedMark = require(script.Parent.ChangedMark)
local SpawnModel = require(script.Parent.Parent.studio.SpawnModel)

local Fields = {}

-- Values a new PFX track starts with (E3 changed-from-default dots).
local streamTiming = { forTime = 1, times = 3, on = 0.5, pause = 1, start = 0 }
local burstTiming = { times = 3, every = 2, start = 0 }

export type Options = {
	track: () -> string | number,
	eye: boolean?,
	commandPrefix: string?,
	trackTitle: string?,
	hint: (TextButton, string) -> (),
	changed: () -> (),
	settle: (() -> boolean)?,
	rowHeight: (() -> number)?,
	-- false hides "Start after" (the compact Selection card editor).
	start: boolean?,
}

function Fields.new(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	options: Options
)
	local root =
		Gui.frame(parent, { Name = "TrackFields", Size = UDim2.new(1, 0, 0, 84), BackgroundTransparency = 1 })

	local isStream = SpawnModel.isStream(options.track())
	local function track(): (Schema.Stream | Schema.BurstV2)?
		local c = binding.config

		return if not c
			then nil
			elseif isStream then SpawnModel.streamAt(c, options.track())
			else c.bursts[options.track() :: number]
	end

	local function endless(): boolean
		local stream = if isStream then SpawnModel.streamAt(binding.config, options.track()) else nil
		return stream ~= nil and stream.mode == "Repeat" and stream.endless == true
	end

	local function native(): boolean
		return options.track() == "stream" and not binding.controlled
	end

	local function key(field: string): string
		return (binding:trackId(options.track()) or "missing") .. ":" .. field
	end

	local value = ValueField.new(root, scope, input, binding, {
		caption = if isStream then "Spawn rate" else "Count",
		captionWidth = 84,
		modeCommand = if options.commandPrefix then options.commandPrefix .. ".ValueMode" else nil,
		trackTitle = options.trackTitle,
		icon = if isStream then "ModeStream" else "ModeBurst",
		unit = if isStream then "/s" else "",
		kind = if isStream then "Rate" else "Integer",
		min = 0,
		max = if isStream then 400 else 1000,
		integer = not isStream,
		field = if isStream then "rate" else "count",
		track = options.track,

		read = function()
			local c = binding.config
			if not c then
				return nil
			end

			if isStream then
				local s = SpawnModel.streamAt(c, options.track())
				return if s then s.rate else nil
			end

			local b = c.bursts[options.track() :: number]
			return if b then b.count else nil
		end,

		hold = if isStream
			then {
				read = function()
					local stream = SpawnModel.streamAt(binding.config, options.track())
					return if stream then stream.hold else nil
				end,

				write = function(n)
					if not binding:setTiming(options.track(), "hold", n) then
						return false
					end

					options.changed()
					return true
				end,

				enabled = function()
					return SpawnModel.streamAt(binding.config, options.track()) ~= nil
				end,
			}
			else nil,
		native = native,
		eye = options.eye,
		hint = options.hint,
		changed = options.changed,
		settle = options.settle,
		rowHeight = options.rowHeight,

		default = function(): Schema.Value?
			if isStream then
				-- A plain Roblox emitter starts at Rate 20; a new PFX stream at 10.
				return { kind = "Fixed", a = if binding.controlled then 10 else 20 }
			end

			return { kind = "Fixed", a = 30 }
		end,
	})

	local segment =
		Gui.frame(root, { Name = "Modes", Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1 })

	local modes: { [string]: TextButton } = {}
	local strokes, actions = {}, {}

	local function settle(): boolean
		return value.settle()
	end

	-- Adds the button of one playback mode.
	local function addMode(i: number, mode: string)
		local b = Gui.button(segment, mode, {
			Name = mode,
			Position = UDim2.new((i - 1) / 3, (i - 1) * 1, 0, 0),
			Size = UDim2.new(1 / 3, -2, 0, 24),
			TextSize = 12,
			BackgroundColor3 = Gui.tint("segFill", T.segFill),
		})
		modes[mode], strokes[mode] = b, Gui.stroke(b, Gui.tint("selStroke", T.selStroke, nil, true))

		options.hint(
			b,
			if mode == "Forever"
				then "Forever — Keep spawning non-stop until stopped."
				elseif mode == "Once" then "Once — Play one time and stop."
				else "Repeat — Turn on and off a set number of times."
		)

		actions[mode] = Action.bind(b, scope, input, function()
			return Context.read(binding, key("mode"))
		end, function()
			return 0
		end, function()
			if input.wheel then
				input.wheel.finish(false)
			end

			return settle() and (not options.settle or options.settle())
		end, function()
			local ok = binding:setMode(options.track(), mode)
			options.changed()
			return ok
		end)
	end

	for i, mode in { "Forever", "Once", "Repeat" } do
		addMode(i, mode)
	end

	for mode, button in modes do
		if options.commandPrefix and options.track() == "stream" then
			Registry.tag(button, "Emitter.Track.Stream.Timing", mode)
		else
			local registry = Registry.of(button)
			if registry then
				registry:exclude(button, options.trackTitle or "Track", "EmitterTrack")
			end
		end
	end

	local timing =
		Gui.frame(root, { Name = "Timing", Size = UDim2.new(1, 0, 0, 40), BackgroundTransparency = 1 })

	local cells: { [string]: any } = {}
	local captions: { [string]: TextButton } = {}
	local slots: { [string]: Frame } = {}
	local marks: { [string]: any } = {}
	local endlessButton: TextButton? = nil
	local endlessAction: any = nil
	local renderEndless: () -> () = function() end

	local function readTime(field: string): number?
		local c = binding.config
		if not c then
			return nil
		end

		if isStream then
			local s = SpawnModel.streamAt(c, options.track())
			if not s then
				return nil
			end

			if field == "forTime" then
				return s.forTime
			elseif field == "times" then
				return s.times
			elseif field == "on" then
				return s.on
			elseif field == "pause" then
				return s.pause
			else
				return s.start
			end
		end

		local b = c.bursts[options.track() :: number]
		if not b then
			return nil
		end

		return if field == "times" then b.times else if field == "every" then b.every else b.start
	end

	local timeNames: { [string]: string } = {
		forTime = "For",
		times = "Times",
		on = "On",
		pause = "Pause",
		every = "Every",
		start = "Start after",
	}

	for field, caption in timeNames do
		local slot = Gui.frame(
			if field == "start" then root else timing,
			{ Name = field, Size = UDim2.new(1, 0, 0, 24), BackgroundTransparency = 1 }
		)
		slots[field] = slot

		local label = Gui.button(slot, caption, {
			Name = "Caption",
			Size = UDim2.fromOffset(84, 24),
			BackgroundTransparency = 1,
			TextSize = 12,
			Font = Enum.Font.Gotham,
			TextColor3 = Gui.colors.muted,
			TextMinimum = 3,
			TextXAlignment = Enum.TextXAlignment.Left,
			AutoButtonColor = false,
		})
		captions[field] = label

		local area = Gui.frame(slot, {
			Name = "Value",
			Position = UDim2.fromOffset(84, 0),
			Size = UDim2.new(1, -84, 0, 24),
			BackgroundTransparency = 1,
		})

		local integer = field == "times"
		local supportsEndless = isStream and integer
		local gesture = Context.gesture(binding, "Edit " .. caption)
		cells[field] = Cell.new(area, scope, input, {
			name = field,
			unit = if integer then "" else "s",
			kind = if integer then "Integer" else "Lifetime",
			low = if integer then 1 else if field == "pause" or field == "start" then 0 else 0.05,
			high = if integer then 10000 else 3600,
			integer = integer,

			read = function()
				return readTime(field)
			end,

			change = function(n)
				local ok = binding:setTiming(options.track(), field, n)
				options.changed()
				return ok
			end,

			context = function()
				return Context.read(binding, key(field))
			end,

			begin = gesture.begin,
			finish = gesture.finish,

			enabled = function()
				return track() ~= nil and not binding.readOnly
			end,

			native = function()
				return field == "start" and native()
			end,

			muted = function()
				local default = (if isStream then streamTiming else burstTiming :: any)[field]
				return default ~= nil and readTime(field) == default and not (supportsEndless and endless())
			end,

			blank = if supportsEndless then endless else nil,
			caption = label,

			captionRight = function(): boolean
				local mark = marks[field]
				return mark ~= nil and mark.right()
			end,
		})

		local registry = Registry.of(root)
		if registry then
			registry:exclude(label, caption, "Number")
			registry:exclude(cells[field].box, caption, "Number")
		end

		if supportsEndless then
			local box: TextBox = cells[field].box
			local button = Gui.button(area, "", {
				Name = "Endless",
				AutoButtonColor = false,
				BackgroundTransparency = 1,
				AnchorPoint = Vector2.new(1, 0),
				Position = UDim2.fromScale(1, 0),
				Size = UDim2.new(0, 28, 1, 0),
				ZIndex = box.ZIndex + 2,
			})
			endlessButton = button

			local smallGlyph = Icons.mount(button, "Endless", Gui.colors.muted, 16)
			smallGlyph.AnchorPoint, smallGlyph.Position = Vector2.new(1, 0.5), UDim2.new(1, -8, 0.5, 0)
			local largeGlyph = Icons.mount(area, "Endless", Gui.colors.text, 20)
			largeGlyph.Name = "EndlessValue"
			largeGlyph.AnchorPoint, largeGlyph.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
			largeGlyph.ZIndex = box.ZIndex + 1

			renderEndless = function()
				local on = endless()
				local active = track() ~= nil and not binding.readOnly
				largeGlyph.Visible = on and not box:IsFocused()
				button.Active, button.Interactable = active, active
				button:SetAttribute(
					"Hint",
					if on
						then "Repeat forever is on. Click to go back to "
							.. tostring(readTime("times"))
							.. " times."
						else "Repeat forever"
				)

				local image = smallGlyph:FindFirstChild("Image")
				local tint = if active and on then strokes.Repeat.Color else Gui.colors.muted
				box.TextSize = if PanelScale.logicalSize(area).X < 90 then 11 else 13
				Icons.color(smallGlyph, tint)

				if image and image:IsA("ImageLabel") then
					image.ImageTransparency = if active then 0 else 0.5
				end

				Icons.color(largeGlyph, Gui.colors.text)
			end

			scope:track(area:GetPropertyChangedSignal("AbsoluteSize"):Connect(renderEndless))
			scope:track(strokes.Repeat:GetPropertyChangedSignal("Color"):Connect(renderEndless))
			scope:track(box.Focused:Connect(renderEndless))
			scope:track(box.FocusLost:Connect(renderEndless))

			endlessAction = Action.bind(button, scope, input, function()
				return Context.read(binding, key("endless"))
			end, function()
				return 0
			end, function()
				if input.wheel then
					input.wheel.finish(false)
				end

				return settle() and (not options.settle or options.settle())
			end, function()
				local ok = binding:setStreamEndless(not endless(), options.track() :: string)
				options.changed()
				return ok
			end)

			button:SetAttribute("HintOnly", true)
			options.hint(button, "Repeat forever")

			if registry then
				registry:exclude(button, "Times", "Number")
			end
		end

		local default: number? = (if isStream then streamTiming else burstTiming :: any)[field]
		if default ~= nil then
			marks[field] = ChangedMark.attach(label, function()
				local n = readTime(field)
				return n ~= nil and (n ~= default or (supportsEndless and endless()))
			end, function()
				local ok = not binding.readOnly
					and binding:setTiming(options.track(), field, default :: number)

				options.changed()
				return ok
			end, function()
				return tostring(default) .. (if field == "times" then "" else " s")
			end)
		end
	end

	local baseSettle = settle
	settle = function(): boolean
		if not baseSettle() then
			return false
		end

		for _, cell in cells do
			local fieldParent = cell.box.Parent
			local row = fieldParent and fieldParent.Parent
			if row and row:IsA("GuiObject") and row.Visible and not cell.settle() then
				return false
			end
		end

		return true
	end

	local function render(): number
		local t = track()
		root.Visible = t ~= nil

		if not t then
			return 0
		end

		local y = value.render() + 6
		local height = if options.rowHeight then options.rowHeight() else 30
		local width = math.max(0, PanelScale.logicalSize(root).X)
		local modeColumns = math.min(3, math.max(1, math.floor((width + 3) / 55)))
		local modeButtonHeight = 30
		local modeHeight = math.ceil(3 / modeColumns) * (modeButtonHeight + 3) - 3

		segment.Position = UDim2.fromOffset(0, y)
		segment.Size = UDim2.new(1, 0, 0, modeHeight)
		y += modeHeight + 6

		for index, mode in { "Forever", "Once", "Repeat" } do
			local button = modes[mode]
			button.Position = UDim2.new(
				((index - 1) % modeColumns) / modeColumns,
				0,
				0,
				math.floor((index - 1) / modeColumns) * (modeButtonHeight + 3)
			)
			button.Size = UDim2.new(1 / modeColumns, -3, 0, modeButtonHeight)

			local selected = t.mode == mode
			button.Active = not binding.readOnly

			-- One teal means selected; native values use the same look (E3).
			Gui.paint(
				button,
				"BackgroundColor3",
				if selected then Gui.tint("selection", T.selFill) else Gui.tint("segFill", T.segFill)
			)

			button.TextColor3 = if selected then Gui.colors.text else T.segText
			strokes[mode].Enabled = selected
			Gui.paint(strokes[mode], "Color", Gui.tint("selStroke", T.selStroke, nil, true))
		end

		local list: { string } = if isStream
			then (if t.mode == "Once"
				then { "forTime" }
				else if t.mode == "Repeat" then { "times", "on", "pause" } else {})
			else (if t.mode == "Forever"
				then { "every" }
				else if t.mode == "Repeat" then { "times", "every" } else {})
		timing.Visible = #list > 0
		timing.Position = UDim2.fromOffset(0, y)

		for field, slot in slots do
			if field ~= "start" then
				slot.Visible = false
			end
		end

		local columns = math.min(math.max(1, #list), math.max(1, math.floor((width + 4) / 84)))
		local stacked = #list > 1 or width < 150
		local captionHeight, captionGap = 20, 2
		local timingInset = captionHeight + captionGap
		local cellHeight = height + (if stacked then timingInset else 0)

		for i, field in list do
			local slot = slots[field]
			slot.Visible = true
			slot.Position, slot.Size =
				UDim2.new(
					((i - 1) % columns) / columns,
					0,
					0,
					math.floor((i - 1) / columns) * (cellHeight + 4)
				),
				UDim2.new(1 / columns, if columns > 1 then -4 else 0, 0, cellHeight)

			local area = cells[field].box.Parent :: Frame

			captions[field].Size = if stacked
				then UDim2.new(1, 0, 0, captionHeight)
				else UDim2.fromOffset(84, height)

			captions[field].TextSize = 12
			area.Position, area.Size =
				if stacked then UDim2.fromOffset(0, timingInset) else UDim2.fromOffset(84, 0),
				if stacked then UDim2.new(1, 0, 0, height) else UDim2.new(1, -84, 0, height)

			if marks[field] then
				marks[field].render()
			end

			cells[field].render()
		end

		renderEndless()

		if #list > 0 then
			local timingHeight = math.ceil(#list / columns) * (cellHeight + 4) - 4
			timing.Size = UDim2.new(1, 0, 0, timingHeight)
			y += timingHeight + 6
		end

		slots.start.Visible = options.start ~= false

		if options.start == false then
			root.Size = UDim2.new(root.Size.X.Scale, root.Size.X.Offset, 0, y - 6)
			return y - 6
		end

		slots.start.Position = UDim2.fromOffset(0, y)
		local startStacked = width < 150
		local startArea = cells.start.box.Parent :: Frame

		captions.start.Size = if startStacked
			then UDim2.new(1, 0, 0, captionHeight)
			else UDim2.fromOffset(84, height)

		startArea.Position = if startStacked
			then UDim2.fromOffset(0, timingInset)
			else UDim2.fromOffset(84, 0)
		startArea.Size = UDim2.new(1, if startStacked then 0 else -84, 0, height)
		slots.start.Size = UDim2.new(1, 0, 0, height + (if startStacked then timingInset else 0))
		cells.start.render()

		y += slots.start.Size.Y.Offset
		root.Size = UDim2.new(root.Size.X.Scale, root.Size.X.Offset, 0, y)
		return y
	end

	return {
		root = root,
		value = value,
		modes = modes,
		modeFrame = segment,
		actions = actions,
		cells = cells,
		slots = slots,
		endlessButton = endlessButton,
		endlessAction = endlessAction,
		render = render,

		settle = function()
			return settle()
		end,

		typing = function()
			if value.typing() then
				return true
			end

			for _, cell in cells do
				if cell.typing() then
					return true
				end
			end

			return false
		end,

		cancel = function()
			value.cancel()

			for _, cell in cells do
				cell.cancel()
			end
		end,
	}
end

return Fields
