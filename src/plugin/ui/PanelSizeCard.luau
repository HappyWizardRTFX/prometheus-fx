--!strict
local Sizes = require(script.Parent.Parent.editor.PanelSizes)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Gui)
local Cards = require(script.Parent.SettingsCards)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Draft = require(script.Parent.TextDraft)
local Numeric = require(script.Parent.NumericControl)

local Card = {}
function Card.new(
	parent: GuiObject,
	scope: Scope.Scope,
	input: Input.Input?,
	read: () -> number,
	_maximum: () -> number,
	change: (number) -> boolean,
	previewSize: ((number) -> ())?
)
	local root = Cards.new(parent, "PanelSize", 46)
	local title = Cards.label(root, "Panel size", 2, 18)
	title.TextSize, title.Font, title.Size = 11, Enum.Font.GothamMedium, UDim2.new(1, -140, 0, 18)

	local help = Cards.label(root, "Makes the whole editor bigger or smaller", 18, 16)
	help.Name, help.TextSize, help.TextColor3, help.Size =
		"Hint", 10, Gui.colors.muted, UDim2.new(1, -174, 0, 16)
	Cards.masterTextSize(help, 6.5)

	local function button(name: string, kind: string, right: number): TextButton
		local b = Gui.button(root, "", {
			Name = name,
			Position = UDim2.new(1, right, 0, 10),
			Size = UDim2.fromOffset(44, 26),
			ZIndex = 94,
		})
		Gui.stroke(b, Gui.tint("border", Gui.colors.border))

		Icons.mount(b, kind, Gui.colors.text, 24)
		return b
	end

	local smaller, bigger =
		button("Smaller", "PanelScaleMinus", -104), button("Bigger", "PanelScalePlus", -52)

	local percent = Gui.textbox(root, {
		Name = "Percent",
		Position = UDim2.new(1, -160, 0, 13),
		Size = UDim2.fromOffset(48, 22),
		TextSize = 10,
		Font = Enum.Font.RobotoMono,
		TextXAlignment = Enum.TextXAlignment.Right,
		BackgroundTransparency = 1,
		ZIndex = 94,
	})
	Cards.masterTextSize(percent, 8)

	local function set(value: number): boolean
		if value ~= value or math.abs(value) == math.huge then
			return false
		end

		return change(Sizes.normalize(value))
	end

	Cards.favoriteNumber({ root, percent }, "PanelSize.Value", "Panel size", read, set, function(value)
		return tostring(value) .. " %"
	end)

	local function display()
		percent.Text = tostring(read()) .. " %"
	end

	local owner = { closed = false, message = "", emit = display }
	local function context(): Draft.Context?
		if scope.destroyed then
			return nil
		end

		return { owner = owner, epoch = 0, revision = read(), keyId = "PanelSize" }
	end

	local draft = Draft.bind(percent, scope, context, function(text)
		local value = tonumber(text:match("^%s*(%d+)%s*%%?%s*$") or "")
		local accepted = value == nil or set(value)
		display()

		return accepted
	end, read)

	if previewSize then
		local before, shown = 0, 0
		draft.enableLive({
			read = read,
			clamp = Sizes.normalize,

			begin = function()
				before, shown = read(), read()
				return true
			end,

			change = function(value)
				shown = value
				previewSize(value)
				return true
			end,

			finish = function(cancel)
				if not cancel and read() == before then
					set(shown)
				end

				previewSize(read())
			end,
		})
	end

	local numeric: Numeric.Control? = nil

	if input then
		local before, preview = 0, 0
		numeric = Numeric.attach(percent, input, scope, {
			read = read,

			step = function()
				return 1
			end,

			steps = { 1, 2, 5, 10 },
			initialStep = 1,
			context = context,
			clamp = Sizes.normalize,

			beforeDrag = function()
				draft.cancel()
				percent:ReleaseFocus(false)
			end,

			begin = function()
				before, preview = read(), read()
				return true
			end,

			change = function(value)
				preview = value
				return true
			end,

			finish = function(cancel)
				if not cancel and read() == before then
					set(preview)
				end

				display()
			end,

			format = function(value)
				return tostring(value) .. " %"
			end,
		})
	end

	scope:addCleanup(function()
		owner.closed = true
	end)

	for target, step in { [smaller] = -5, [bigger] = 5 } do
		local function adjust(): boolean
			return set(read() + step)
		end

		Registry.control(
			target,
			scope,
			"Settings.PanelSize." .. target.Name,
			"Panel size · " .. target.Name,
			"Panel",
			nil,
			adjust
		)

		scope:track(target.Activated:Connect(adjust))
	end

	return {
		root = root,
		smaller = smaller,
		bigger = bigger,
		percent = percent,
		draft = draft,
		control = numeric,

		settle = function(): boolean
			if (percent:IsFocused() or draft.editing()) and not draft.commit() then
				return false
			end

			if percent:IsFocused() then
				percent:ReleaseFocus(false)
			end

			return true
		end,

		help = help,
		set = set,

		reset = function()
			return set(Sizes.default)
		end,

		render = function(): number
			local selected = read()

			if not percent:IsFocused() and not draft.editing() and not (numeric and numeric.dragging) then
				display()
			end

			smaller.Active, bigger.Active = selected > Sizes.minimum, selected < Sizes.maximum
			local hintHeight = Cards.fitText(help, 16)
			local height = math.max(46, help.Position.Y.Offset + hintHeight + 6)
			root.Size = UDim2.new(root.Size.X.Scale, root.Size.X.Offset, 0, height)

			return height
		end,
	}
end

return Card
