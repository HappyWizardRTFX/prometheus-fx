--!strict
-- The number fields of the menu.
local Gui = require(script.Parent.Parent.Gui)
local FieldOutline = require(script.Parent.Parent.FieldOutline)
local Draft = require(script.Parent.Parent.TextDraft)
local Numeric = require(script.Parent.Parent.NumericControl)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Fields = {}

local ladderSteps = { 1, 2, 5, 10 }

local wheelSteps = { base = 1, shift = 10, ctrl = 1 }

-- Creates the function that makes a number field.
function Fields.createField(flip: Context.Context)
	local scope = flip.scope
	local input = flip.input
	local menu = flip.menu
	local owner = flip.owner
	local paintSelection = flip.paintSelection

	local function numberField(
		parent: GuiObject,
		name: string,
		position: UDim2,
		size: Vector2,
		isAxis: boolean,
		read: () -> number,
		apply: (number) -> boolean
	)
		local box = Gui.textbox(parent, {
			Name = name,
			Position = position,
			Size = UDim2.fromOffset(size.X, size.Y),
			TextSize = 11,
			Text = "",
			TextXAlignment = Enum.TextXAlignment.Center,
			ClearTextOnFocus = false,
			ZIndex = 64,
		})
		local setSelected = FieldOutline.attach(box, input, scope, flip.fieldOutline)

		if isAxis then
			table.insert(flip.axisSelection, setSelected)
		end

		local function context(): Draft.Context?
			return if menu.Visible
				then { owner = owner, epoch = flip.epoch, revision = flip.revision, keyId = name }
				else nil
		end

		local function clamp(value: number): number
			return if isAxis then Helpers.axisValue(value) else math.max(0, value)
		end

		local function format(value: number): string
			return string.format("%.9g", value)
		end

		local draft = Draft.bind(box, scope, context, function(value)
			local n = tonumber(value)
			if not n or n ~= n or math.abs(n) == math.huge then
				flip.ports.notice("Enter a number.")
				return false
			end

			return apply(clamp(n))
		end, read)

		local held: Draft.Context? = nil
		local candidate: number? = nil

		local function valid(): boolean
			return menu.Visible
				and not owner.closed
				and (not held or (held.epoch == flip.epoch and held.revision == flip.revision))
		end

		local function showValue()
			box.Text = format(candidate or read())
		end

		local function stage(value: number): boolean
			if not held or not valid() or value ~= value or math.abs(value) == math.huge then
				return false
			end

			candidate = value

			if isAxis and flip.pendingCustom ~= box then
				flip.pendingCustom = box
				paintSelection()
			end

			return true
		end

		local function stagedValue(): number
			return candidate or read()
		end

		local function releaseDraft(cancel: boolean): boolean
			if not cancel and box:IsFocused() and not draft.commit() then
				return false
			end

			draft.cancel()

			if box:IsFocused() then
				box:ReleaseFocus(false)
			end

			return true
		end

		local numeric = Numeric.attach(box, input, scope, {
			read = stagedValue,

			step = function()
				return 1
			end,

			clamp = clamp,
			context = context,
			format = format,
			selectAllOnClick = true,
			steps = ladderSteps,
			initialStep = 1,

			beforeDrag = function()
				releaseDraft(true)
			end,

			begin = function()
				if not valid() then
					return false
				end

				held = context()
				return held ~= nil
			end,

			change = stage,

			finish = function(cancel)
				local value, accepted = candidate, not cancel and valid()
				held, candidate = nil, nil

				if flip.pendingCustom == box then
					flip.pendingCustom = nil
				end

				if value ~= nil and accepted then
					apply(value)
				end

				showValue()
				paintSelection()
			end,

			wheel = {
				caption = false,
				showBadge = false,

				steps = function()
					return wheelSteps
				end,

				prepare = function()
					return releaseDraft(false)
				end,

				valid = valid,

				change = function(value)
					if not stage(value) then
						return false
					end

					showValue()
					return true
				end,
			},
		})

		draft.enableLive(numeric.options)
		table.insert(flip.fields, { box = box, draft = draft, read = stagedValue })
		return box
	end
	flip.numberField = numberField
end

-- Creates the fields.
function Fields.create(flip: Context.Context)
	local ports = flip.ports
	local menu = flip.menu
	local label = flip.label
	local custom = flip.custom
	local numberField = flip.numberField

	local columnsBox = numberField(
		custom,
		"Columns",
		UDim2.fromOffset(57, 2),
		Vector2.new(32, 20),
		true,
		function()
			return flip.state.FlipbookSizeX
		end,
		function(value)
			return ports.apply({ layout = Helpers.layouts.Custom, columns = value })
		end
	)
	flip.columnsBox = columnsBox

	local rowsBox = numberField(
		custom,
		"Rows",
		UDim2.fromOffset(103, 2),
		Vector2.new(32, 20),
		true,
		function()
			return flip.state.FlipbookSizeY
		end,
		function(value)
			return ports.apply({ layout = Helpers.layouts.Custom, rows = value })
		end
	)
	flip.rowsBox = rowsBox

	local bothBox = numberField(
		custom,
		"ColumnsAndRows",
		columnsBox.Position,
		Vector2.new(78, 20),
		true,
		function()
			return flip.state.FlipbookSizeX
		end,
		function(value)
			return ports.apply({ layout = Helpers.layouts.Custom, columns = value, rows = value })
		end
	)
	flip.bothBox = bothBox

	bothBox.Visible = false
	flip.scope:track(bothBox.FocusLost:Connect(function()
		if not bothBox:IsFocused() then
			bothBox.Visible = false
			columnsBox.Visible, rowsBox.Visible, flip.multiply.Visible = true, true, true
		end
	end))

	flip.divider = Gui.frame(menu, {
		Name = "Divider",
		Position = UDim2.fromOffset(9, 89),
		Size = UDim2.fromOffset(141, 1),
		BackgroundColor3 = Gui.tint("menuDivider", Tokens.colors.menuDivider),
		Interactable = false,
		ZIndex = 61,
	})

	label(menu, "SpeedLabel", "Speed", 9, 94, 50, 20, 11)

	flip.speedBox = numberField(
		menu,
		"Speed",
		UDim2.fromOffset(62, 94),
		Vector2.new(44, 20),
		false,
		function()
			return flip.speed
		end,
		function(value)
			return ports.apply({ speed = value })
		end
	)

	flip.speedUnit = label(menu, "SpeedUnit", "fps", 112, 94, 30, 20, 11)
end

return Fields
