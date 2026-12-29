--!strict
-- Creates and reuses the rows.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Scope = require(script.Parent.Parent.Scope)
local Input = require(script.Parent.Parent.InputAdapter)
local Action = require(script.Parent.Parent.ActionLease)
local Tokens = require(script.Parent.Parent.DesignTokens).colors
local Help = require(script.Parent.Parent.HelpContent)
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Rows = {}

local function rowChild(container: Instance, name: string): any
	return assert(container:FindFirstChild(name), "Missing group row template component: " .. name)
end

-- Copies the first row, which is much faster than building every row.
local function copyRow(card: Context.Context, prototype: TextButton, index: number): Context.RowView
	local frame = prototype:Clone()
	frame.Name = "Row" .. index
	frame.Parent = card.list
	local eye, chips = rowChild(frame, "Solo"), rowChild(frame, "Chips")
	local arrow = rowChild(frame, "Chevron")
	local view: Context.RowView = {
		frame = frame,
		eye = eye,
		selectionStroke = frame:FindFirstChildOfClass("UIStroke") :: UIStroke,
		eyeStroke = eye:FindFirstChildOfClass("UIStroke") :: UIStroke,
		eyeOn = Icons.adopt(eye.EyeIcon, eye, "Eye", Gui.colors.muted, 16),
		eyeOff = Icons.adopt(eye.EyeOffIcon, eye, "EyeOff", Gui.colors.dim, 16),
		name = rowChild(frame, "EmitterName"),
		chips = chips,
		roblox = chips.Roblox,
		stream = { frame = chips.Stream, label = chips.Stream.Value },
		burst = { frame = chips.Burst, label = chips.Burst.Value },
		right = Icons.adopt(arrow.ChevronRightIcon, arrow, "ChevronRight", Gui.colors.dim, 14),
		down = Icons.adopt(arrow.ChevronDownIcon, arrow, "ChevronDown", Gui.colors.muted, 14),
	}

	Icons.adopt(chips.Stream.ModeStreamIcon, chips.Stream, "ModeStream", Gui.colors.accent, 12)
	Icons.adopt(chips.Burst.ModeBurstIcon, chips.Burst, "ModeBurst", Gui.colors.curve, 12)

	return view
end

-- A copy carries the colors that were on screen, so give it back the roles that
-- follow the theme.
local function restoreColors(view: Context.RowView)
	local frame, eye, name = view.frame, view.eye, view.name

	frame.TextColor3, eye.TextColor3, name.TextColor3 = Gui.colors.text, Gui.colors.text, Gui.colors.text

	local robloxText = view.roblox:FindFirstChild("Text") :: TextLabel
	robloxText.TextColor3 = Gui.colors.groupCaption
	view.stream.label.TextColor3, view.burst.label.TextColor3 = Gui.colors.text, Gui.colors.text
	Gui.paint(frame, "BackgroundColor3", Helpers.rowHover)
	Gui.paint(view.selectionStroke, "Color", Gui.tint("selectedStroke", Tokens.selStroke))
	Gui.paint(eye, "BackgroundColor3", Gui.tint("selection", Tokens.selFill))
	Gui.paint(view.eyeStroke, "Color", Gui.tint("selStroke", Tokens.selStroke, nil, true))
	Gui.paint(view.roblox, "BackgroundColor3", Helpers.tagBg)
	Gui.paint(view.stream.frame, "BackgroundColor3", Helpers.segBg)
	Gui.paint(view.burst.frame, "BackgroundColor3", Helpers.segBg)
end

-- The star that makes a layer the primary one. One star serves all rows.
local function primaryButton(card: Context.Context): TextButton
	local scope = card.scope
	local ports = card.ports

	local choice = card.primaryChoice
	if not choice then
		local fresh = Gui.button(card.list, "", {
			Name = "UseAsPrimary",
			Size = UDim2.fromOffset(20, 24),
			BackgroundTransparency = 1,
			ZIndex = 7,
		})
		choice, card.primaryChoice = fresh, fresh

		Icons.mount(fresh, "PrimaryStar", Gui.colors.muted, 16)
		ports.hint(fresh, "Use as primary", scope)
		local registry = Registry.of(fresh)
		if registry then
			registry:exclude(fresh, "Use as primary", "Helper")
		end

		scope:track(fresh.Activated:Connect(function()
			if card.choiceTarget and ports.usePrimary then
				ports.usePrimary(card.choiceTarget)
			end
		end))

		scope:track(fresh.MouseLeave:Connect(function()
			if card.choiceFrame and not card.input:inside(card.choiceFrame) then
				fresh.Visible = false
				card.choiceTarget, card.choiceFrame = nil, nil
			end
		end))
	end

	return assert(choice, "Missing primary choice control")
end

