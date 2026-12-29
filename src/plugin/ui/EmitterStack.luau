--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local PanelScale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local Cards = require(script.Parent.EmitterCards)
local Row = require(script.Parent.EmitterTrackRow)
local Parts = require(script.Parent.EmitterLayoutParts)
local RowFlow = require(script.Parent.RowFlow)
local T = require(script.Parent.DesignTokens).colors
local Model = require(script.Parent.Parent.studio.SpawnModel)
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Stack = {}
function Stack.new(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	options: Cards.Options
)
	local root = Gui.frame(
		parent,
		{ Name = "EmitterStack", Size = UDim2.new(1, 0, 0, 100), BackgroundTransparency = 1 }
	)
	root:SetAttribute("PFXActionRevision", 0)

	local life = Parts.life(root, scope, input, binding, options.hint, options.changed, options.rowHeight)
	RowFlow.attach(root, 6)
	life.root.LayoutOrder = 1

	local rows: { any } = {}
	local streams: { any } = {}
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

	stream = Row.new(root, scope, input, binding, "Stack", {
		track = function()
			return "stream"
		end,

		hint = options.hint,
		changed = options.changed,
		settle = settle,
		rowHeight = options.rowHeight,
	})
	stream.root.LayoutOrder = 2

	local function prepareRows()
		-- P499: Stream 2..8 rows sit right after Stream 1.
		local extra = math.max(0, Model.streamCount(binding.config) - 1)
		for n = #streams + 2, extra + 1 do
			local name = "stream" .. n
			local row = Row.new(root, scope, input, binding, "Stack", {
				track = function()
					return name
				end,

				hint = options.hint,
				changed = options.changed,
				settle = settle,
				rowHeight = options.rowHeight,
			})
			row.root.LayoutOrder = n + 1

			streams[n - 1] = row
		end

		local count = if binding.config then #binding.config.bursts else 0
		for i = #rows + 1, math.min(count, 8) do
			rows[i] = Row.new(root, scope, input, binding, "Stack", {
				track = function()
					return i
				end,

				hint = options.hint,
				changed = options.changed,
				settle = settle,
				rowHeight = options.rowHeight,
			})

			rows[i].root.LayoutOrder = i + 10
		end
	end

	local adds =
		Gui.frame(root, { Name = "AddTracks", Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1 })
	adds.LayoutOrder = 22
	local addStream = Parts.add(adds, scope, input, binding, "Stream", "Stream", settle, options.changed)
	local addBurst = Parts.add(adds, scope, input, binding, "Burst", "Add burst", settle, options.changed)
	for _, spec in
		{
			{ entry = addStream, icon = "ModeStream", color = T.addStreamText },
			{ entry = addBurst, icon = "ModeBurst", color = T.addBurstText },
		}
	do
		local box = Gui.frame(
			spec.entry.group,
			{ Size = UDim2.fromOffset(14, 14), BackgroundTransparency = 1, LayoutOrder = 2 }
		)
		Icons.mount(box, spec.icon, spec.color, 14)
	end

	local empty = Gui.frame(root, {
		Name = "Empty",
		Size = UDim2.new(1, 0, 0, 40),
		BackgroundColor3 = Gui.tint("streamBlockBg", T.streamBlockBg),
	})
	empty.LayoutOrder = 21

	Gui.corner(empty, 6)
	Gui.stroke(empty, Gui.tint("streamBlockStroke", T.streamBlockStroke))

	Gui.label(empty, {
		Text = "Nothing to emit",
		Size = UDim2.fromScale(1, 1),
		TextSize = 11,
		TextColor3 = Gui.colors.dim,
		TextMinimum = 3,
		TextXAlignment = Enum.TextXAlignment.Center,
	})

	local function render(): number
		prepareRows()
		local config = binding.config
		local y = life.render() + 6
		local height = stream.render()
		if height > 0 then
			y += height + 6
		end

		for _, row in streams do
			height = row.render()
			if height > 0 then
				y += height + 6
			end
		end

		for _, row in rows do
			height = row.render()
			if height > 0 then
				y += height + 6
			end
		end

		local count = if config then #config.bursts else 0
		local hasStream = config ~= nil and config.stream ~= nil
		empty.Visible = config ~= nil and not hasStream and count == 0
		if empty.Visible then
			y += 46
		end

		addStream.button.Visible, addBurst.button.Visible =
			config ~= nil and Model.streamCount(config) < Schema.maxStreams, config ~= nil and count < 8
		addStream.setCaption(if hasStream then "Add stream" else "Stream")
		addStream.button.Active, addBurst.button.Active = not binding.readOnly, not binding.readOnly
		adds.Visible = addStream.button.Visible or addBurst.button.Visible

		local both = addStream.button.Visible and addBurst.button.Visible
		local stacked = both and PanelScale.logicalSize(root).X < 168
		adds.Size = UDim2.new(1, 0, 0, if stacked then 60 else 28)

		addStream.button.Size = if both and not stacked
			then UDim2.new(0.5, -2, 0, 28)
			else UDim2.new(1, 0, 0, 28)

		addBurst.button.Position = if stacked
			then UDim2.fromOffset(0, 32)
			elseif both then UDim2.new(0.5, 2, 0, 0)
			else UDim2.fromOffset(0, 0)
		addBurst.button.Size = addStream.button.Size
		addBurst.setCaption(if hasStream then "Add burst" else "Burst")

		if adds.Visible then
			y += adds.Size.Y.Offset + 6
		end

		root.Size = UDim2.fromScale(1, 0)
		return math.max(0, y - 6)
	end

	return {
		root = root,
		life = life,
		stream = stream,
		streams = streams,
		rows = rows,
		prepareRows = prepareRows,
		adds = adds,
		addStream = addStream.button,
		addBurst = addBurst.button,
		addStreamAction = addStream.action,
		addBurstAction = addBurst.action,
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

return Stack
