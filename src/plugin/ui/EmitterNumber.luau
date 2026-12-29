--!strict
local Gui = require(script.Parent.Gui)
local PanelScale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Draft = require(script.Parent.TextDraft)
local Numeric = require(script.Parent.NumericControl)
local Steps = require(script.Parent.WheelSteps)
local Tokens = require(script.Parent.DesignTokens).colors
local Format = require(script.Parent.Parent.editor.NumberFormat)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)
local TextService = game:GetService("TextService")
local EdgeMarker = require(script.Parent.FieldEdgeMarker)
local ScrollFieldClip = require(script.Parent.ScrollFieldClip)

local Cell = {}

export type Options = {
	name: string?,
	unit: string?,
	leftInset: number?,
	kind: string,
	low: number,
	high: number,
	integer: boolean?,
	read: () -> number?,
	change: (number) -> boolean,
	context: () -> Draft.Context?,
	begin: () -> boolean,
	finish: (boolean) -> (),
	enabled: () -> boolean,
	native: (() -> boolean)?,
	-- True when the value equals its default: drawn in muted gray (E3).
	muted: (() -> boolean)?,
	blank: (() -> boolean)?,
	caption: GuiObject?,
	captionHit: (() -> boolean)?,
	-- The configured caption gesture resets only a changed value.
	captionRight: (() -> boolean)?,
	parse: ((string, number) -> (number?, string?))?,
	applyText: ((string) -> boolean)?,
	wheelChange: ((number) -> boolean)?,
	wheelClamp: ((number) -> number)?,
}