-- The hints of the row and its parts.
local function describeRow(card: Context.Context, view: Context.RowView, owner: Scope.Scope)
	local frame, eye = view.frame, view.eye

	local ports = card.ports

	ports.hint(eye, Helpers.eyeHint, owner)
	ports.hint(
		frame,
		"Click to select a layer. Double-click to edit the group from this emitter. Shift+click selects a range. Right-click toggles its fields. Use the eye to Solo selected emitters.",
		owner
	)

	Help.apply(frame, {
		title = "Emitter row",
		paragraphs = {},
		width = 300,
		rows = {
			{ combo = "Left-click", result = "Select a layer" },
			{ combo = "Double-click", result = "Open Emitter for the group" },
			{ combo = "Shift+left-click", result = "Select a range" },
			{ combo = "Right-click", result = "Show or hide its fields" },
		},
		footer = "Press Escape or click blank space to clear the selection.",
	})
end

-- Creates the functions that make and prepare rows.
function Rows.create(card: Context.Context)
	local input = card.input
	local ports = card.ports
	local actions = card.actions
	local rows = card.rows
	local settle = card.settle
	local toggleOpen = card.toggleOpen

	local rowPrototype: TextButton? = nil
	card.scope:addCleanup(function()
		if rowPrototype then
			rowPrototype:Destroy()
			rowPrototype = nil
		end
	end)

	local function makeRow(index: number, owner: Scope.Scope): Context.RowView
		local view: Context.RowView
		local cloned = rowPrototype ~= nil

		if rowPrototype then
			view = copyRow(card, rowPrototype, index)
		else
			view = card.rawRow(index)

			-- Capture the exact constructor tree before row callbacks/help/data.
			rowPrototype = view.frame:Clone()
		end

		local frame, eye, chips, name = view.frame, view.eye, view.chips, view.name
		local roblox = view.roblox

		if cloned then
			restoreColors(view)
		end

		local function nameSize()
			name.Size = UDim2.new(1, -(name.Position.X.Offset + 34 + PanelScale.logicalSize(chips).X), 1, 0)
		end

		owner:track(chips:GetPropertyChangedSignal("AbsoluteSize"):Connect(nameSize))
		owner:track(frame.MouseEnter:Connect(function()
			frame.BackgroundTransparency = 0
			local row = rows[index]
			if
				not row
				or not ports.usePrimary
				or type(row.emitter) == "table"
				or (ports.canUsePrimary and not ports.canUsePrimary(row.emitter))
				or (ports.primary and ports.primary(row.emitter))
			then
				return
			end

			local placed = primaryButton(card)

			card.choiceTarget, card.choiceFrame = row.emitter, frame
			placed.Position = UDim2.fromOffset(31, frame.Position.Y.Offset + 5)
			placed.Visible = true
		end))

		owner:track(frame.MouseLeave:Connect(function()
			local row = rows[index]
			if
				row
				and card.choiceTarget == row.emitter
				and card.primaryChoice
				and not input:inside(card.primaryChoice)
			then
				card.primaryChoice.Visible = false
				card.choiceTarget, card.choiceFrame = nil, nil
			end

			frame.BackgroundTransparency = if row
					and (card.opened[row.emitter] ~= nil or card.picked[row.emitter])
				then 0
				else 1
		end))

		actions["row" .. index] = Action.bind(
			frame,
			owner,
			input,
			ports.context,
			ports.generation,
			settle,
			function()
				return toggleOpen(index)
			end,
			function()
				return toggleOpen(index)
			end,
			function(event)
				return Input.isButton(event, "Right") or event.UserInputType == Enum.UserInputType.Keyboard
			end
		)

		actions["eye" .. index] = Action.bind(
			eye,
			owner,
			input,
			ports.context,
			ports.generation,
			settle,
			function()
				return card.solo(index)
			end
		)

		describeRow(card, view, owner)

		owner:track(frame.InputBegan:Connect(function(event)
			card.rowPress(index, event)
		end))

		ports.hint(
			roblox,
			"Plain Roblox emitter: it emits by itself from Rate. Emit all does not control it.",
			owner
		)

		return view
	end
	card.makeRow = makeRow

	local function prepareRows(memberCount: number): (() -> ())?
		if #card.views > 0 or #rows > 0 or card.preparedRows then
			return nil
		end

		local state = { scope = Scope.new(), views = {} :: { Context.RowView }, dispose = function() end }
		card.preparedRows = state

		for index = 1, math.min(memberCount, Context.MAX_ROWS) do
			local view = makeRow(index, state.scope)
			view.frame.Visible = false
			table.insert(state.views, view)
		end

		state.dispose = function()
			if card.preparedRows ~= state then
				return
			end

			card.preparedRows = nil
			state.scope:destroy()

			for index, view in state.views do
				view.frame:Destroy()
				actions["row" .. index], actions["eye" .. index] = nil, nil
			end
		end

		return state.dispose
	end
	card.prepareRows = prepareRows
end

return Rows
