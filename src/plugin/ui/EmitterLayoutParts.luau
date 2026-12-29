--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local ValueField = require(script.Parent.ValueField)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Context = require(script.Parent.EmitterContext)
local Action = require(script.Parent.ActionLease)
local T = require(script.Parent.DesignTokens).colors
local Tooltip = require(script.Parent.Tooltip)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local TextService = game:GetService("TextService")
local SpawnModel = require(script.Parent.Parent.studio.SpawnModel)
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Parts = {}
function Parts.life(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	hint: (TextButton, string) -> (),
	changed: () -> (),
	rowHeight: (() -> number)?
)
	return ValueField.new(parent, scope, input, binding, {
		caption = "Particle life",
		modeCommand = parent.Name .. ".LifeMode",
		captionWidth = 84,
		unit = "s",
		kind = "Lifetime",
		min = 0,
		max = 20,
		field = "life",
		life = true,

		track = function()
			return "stream"
		end,

		read = function()
			if not binding.target or binding.readOnly then
				return nil
			end

			local c = binding.config
			local either = if c then c.lifeEither else nil
			if either then
				return { kind = "Either", a = either.a, b = either.b, pick = either.pick }
			end

			return binding:lifeValue()
		end,

		native = function()
			return not binding.config or binding.config.lifeEither == nil
		end,

		hint = hint,
		changed = changed,
		rowHeight = rowHeight,

		-- A new Roblox emitter has Lifetime 5-10 (E3).
		default = function()
			return { kind = "Between", min = 5, max = 10 }
		end,
	})
end

function Parts.add(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	kind: string,
	caption: string,
	settle: () -> boolean,
	changed: () -> ()
)
	local stream = kind == "Stream"
	local button = Gui.button(
		parent,
		"",
		{ Name = "Add" .. kind, Size = UDim2.new(1, 0, 0, 28), BackgroundTransparency = 1 }
	)
	Gui.corner(button, 5)
	Gui.stroke(button, if stream then T.addStreamStroke else T.addBurstStroke)

	Tooltip.attach(
		button,
		if stream
			then "Add stream — Add another steady stream of particles (up to 8)."
			else "Add burst — Add a sudden puff of particles (up to 8).",
		scope
	)

	local group = Gui.frame(button, {
		Size = UDim2.fromOffset(0, 28),
		AutomaticSize = Enum.AutomaticSize.X,
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromScale(0.5, 0),
		BackgroundTransparency = 1,
	})

	local list = Instance.new("UIListLayout")
	list.FillDirection = Enum.FillDirection.Horizontal
	list.VerticalAlignment = Enum.VerticalAlignment.Center
	list.Padding = UDim.new(0, 5)
	list.SortOrder = Enum.SortOrder.LayoutOrder
	list.Parent = group

	local plus =
		Gui.frame(group, { Size = UDim2.fromOffset(14, 14), BackgroundTransparency = 1, LayoutOrder = 1 })
	Icons.mount(plus, "Plus", if stream then T.addStreamText else T.addBurstText, 14)

	local label = Gui.label(group, {
		Text = "",
		TextSize = 12,
		TextColor3 = if stream then T.addStreamText else T.addBurstText,
		LayoutOrder = 3,
	})

	local function setCaption(text: string)
		if label.Text == text then
			return
		end

		local width = TextService:GetTextSize(text, label.TextSize, label.Font, Vector2.new(512, 28)).X

		-- Leave room for native text rounding at fractional panel scales.
		label.Size = UDim2.fromOffset(math.ceil(width) + 3, 28)
		label.Text = text
	end

	setCaption(caption)

	local action = Action.bind(button, scope, input, function()
		return Context.read(binding, "add-" .. kind)
	end, function()
		return 0
	end, function()
		if input.wheel then
			input.wheel.finish(false)
		end

		return settle()
	end, function()
		local ok = if stream then binding:addStream() else binding:addBurst()
		local current = binding.config
		if
			ok
			and current
			and (
				if stream then SpawnModel.streamCount(current) >= Schema.maxStreams else #current.bursts >= 8
			)
		then
			button.Visible = false
		end

		changed()
		return ok
	end)

	if kind == "Burst" then
		Registry.tag(button, "Emitter.AddBurst")
	else
		local registry = Registry.of(button)
		if registry then
			registry:exclude(button, caption, "EmitterTrack")
		end
	end

	return { button = button, action = action, group = group, setCaption = setCaption }
end

return Parts