function Cell.new(parent: Instance, scope: Scope.Scope, input: Input.Input, options: Options)
	local leftInset = options.leftInset or 0
	local box = Gui.textbox(parent, {
		Name = options.name or "Number",
		Size = UDim2.fromScale(1, 1),
		TextSize = 13,
		Font = Enum.Font.RobotoMono,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = Gui.tint("insetField", Tokens.insetField),
	})

	-- Keep one rounded outline for all states and leave the TextBox's
	-- native focus/selection rendering independent of the border.
	local outline = Gui.frame(box, {
		Name = "FieldOutline",
		Position = UDim2.fromOffset(-leftInset, 0),
		Size = UDim2.new(1, leftInset, 1, 0),
		BackgroundTransparency = 1,
		Interactable = false,
		ZIndex = box.ZIndex,
	})

	local corner = box:FindFirstChildOfClass("UICorner")
	Gui.corner(outline, if corner then corner.CornerRadius.Offset else 5)
	box:SetAttribute("PFXOwnHoverStroke", true)

	local stroke = Gui.stroke(outline, Gui.tint("chipStroke", Tokens.chipStroke))
	stroke.BorderStrokePosition = Enum.BorderStrokePosition.Inner
	stroke.LineJoinMode = Enum.LineJoinMode.Round

	local unitText = options.unit or ""
	local unitWidth = math.ceil(
		TextService:GetTextSize(unitText, 11, Enum.Font.Gotham, Vector2.new(100, 24)).X
	) + 2

	local unit = Gui.label(box, {
		Name = "Unit",
		Text = unitText,
		TextSize = 11,
		TextColor3 = Gui.colors.dim,
		TextMinimum = 3,
		Size = UDim2.new(0, unitWidth, 1, 0),
		TextTruncate = Enum.TextTruncate.None,
		ZIndex = box.ZIndex + 1,
		Interactable = false,
	})

	local padding: UIPadding? = nil

	if unitText ~= "" or leftInset > 0 then
		local unitPadding = Instance.new("UIPadding")
		unitPadding.PaddingLeft = UDim.new(0, leftInset)
		unitPadding.Parent = box
		padding = unitPadding
	end

	local function clamp(n: number): number
		return math.clamp(if options.integer then math.round(n) else n, options.low, options.high)
	end

	local function parse(text: string): boolean
		if options.applyText then
			return options.applyText(text)
		end

		local base = options.read()
		local n: number? = nil
		local errorText: string? = nil

		if options.parse then
			if base == nil then
				errorText = "Enter a value before using relative arithmetic."
			else
				n, errorText = options.parse(text, base)
			end
		elseif string.find(text, "~", 1, true) then
			errorText = "This field takes a single value."
		elseif base == nil and (Arithmetic.relative(text) or Arithmetic.usesCurrent(text)) then
			errorText = "Enter a value before using relative arithmetic."
		else
			n, errorText = Arithmetic.evaluate(text, base)
		end

		if not n or n ~= n or math.abs(n) == math.huge then
			local c = options.context()
			if c and c.owner then
				c.owner.message = errorText or "Enter a finite number."
				c.owner:emit()
			end

			return false
		end

		return options.change(clamp(n))
	end

	local applyingText = false
	local draft = Draft.bind(box, scope, options.context, function(text)
		if options.blank and options.blank() and string.match(text, "^%s*$") then
			return true
		end

		applyingText = true
		local ok = parse(text)
		applyingText = false

		return ok
	end, options.read, nil, options.blank)

	local function settle(): boolean
		if box:IsFocused() or draft.editing() or draft.retain() then
			if not draft.commit() then
				return false
			end

			box:ReleaseFocus(false)
		end

		return true
	end

	local function cancelDraft()
		draft.cancel()
		box:ReleaseFocus(false)
	end

	local setVisible = ScrollFieldClip.track(box, scope, function()
		if box:IsFocused() and not settle() then
			cancelDraft()
		end
	end)

	local wheelLease: Draft.Context? = nil
	local render: () -> () = function() end
	local hovered = false

	local function valid(): boolean
		if not options.enabled() then
			return false
		end

		if not wheelLease then
			return true
		end

		local c = options.context()

		return c ~= nil
			and c.owner == wheelLease.owner
			and c.epoch == wheelLease.epoch
			and c.revision == wheelLease.revision
			and c.keyId == wheelLease.keyId
	end

	local numeric = Numeric.attach(box, input, scope, {
		visualChanged = function()
			render()
		end,

		read = options.read,
		clamp = clamp,

		step = function()
			return Steps.get(options.kind).base
		end,

		steps = if options.integer then { 100, 10, 1 } else { 1, 0.1, 0.01 },
		initialStep = if options.integer then 1 else 0.1,
		context = options.context,
		caption = options.caption,
		captionHit = options.captionHit,
		captionRight = options.captionRight,
		format = Format.short,

		beforeDrag = function()
			draft.cancel()
			box:ReleaseFocus(false)
		end,

		begin = function()
			local ok = options.enabled() and options.begin()
			if ok then
				wheelLease = options.context()
			end

			return ok
		end,

		change = function(n)
			local ok = options.change(n)
			if ok then
				wheelLease = options.context()
			end

			return ok
		end,

		finish = function(cancel)
			options.finish(cancel)
			wheelLease = nil
		end,

		wheel = {
			caption = false,

			change = function(n)
				local ok = if options.wheelChange then options.wheelChange(n) else options.change(n)
				if ok then
					wheelLease = options.context()
				end

				return ok
			end,

			clamp = function(n)
				return if options.wheelClamp then options.wheelClamp(clamp(n)) else clamp(n)
			end,

			steps = function()
				return Steps.get(options.kind)
			end,

			prepare = function()
				wheelLease = nil
				return settle()
			end,

			valid = valid,

			pending = function()
				return draft.retain()
			end,
		},
	})

	draft.enableLive(numeric.options)
	local edge = EdgeMarker.new(box, Gui.tint("accent", Gui.colors.accent), leftInset)
	edge.Name, edge.ZIndex = "ChangedEdge", box.ZIndex + 4
	(edge:FindFirstChild("Shape") :: Frame).ZIndex = edge.ZIndex

	render = function()
		if scope.destroyed or not box.Parent then
			return
		end

		-- One look for every field (no second teal for native values, E3).
		local muted = options.muted ~= nil and options.muted() and not box:IsFocused()
		Gui.paint(box, "BackgroundColor3", Gui.tint("insetField", Tokens.insetField))
		box.TextColor3 = if muted then Gui.colors.dim else Gui.colors.text
		Gui.textMinimum(box, if muted then 3 else 4.5)

		local enabled = options.enabled()
		local active = enabled
			and (box:IsFocused() or hovered or numeric.pressed)
			and not input:modalBlocked(box)

		Gui.paint(
			stroke,
			"Color",
			if active
				then Gui.tint("selectedStroke", Gui.colors.accent)
				else Gui.tint("chipStroke", Tokens.chipStroke)
		)

		box.TextEditable = enabled and box:GetAttribute("NumericCapture") ~= true
		local n = options.read()
		local blank = options.blank ~= nil and options.blank()
		box.PlaceholderText = if blank and box:IsFocused() and n ~= nil then Format.short(n) else ""
		if
			not applyingText
			and not box:IsFocused()
			and not draft.editing()
			and not draft.retain()
			and not numeric.dragging
		then
			box.Text = if n ~= nil and not blank then Format.short(n) else ""
		end

		unit.Visible = unitText ~= "" and not box:IsFocused()

		if padding then
			local contentWidth = math.max(0, PanelScale.logicalSize(box).X - leftInset)
			local numberWidth =
				TextService:GetTextSize(box.Text, box.TextSize, box.Font, Vector2.new(10000, 24)).X
			local desired = contentWidth / 2 + numberWidth / 2 + 5
			local left = math.min(desired, math.max(0, contentWidth - unitWidth))
			unit.Position = UDim2.fromOffset(left, 0)

			-- Reserve text space while keeping the outline on the full field rect.
			local rightPadding = if unit.Visible then math.ceil(2 * (desired - left)) else 0
			padding.PaddingRight = UDim.new(0, rightPadding)
			outline.Position = UDim2.fromOffset(-leftInset, 0)
			outline.Size = UDim2.new(1, leftInset + rightPadding, 1, 0)
		end

		edge.Visible = options.muted ~= nil and not options.muted()
	end

	local function hover(value: boolean)
		hovered = value and not input:modalBlocked(box)
		render()
	end

	scope:track(input.modalChanged.Event:Connect(function()
		if hovered or box:IsFocused() or numeric.pressed then
			hover(hovered)
		end
	end))

	scope:track(box.MouseEnter:Connect(function()
		hover(true)
	end))

	scope:track(box.MouseLeave:Connect(function()
		hover(false)
	end))

	scope:track(box.Focused:Connect(render))
	scope:track(box.FocusLost:Connect(function()
		-- Commit the draft before repainting; native blur handlers can run in
		-- the opposite order from their connections once IsFocused is false.
		task.defer(function()
			if not scope.destroyed then
				if options.blank and options.blank() and not box:IsFocused() and draft.retain() then
					draft.cancel()
				end

				render()
			end
		end)
	end))

	return {
		box = box,
		stroke = stroke,
		hover = hover,
		unit = unit,
		draft = draft,
		numeric = numeric,
		render = render,
		settle = settle,
		setVisible = setVisible,
		clamp = clamp,

		typing = function()
			return box:IsFocused() or draft.editing() or draft.retain()
		end,

		cancel = cancelDraft,
	}
end

return Cell
