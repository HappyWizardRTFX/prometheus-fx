--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local PanelScale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local Model = require(script.Parent.Parent.studio.SpawnModel)
local Context = require(script.Parent.EmitterContext)
local Action = require(script.Parent.ActionLease)
local Row = require(script.Parent.EmitterTrackRow)
local Parts = require(script.Parent.EmitterLayoutParts)
local RowFlow = require(script.Parent.RowFlow)
local T = require(script.Parent.DesignTokens).colors
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Cards = {}

export type Options = { hint: (TextButton, string) -> (), changed: () -> (), rowHeight: (() -> number)? }

function Cards.new(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	options: Options
)
	local root = Gui.frame(
		parent,
		{ Name = "EmitterCards", Size = UDim2.new(1, 0, 0, 100), BackgroundTransparency = 1 }
	)
	root:SetAttribute("PFXActionRevision", 0)

	local choices =
		Gui.frame(root, { Name = "CardsRow", Size = UDim2.new(1, 0, 0, 44), BackgroundTransparency = 1 })

	RowFlow.attach(root, 6)
	choices.LayoutOrder = 1
	local life = Parts.life(root, scope, input, binding, options.hint, options.changed, options.rowHeight)
	life.root.LayoutOrder = 2

	local rows: { any } = {}
	local streams: { any } = {}
	local buttons, strokes, actions = {}, {}, {}
	local stream: any = nil
	local function settle(): boolean
		if not life.settle() then
			return false
		end

		if stream and stream.root.Visible and not stream.settle() then
			return false
		end

		for _, row in streams do
			if row.root.Visible and not row.settle() then
				return false
			end
		end

		for _, row in rows do
			if row.root.Visible and not row.settle() then
				return false
			end
		end

		return true
	end

	for i, mode in { "Stream", "Burst", "Both" } do
		local b = Gui.button(choices, "", {
			Name = mode,
			Position = UDim2.new((i - 1) / 3, (i - 1) * 4 / 3, 0, 0),
			Size = UDim2.new(1 / 3, -8 / 3, 0, 44),
			BackgroundColor3 = Gui.tint("cardFill", T.cardFill),
		})
		Gui.corner(b, 5)

		local icon = Icons.mount(
			b,
			if mode == "Both" then "CardBoth" else "Mode" .. mode,
			if mode == "Burst" then Gui.colors.curve else Gui.colors.muted,
			18
		)
		icon.Position = UDim2.new(0.5, 0, 0, 13)

		local label = Gui.label(b, {
			Name = "Caption",
			Text = mode,
			Position = UDim2.fromOffset(0, 26),
			Size = UDim2.new(1, 0, 0, 16),
			TextSize = 12,
			TextColor3 = Gui.colors.muted,
			TextMinimum = 3,
			TextXAlignment = Enum.TextXAlignment.Center,
		})

		buttons[mode], strokes[mode] = b, Gui.stroke(b, Gui.tint("selStroke", T.selStroke, nil, true))
		actions[mode] = Action.bind(b, scope, input, function()
			return Context.read(binding, "card")
		end, function()
			return 0
		end, function()
			if input.wheel then
				input.wheel.finish(false)
			end

			return settle()
		end, function()
			local ok = binding:chooseCard(mode :: Model.Card)
			options.changed()
			return ok
		end)

		options.hint(b, "Choose " .. label.Text .. ". Ctrl+Z restores the previous tracks.")
	end

	for mode, button in buttons do
		Registry.tag(button, "Emitter.Mode", mode)
	end

	stream = Row.new(root, scope, input, binding, "Cards", {
		track = function()
			return "stream"
		end,

		hint = options.hint,
		changed = options.changed,
		settle = settle,
		rowHeight = options.rowHeight,
	})
	stream.root.LayoutOrder = 3

	local function prepareRows()
		-- P499: Stream 2..8 cards follow Stream 1.
		local extra = math.max(0, Model.streamCount(binding.config) - 1)
		for n = #streams + 2, extra + 1 do
			local name = "stream" .. n
			local row = Row.new(root, scope, input, binding, "Cards", {
				track = function()
					return name
				end,

				hint = options.hint,
				changed = options.changed,
				settle = settle,
				rowHeight = options.rowHeight,
			})
			row.root.LayoutOrder = n + 2

			streams[n - 1] = row
		end

		local count = if binding.config then #binding.config.bursts else 0
		for i = #rows + 1, math.min(count, 8) do
			rows[i] = Row.new(root, scope, input, binding, "Cards", {
				track = function()
					return i
				end,

				hint = options.hint,
				changed = options.changed,
				settle = settle,
				rowHeight = options.rowHeight,
			})

			rows[i].root.LayoutOrder = i + 11
		end
	end

	local add = Parts.add(root, scope, input, binding, "Burst", "Add another", settle, options.changed)
	add.button.LayoutOrder = 23
	local addStream = Parts.add(root, scope, input, binding, "Stream", "Add stream", settle, options.changed)
	addStream.button.LayoutOrder = 22

	local empty = Gui.label(root, {
		Name = "Empty",
		Text = "Nothing to emit. Pick Stream, Burst or Both.",
		Size = UDim2.new(1, 0, 0, 40),
		TextSize = 11,
		TextColor3 = Gui.colors.dim,
		TextMinimum = 3,
		TextXAlignment = Enum.TextXAlignment.Center,
	})
	empty.LayoutOrder = 21

	local function render(): number
		prepareRows()
		local config = binding.config
		local selected = if config then Model.card(config) else nil
		local width = PanelScale.logicalSize(root).X
		local columns = math.clamp(math.floor((width + 4) / 52), 1, 3)
		local rowHeight = math.ceil(3 / columns) * 48 - 4
		choices.Size = UDim2.new(1, 0, 0, rowHeight)

		for index, mode in { "Stream", "Burst", "Both" } do
			local b = buttons[mode]
			local column = (index - 1) % columns
			b.Position =
				UDim2.new(column / columns, column * 4 / columns, 0, math.floor((index - 1) / columns) * 48)
			b.Size = UDim2.new(1 / columns, -4 * (columns - 1) / columns, 0, 44)
			b.Active = config ~= nil and not binding.readOnly
			b:SetAttribute("Selected", mode == selected)

			Gui.paint(
				b,
				"BackgroundColor3",
				if mode == selected
					then Gui.tint("selection", T.selFill)
					else Gui.tint("cardFill", T.cardFill)
			)

			strokes[mode].Enabled = mode == selected
			local caption = b:FindFirstChild("Caption") :: TextLabel
			caption.TextColor3 = if mode == selected then Gui.colors.text else Gui.colors.muted
			Gui.textMinimum(caption, if mode == selected then 4.5 else 3)

			if mode ~= "Burst" then
				Icons.color(
					b:FindFirstChild((if mode == "Both" then "CardBoth" else "ModeStream") .. "Icon") :: Frame,
					if mode == selected then Gui.colors.text else Gui.colors.muted
				)
			end
		end

		local y = rowHeight + 6
		y += life.render() + 6
		local streamHeight = stream.render(true)
		if streamHeight > 0 then
			y += streamHeight + 6
		end

		for _, row in streams do
			local height = row.render(true)
			if height > 0 then
				y += height + 6
			end
		end

		local count = if config then #config.bursts else 0

		for _, row in rows do
			local height = row.render(count == 1)
			if height > 0 then
				y += height + 6
			end
		end

		empty.Visible = config ~= nil and selected == nil
		if empty.Visible then
			y += 46
		end

		add.button.Visible = config ~= nil and count < 8 and (selected == "Burst" or selected == "Both")
		add.button.Active = not binding.readOnly
		if add.button.Visible then
			y += 34
		end

		addStream.button.Visible = config ~= nil
			and config.stream ~= nil
			and Model.streamCount(config) < Schema.maxStreams
			and (selected == "Stream" or selected == "Both")
		addStream.button.Active = not binding.readOnly
		if addStream.button.Visible then
			y += 34
		end

		root.Size = UDim2.fromScale(1, 0)
		return math.max(0, y - 6)
	end

	return {
		root = root,
		life = life,
		stream = stream,
		streams = streams,
		addStream = addStream.button,
		rows = rows,
		prepareRows = prepareRows,
		buttons = buttons,
		actions = actions,
		addBurst = add.button,
		addAction = add.action,
		empty = empty,
		render = render,
		settle = settle,

		typing = function()
			if life.typing() or stream.typing() then
				return true
			end

			for _, row in streams do
				if row.typing() then
					return true
				end
			end

			for _, row in rows do
				if row.typing() then
					return true
				end
			end

			return false
		end,

		cancel = function()
			life.cancel()
			stream.cancel()

			for _, row in streams do
				row.cancel()
			end

			for _, row in rows do
				row.cancel()
			end
		end,
	}
end

return Cards
