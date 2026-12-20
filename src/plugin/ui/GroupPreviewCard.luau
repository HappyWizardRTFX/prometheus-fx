--!strict
local PanelScale = require(script.Parent.PanelScale)
-- Selection card for several emitters (final design 2026-11-11): player row,
-- then one row per emitter with a single button (eye = Solo). Left click picks
-- a layer. Double-click opens the group editor, right-click toggles inline fields.
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Draft = require(script.Parent.TextDraft)
local Action = require(script.Parent.ActionLease)
local Layout = require(script.Parent.GroupPreviewLayout)
local GroupFields = require(script.Parent.GroupEmitterFields)
local Amount = require(script.Parent.Parent.studio.GroupAmount)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Tokens = require(script.Parent.DesignTokens).colors
local Light = require(script.Parent.ThemeTokens).light
local Playing = require(script.Parent.PreviewPlaying)
local Help = require(script.Parent.HelpContent)
local Feedback = require(script.Parent.ButtonFeedback)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Card = {}
Card.maxRows = 48
Card.rowPitch = 36
export type Skipped = { name: string, reason: string }
export type State = {
	title: string,
	count: number,
	previewable: number,
	preparing: boolean,
	stoppable: boolean,
	replay: boolean,
	playing: boolean?,
	timer: boolean,
	elapsed: number,
	phase: string,
	skipped: { Skipped },
	message: string,
}
export type Ports = {
	light: (() -> boolean)?,
	context: () -> Draft.Context?,
	generation: () -> number,
	settle: () -> boolean,
	emit: () -> boolean,
	stop: () -> (),
	replay: (boolean) -> boolean,
	state: () -> State,
	hint: (GuiObject, string, Scope.Scope?) -> (),
	members: (() -> { any })?,
	committed: ((any) -> ())?,
	select: ((any) -> ())?,
	primary: ((any) -> boolean)?,
	primarySpacing: (() -> boolean)?,
	parentLabel: ((any) -> string?)?,
	usePrimary: ((any) -> boolean)?,
	openEmitter: ((Instance) -> boolean)?,
	canUsePrimary: ((any) -> boolean)?,
	-- "solo" | "hidden" | "normal" | "outside" | "blocked"
	soloState: ((any) -> string)?,
	solo: ((any, { any }?) -> (boolean, string))?,
	soloAll: (({ any }, boolean) -> (boolean, string))?,
	soloActive: (() -> boolean)?,
	clearSolo: (() -> (boolean, string))?,
}
local segBg = Gui.tint("panel", Gui.colors.groupSegment)
local rowHover = Gui.tint("buttonFill", Gui.colors.groupHover)
local tagBg = Gui.tint("panel", Gui.colors.tag)
local stopLive = Gui.tint("buttonFill", Gui.colors.liveStop)
local nativeReason = "Native emission"
local eyeHint = "Solo: show only highlighted emitters in the scene."
type Chip = { frame: Frame, label: TextLabel }
type RowView = {
	frame: TextButton,
	eye: TextButton,
	eyeStroke: UIStroke,
	selectionStroke: UIStroke,
	eyeOn: Frame,
	eyeOff: Frame,
	name: TextLabel,
	primaryMark: Frame?,
	chips: Frame,
	roblox: Frame,
	stream: Chip,
	burst: Chip,
	right: Frame,
	down: Frame,
}
type RowData = {
	emitter: any,
	config: Schema.ConfigV2?,
	name: string,
	controlled: boolean,
	parentLabel: string?,
}
function Card.new(parent: Instance, scope: Scope.Scope, input: Input.Input, ports: Ports)
	local root = Gui.frame(parent, {
		Name = "GroupPreview",
		Active = true,
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(0, 0),
		Size = UDim2.fromScale(1, 1),
		Visible = false,
	})
	local viewport = Gui.scroller(root, {
		Name = "Card",
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		BackgroundTransparency = 0,
		ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(),
		Size = UDim2.fromOffset(420, 160),
		ClipsDescendants = true,
	})
	Gui.corner(viewport, 6)
	local playing = Playing.new(viewport)
	local title = Gui.label(viewport, {
		Name = "SelectionName",
		TextSize = 14,
		FontFace = Font.new("rbxasset://fonts/families/GothamSSm.json", Enum.FontWeight.SemiBold),
		RichText = false,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local secondary = Gui.colors.groupSecondary
	local count = Gui.label(viewport, {
		Name = "EmitterCount",
		TextSize = 11,
		TextColor3 = secondary,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	Gui.textMinimum(count, 3)
	local buttons: { [string]: TextButton } = {}
	for _, id in { "emit", "stop", "replay", "soloAll" } do
		buttons[id] = Gui.button(viewport, if id == "emit" then "Emit all" else "", {
			Name = if id == "soloAll" then "SoloAll" else id,
			TextSize = 11,
			TextTruncate = Enum.TextTruncate.AtEnd,
			Size = UDim2.fromOffset(if id == "emit" then 96 else 30, 30),
			AutoButtonColor = false,
		})
		Gui.corner(buttons[id], 6)
	end
	buttons.emit.Font = Enum.Font.GothamBold
	Gui.paint(buttons.emit, "BackgroundColor3", Gui.tint("accent", Gui.colors.accent))
	buttons.emit.TextColor3 = Tokens.primaryText
	local emitPad = Instance.new("UIPadding")
	emitPad.PaddingLeft, emitPad.Parent = UDim.new(0, 18), buttons.emit
	local emitIcon = Icons.mount(buttons.emit, "Emit", Tokens.primaryText, 16)
	local emitFeedback = Feedback.emit(buttons.emit)
	local emitOutline = buttons.emit:FindFirstChild("Feedback") :: Frame
	-- UIPadding indents the text and icon. The pressed outline covers the whole button.
	emitOutline.Position, emitOutline.Size = UDim2.fromOffset(-18, 0), UDim2.new(1, 18, 1, 0)
	emitIcon.Position = UDim2.fromOffset(4, 15)
	local stopIcon = Icons.mount(buttons.stop, "Stop", Gui.colors.dim, 16)
	local loopIcon = Icons.mount(buttons.replay, "Repeat", Gui.colors.muted, 16)
	local loopStroke = Gui.stroke(buttons.replay, Gui.tint("selStroke", Tokens.selStroke, nil, true))
	local soloAllIcon = Icons.mount(buttons.soloAll, "EyesAll", Gui.colors.muted, 16)
	local soloAllStroke = Gui.stroke(buttons.soloAll, Gui.tint("selStroke", Tokens.selStroke, nil, true))
	local timer =
		Gui.label(viewport, { Name = "Timer", TextSize = 10, TextColor3 = secondary, Font = Enum.Font.Code })
	Gui.textMinimum(timer, 3)
	local problem = Gui.button(viewport, "", {
		Name = "Skipped",
		TextSize = 10,
		BackgroundTransparency = 1,
		TextXAlignment = Enum.TextXAlignment.Left,
		TextTruncate = Enum.TextTruncate.AtEnd,
	})
	local message = Gui.label(
		viewport,
		{ Name = "Message", TextSize = 10, TextColor3 = Tokens.statusText, RichText = false }
	)
	local list = Gui.frame(viewport, { Name = "Emitters", BackgroundTransparency = 1, Visible = false })
	local more = Gui.label(list, { Name = "More", TextSize = 10, TextColor3 = secondary, Visible = false })
	local primaryChoice: TextButton? = nil
	local choiceTarget: any = nil
	local choiceFrame: GuiObject? = nil
	local detailRows: { Frame } = {}
	local detailScope = Scope.new()
	local rowScope = Scope.new()
	local preparedRows: { scope: Scope.Scope, views: { RowView }, dispose: () -> () }? = nil
	local rendering = false
	local render: () -> ()
	local queued = false
	local function queue()
		if queued or scope.destroyed then
			return
		end
		queued = true
		task.defer(function()
			queued = false
			if not scope.destroyed and root.Visible then
				render()
			end
		end)
	end
	local note = ""
	local opened: { [any]: any } = {}
	local lastOpen: any = nil
	local listApi: any = nil
	local function closeEditor(emitter: any)
		local owner = opened[emitter]
		opened[emitter] = nil
		if owner then
			owner.destroy()
		end
		if lastOpen == emitter then
			lastOpen = nil
		end
	end
	local function closeEditors()
		for emitter in opened do
			closeEditor(emitter)
		end
	end
	scope:addCleanup(function()
		detailScope:destroy()
		rowScope:destroy()
		if preparedRows then
			preparedRows.scope:destroy()
		end
		closeEditors()
	end)
	local expanded = false
	local detailsKey: string? = nil
	local timerStamp: number? = nil
	local actions: { [string]: any } = {}
	local rows: { RowData } = {}
	local views: { RowView } = {}
	local memberKey = ""
	local overflow = 0
	local dirty = true
	local picked: { [any]: boolean } = {}
	local anchor: any = nil
	local lastPress: { emitter: any, generation: number, at: number, point: Vector2, anchor: any, picked: boolean? }? =
		nil
	local function rebuild(skipped: { Skipped })
		local parts = {}
		for _, entry in skipped do
			table.insert(
				parts,
				string.format("%d:%s%d:%s", #entry.name, entry.name, #entry.reason, entry.reason)
			)
		end
		local key = table.concat(parts, "\1")
		if key == detailsKey then
			return
		end
		detailsKey = key
		detailScope:destroy()
		detailScope = Scope.new()
		for _, row in detailRows do
			row:Destroy()
		end
		table.clear(detailRows)
		if not expanded then
			return
		end
		for i, entry in skipped do
			local row = Gui.frame(viewport, { Name = "Reason" .. i, BackgroundTransparency = 1 })
			local name = Gui.label(row, {
				Name = "Emitter",
				Text = entry.name,
				TextSize = 10,
				RichText = false,
				Size = UDim2.new(1, 0, 0, 14),
			})
			local reason = Gui.label(row, {
				Name = "Reason",
				Text = entry.reason,
				TextSize = 10,
				TextColor3 = secondary,
				RichText = false,
				Position = UDim2.fromOffset(0, 14),
				Size = UDim2.new(1, 0, 0, 14),
			})
			Gui.textMinimum(reason, 3)
			ports.hint(name, entry.name, detailScope)
			ports.hint(reason, entry.reason, detailScope)
			table.insert(detailRows, row)
		end
	end
	local function settle(): boolean
		return ports.settle()
	end
	local function soloAllState(eligible: { any }?): (boolean, boolean)
		if not ports.members or not ports.soloState or not ports.soloAll then
			return false, false
		end
		local hasEligible, allSoloed = false, true
		for _, emitter in ports.members() do
			local state = ports.soloState(emitter)
			if state ~= "outside" and state ~= "blocked" then
				hasEligible = true
				if eligible then
					table.insert(eligible, emitter)
				end
				if state ~= "solo" then
					if not eligible then
						return false, true
					end
					allSoloed = false
				end
			end
		end
		return hasEligible and allSoloed, hasEligible
	end
	-- P500: RMB on Solo all clears Solo for every eye in this list (all visible, none soloed).
	local function clearSolo(): boolean
		local eligible = {}
		local _, hasEligible = soloAllState(eligible)
		if not hasEligible then
			return false
		end
		if ports.clearSolo then
			if ports.soloActive and not ports.soloActive() then
				return true
			end
			local ok, failure = ports.clearSolo()
			note = if ok then "" else failure
			render()
			return ok
		end
		local apply = ports.soloAll
		if not apply then
			return false
		end
		local anySolo = false
		for _, emitter in eligible do
			if ports.soloState and ports.soloState(emitter) == "solo" then
				anySolo = true
			end
		end
		if not anySolo then
			return true
		end
		local ok, failure = apply(eligible, false)
		note = if ok then "" else failure
		render()
		return ok
	end
	for id, button in buttons do
		if id ~= "soloAll" then
			Registry.tag(button, "Emitter.Transport." .. id)
		else
			local registry = Registry.of(button)
			if registry then
				registry:exclude(button, "Solo all", "EmitterTrack")
			end
		end
		actions[id] = Action.bind(button, scope, input, ports.context, ports.generation, function()
			return id == "stop" or ports.settle()
		end, function()
			if id == "emit" then
				return ports.emit()
			elseif id == "stop" then
				ports.stop()
				return true
			elseif id == "replay" then
				return ports.replay(not ports.state().replay)
			end
			local apply = ports.soloAll
			local eligible = {}
			local on, hasEligible = soloAllState(eligible)
			if not apply or not hasEligible then
				return false
			end
			local ok, failure = apply(eligible, not on)
			note = if ok then "" else failure
			render()
			return ok
		end, if id == "soloAll" then clearSolo else nil)
	end
	ports.hint(
		buttons.emit,
		"Emit the highlighted emitters, or the whole Explorer selection when none are highlighted"
	)
	ports.hint(buttons.stop, "Stop preview and cancel Loop. Existing particles keep their Roblox lifetime.")
	ports.hint(buttons.replay, "Loop: replay after all particles finish, with a 0.5 s gap")
	ports.hint(buttons.soloAll, "Solo all: turn on every eye in this list. Right-click: clear Solo for all")
	actions.details = Action.bind(problem, scope, input, ports.context, ports.generation, function()
		return true
	end, function()
		expanded = not expanded
		detailsKey = nil
		render()
		return true
	end)
	-- Rows -------------------------------------------------------------------
	local function selectedMembers(): { any }
		local selected = {}
		if not next(picked) then
			return selected
		end
		local members: { any } = if ports.members then ports.members() else {}
		for _, emitter in members do
			if picked[emitter] then
				table.insert(selected, emitter)
			end
		end
		return selected
	end
	local function pick(index: number, shift: boolean): boolean
		local row = rows[index]
		if not row then
			return false
		end
		local first: number? = nil
		if shift and anchor then
			for i, value in rows do
				if value.emitter == anchor then
					first = i
					break
				end
			end
		end
		if first then
			for i = math.min(first, index), math.max(first, index) do
				picked[rows[i].emitter] = true
			end
		else
			picked[row.emitter] = not picked[row.emitter]
			anchor = row.emitter
		end
		render()
		return true
	end
	local function rowPress(index: number, event: InputObject): boolean
		local view = views[index]
		local row = rows[index]
		if
			not view
			or not row
			or not root.Visible
			or not Input.isButton(event, "Left")
			or input:isBlocked(event, view.frame)
			or not input:claimPress(event)
		then
			lastPress = nil
			return false
		end
		input:captureModifiers(event)
		input:blockPress(event)
		local previous = lastPress
		lastPress = nil
		local keys = input.modifiers
		local shift = keys.LeftShift == true or keys.RightShift == true
		if
			ports.openEmitter
			and not (shift or keys.LeftControl or keys.RightControl or keys.LeftAlt or keys.RightAlt)
		then
			local emitter = row.emitter
			local now, point, generation = os.clock(), input:position(view.frame), ports.generation()
			if
				previous
				and previous.emitter == emitter
				and previous.generation == generation
				and now - previous.at <= 0.35
				and (point - previous.point).Magnitude <= 7
			then
				-- The first click picked a preview layer. Undo only that transient
				-- pick so a double-click cannot narrow the group's playback scope.
				if previous.picked then
					picked[emitter] = true
				else
					picked[emitter] = nil
				end
				anchor = previous.anchor
				if not ports.openEmitter(emitter) then
					render()
				end
				return true
			end
			lastPress = {
				emitter = emitter,
				generation = generation,
				at = now,
				point = point,
				anchor = anchor,
				picked = picked[emitter],
			}
		end
		return pick(index, shift)
	end
	local function solo(index: number): boolean
		lastPress = nil
		local row = rows[index]
		if not row or not ports.solo then
			return false
		end
		local ok, failure = ports.solo(row.emitter, if picked[row.emitter] then selectedMembers() else nil)
		note = if ok then "" else failure
		render()
		return ok
	end
	local function toggleOpen(index: number): boolean
		lastPress = nil
		local row = rows[index]
		if not row then
			return false
		end
		if opened[row.emitter] then
			closeEditor(row.emitter)
		else
			local emitter = row.emitter
			opened[emitter] = GroupFields.new(list, input, emitter, ports.hint, queue, function()
				if ports.committed then
					ports.committed(emitter)
				end
			end)
			lastOpen = emitter
		end
		render()
		return true
	end
	local function chip(holder: Instance, name: string, icon: string, color: Color3): Chip
		local frame = Gui.frame(holder, {
			Name = name,
			Size = UDim2.fromOffset(0, 22),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = segBg,
		})
		Gui.corner(frame, 11)
		local layout = Instance.new("UIListLayout")
		layout.FillDirection, layout.VerticalAlignment =
			Enum.FillDirection.Horizontal, Enum.VerticalAlignment.Center
		layout.Padding, layout.SortOrder = UDim.new(0, 4), Enum.SortOrder.LayoutOrder
		layout.Parent = frame
		local pad = Instance.new("UIPadding")
		pad.PaddingLeft, pad.PaddingRight, pad.Parent = UDim.new(0, 6), UDim.new(0, 8), frame
		local mark = Icons.mount(frame, icon, color, 12)
		mark.LayoutOrder = 1
		local label = Gui.label(frame, {
			Name = "Value",
			Size = UDim2.fromOffset(0, 22),
			AutomaticSize = Enum.AutomaticSize.X,
			TextSize = 11,
			Font = Enum.Font.Code,
			LayoutOrder = 2,
		})
		return { frame = frame, label = label }
	end
	local function rawRow(index: number): RowView
		local frame = Gui.button(list, "", {
			Name = "Row" .. index,
			Size = UDim2.new(1, 0, 0, 34),
			BackgroundColor3 = rowHover,
			BackgroundTransparency = 1,
			AutoButtonColor = false,
		})
		Gui.corner(frame, 6)
		local selectionStroke = Gui.stroke(frame, Gui.tint("selectedStroke", Tokens.selStroke), 1)
		selectionStroke.Enabled = false
		local eye = Gui.button(frame, "", {
			Name = "Solo",
			Position = UDim2.fromOffset(4, 4),
			Size = UDim2.fromOffset(26, 26),
			BackgroundColor3 = Gui.tint("selection", Tokens.selFill),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			ZIndex = frame.ZIndex + 2,
		})
		local registry = Registry.of(eye)
		if registry then
			registry:exclude(eye, "Solo emitter", "EmitterTrack")
		end
		Gui.corner(eye, 6)
		local eyeStroke = Gui.stroke(eye, Gui.tint("selStroke", Tokens.selStroke, nil, true))
		eyeStroke.Enabled = false
		local eyeOn = Icons.mount(eye, "Eye", Gui.colors.muted, 16)
		local eyeOff = Icons.mount(eye, "EyeOff", Gui.colors.dim, 16)
		local name = Gui.label(frame, {
			Name = "EmitterName",
			Position = UDim2.fromOffset(34, 0),
			Size = UDim2.new(1, -64, 1, 0),
			TextSize = 12,
			TextTruncate = Enum.TextTruncate.AtEnd,
			RichText = false,
		})
		local namePad = Instance.new("UIPadding")
		namePad.PaddingLeft, namePad.PaddingRight, namePad.Parent = UDim.new(0, 6), UDim.new(0, 6), name
		local chips = Gui.frame(frame, {
			Name = "Chips",
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -26, 0.5, 0),
			Size = UDim2.fromOffset(0, 22),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundTransparency = 1,
		})
		local layout = Instance.new("UIListLayout")
		layout.FillDirection, layout.VerticalAlignment =
			Enum.FillDirection.Horizontal, Enum.VerticalAlignment.Center
		layout.HorizontalAlignment = Enum.HorizontalAlignment.Right
		layout.Padding, layout.SortOrder = UDim.new(0, 4), Enum.SortOrder.LayoutOrder
		layout.Parent = chips
		local roblox = Gui.frame(chips, {
			Name = "Roblox",
			Size = UDim2.fromOffset(0, 20),
			AutomaticSize = Enum.AutomaticSize.X,
			BackgroundColor3 = tagBg,
			LayoutOrder = 1,
		})
		Gui.corner(roblox, 10)
		local tagPad = Instance.new("UIPadding")
		tagPad.PaddingLeft, tagPad.PaddingRight, tagPad.Parent = UDim.new(0, 8), UDim.new(0, 8), roblox
		Gui.label(roblox, {
			Name = "Text",
			Text = "Roblox",
			Size = UDim2.fromOffset(0, 20),
			AutomaticSize = Enum.AutomaticSize.X,
			TextSize = 10,
			Font = Enum.Font.GothamBold,
			TextColor3 = Gui.colors.groupCaption,
		})
		local stream = chip(chips, "Stream", "ModeStream", Gui.colors.accent)
		stream.frame.LayoutOrder = 2
		local burst = chip(chips, "Burst", "ModeBurst", Gui.colors.curve)
		burst.frame.LayoutOrder = 3
		local arrow = Gui.frame(frame, {
			Name = "Chevron",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.new(1, -12, 0.5, 0),
			Size = UDim2.fromOffset(14, 14),
			BackgroundTransparency = 1,
		})
		local right = Icons.mount(arrow, "ChevronRight", Gui.colors.dim, 14)
		local down = Icons.mount(arrow, "ChevronDown", Gui.colors.muted, 14)
		return {
			frame = frame,
			eye = eye,
			eyeStroke = eyeStroke,
			selectionStroke = selectionStroke,
			eyeOn = eyeOn,
			eyeOff = eyeOff,
			name = name,
			chips = chips,
			roblox = roblox,
			stream = stream,
			burst = burst,
			right = right,
			down = down,
		}
	end

	local rowPrototype: TextButton? = nil
	scope:addCleanup(function()
		if rowPrototype then
			rowPrototype:Destroy()
			rowPrototype = nil
		end
	end)
	local function rowChild(container: Instance, name: string): any
		return assert(container:FindFirstChild(name), "Missing group row template component: " .. name)
	end
	local function makeRow(index: number, owner: Scope.Scope): RowView
		local view: RowView
		local cloned = rowPrototype ~= nil
		if rowPrototype then
			local frame = rowPrototype:Clone()
			frame.Name = "Row" .. index
			frame.Parent = list
			local eye, chips = rowChild(frame, "Solo"), rowChild(frame, "Chips")
			local arrow = rowChild(frame, "Chevron")
			view = {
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
		else
			view = rawRow(index)
			-- Capture the exact constructor tree before row callbacks/help/data.
			rowPrototype = view.frame:Clone()
		end
		local frame, eye, chips, name = view.frame, view.eye, view.chips, view.name
		local roblox = view.roblox
		-- Clone carries displayed colours, so restore the same authored bases
		-- and explicit roles before the normal registry reconciles this row.
		if cloned then
			frame.TextColor3, eye.TextColor3, name.TextColor3 =
				Gui.colors.text, Gui.colors.text, Gui.colors.text
			local robloxText = view.roblox:FindFirstChild("Text") :: TextLabel
			robloxText.TextColor3 = Gui.colors.groupCaption
			view.stream.label.TextColor3, view.burst.label.TextColor3 = Gui.colors.text, Gui.colors.text
			Gui.paint(frame, "BackgroundColor3", rowHover)
			Gui.paint(view.selectionStroke, "Color", Gui.tint("selectedStroke", Tokens.selStroke))
			Gui.paint(eye, "BackgroundColor3", Gui.tint("selection", Tokens.selFill))
			Gui.paint(view.eyeStroke, "Color", Gui.tint("selStroke", Tokens.selStroke, nil, true))
			Gui.paint(view.roblox, "BackgroundColor3", tagBg)
			Gui.paint(view.stream.frame, "BackgroundColor3", segBg)
			Gui.paint(view.burst.frame, "BackgroundColor3", segBg)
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
			local choice = primaryChoice
			if not choice then
				local fresh = Gui.button(list, "", {
					Name = "UseAsPrimary",
					Size = UDim2.fromOffset(20, 24),
					BackgroundTransparency = 1,
					ZIndex = 7,
				})
				choice, primaryChoice = fresh, fresh
				Icons.mount(fresh, "PrimaryStar", Gui.colors.muted, 16)
				ports.hint(fresh, "Use as primary", scope)
				local registry = Registry.of(fresh)
				if registry then
					registry:exclude(fresh, "Use as primary", "Helper")
				end
				scope:track(fresh.Activated:Connect(function()
					if choiceTarget and ports.usePrimary then
						ports.usePrimary(choiceTarget)
					end
				end))
				scope:track(fresh.MouseLeave:Connect(function()
					if choiceFrame and not input:inside(choiceFrame) then
						fresh.Visible = false
						choiceTarget, choiceFrame = nil, nil
					end
				end))
			end
			choiceTarget, choiceFrame = row.emitter, frame
			local placed = assert(choice, "Missing primary choice control")
			placed.Position = UDim2.fromOffset(31, frame.Position.Y.Offset + 5)
			placed.Visible = true
		end))
		owner:track(frame.MouseLeave:Connect(function()
			local row = rows[index]
			if row and choiceTarget == row.emitter and primaryChoice and not input:inside(primaryChoice) then
				primaryChoice.Visible = false
				choiceTarget, choiceFrame = nil, nil
			end
			frame.BackgroundTransparency = if row
					and (opened[row.emitter] ~= nil or picked[row.emitter])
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
				return solo(index)
			end
		)
		ports.hint(eye, eyeHint, owner)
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
		owner:track(frame.InputBegan:Connect(function(event)
			rowPress(index, event)
		end))
		ports.hint(
			roblox,
			"Plain Roblox emitter: it emits by itself from Rate. Emit all does not control it.",
			owner
		)
		return view
	end
	local function prepareRows(memberCount: number): (() -> ())?
		if #views > 0 or #rows > 0 or preparedRows then
			return nil
		end
		local state = { scope = Scope.new(), views = {} :: { RowView }, dispose = function() end }
		preparedRows = state
		for index = 1, math.min(memberCount, Card.maxRows) do
			local view = makeRow(index, state.scope)
			view.frame.Visible = false
			table.insert(state.views, view)
		end
		state.dispose = function()
			if preparedRows ~= state then
				return
			end
			preparedRows = nil
			state.scope:destroy()
			for index, view in state.views do
				view.frame:Destroy()
				actions["row" .. index], actions["eye" .. index] = nil, nil
			end
		end
		return state.dispose
	end
	local function readRows()
		local members: { any } = if ports.members then ports.members() else {}
		local ids = {}
		for i, e in members do
			if i > Card.maxRows then
				break
			end
			ids[i] = e:GetDebugId()
		end
		overflow = math.max(0, #members - Card.maxRows)
		local joined = table.concat(ids, "|")
		if joined ~= memberKey then
			lastPress = nil
			memberKey = joined
			if anchor or next(picked) then
				local present = {}
				for _, emitter in members do
					present[emitter] = true
				end
				for emitter in picked do
					if not present[emitter] then
						picked[emitter] = nil
					end
				end
				if anchor and not present[anchor] then
					anchor = nil
				end
			end
			rowScope:destroy()
			if preparedRows and #preparedRows.views ~= math.min(#members, Card.maxRows) then
				preparedRows.dispose()
			end
			if preparedRows then
				rowScope, views = preparedRows.scope, preparedRows.views
				preparedRows = nil
			else
				rowScope = Scope.new()
				for _, view in views do
					view.frame:Destroy()
				end
				table.clear(views)
				for action in actions do
					if string.match(action, "^row%d") or string.match(action, "^eye%d") then
						actions[action] = nil
					end
				end
			end
			for i, e in members do
				if i > Card.maxRows then
					break
				end
				rowScope:track(e.AttributeChanged:Connect(function(attribute)
					if
						Schema.isRuntimeKey(attribute)
						or attribute == "EmitCount"
						or attribute == "EmitDelay"
					then
						dirty = true
						queue()
					end
				end))
				rowScope:track(e:GetPropertyChangedSignal("Rate"):Connect(function()
					dirty = true
					queue()
				end))
				rowScope:track(e:GetPropertyChangedSignal("Name"):Connect(function()
					dirty = true
					queue()
				end))
			end
			dirty = true
		end
		if not dirty then
			return
		end
		dirty = false
		table.clear(rows)
		local seen: { [string]: number } = {}
		for i, e in members do
			if i > Card.maxRows then
				break
			end
			seen[e.Name] = (seen[e.Name] or 0) + 1
			table.insert(rows, {
				emitter = e,
				config = Amount.read(e),
				name = e.Name,
				controlled = Amount.controlled(e),
			})
		end
		local index: { [string]: number } = {}
		for _, row in rows do
			if (seen[row.name] or 0) > 1 then
				index[row.name] = (index[row.name] or 0) + 1
				local path = if ports.parentLabel then ports.parentLabel(row.emitter) else nil
				if path then
					row.parentLabel = path
				else
					row.name ..= "  #" .. index[row.name]
				end
			end
		end
		local present = {}
		for _, row in rows do
			present[row.emitter] = true
		end
		for emitter in opened do
			if not present[emitter] then
				closeEditor(emitter)
			end
		end
	end
	local function renderEditors(): number
		local height = 0
		for _, row in rows do
			local owner = opened[row.emitter]
			if owner then
				local h = owner.render()
				height += h + 6
				owner.height = h
				if not lastOpen then
					lastOpen = row.emitter
				end
			end
		end
		local active = opened[lastOpen]
		if listApi then
			listApi.editor = if active then active.frame else nil
			listApi.binding = if active then active.binding else nil
		end
		return height
	end
	local function paintRow(view: RowView, row: RowData)
		local parentLabel = row.parentLabel
		view.name.RichText = parentLabel ~= nil
		local name = if parentLabel
			then Help.escape(row.name) .. ' <font color="#' .. Gui.colors.muted:ToHex() .. '">· ' .. Help.escape(
				parentLabel
			) .. "</font>"
			else row.name
		if view.name.Text ~= name then
			view.name.Text = name
		end
		local primary = ports.primary and ports.primary(row.emitter)
		local reserveStar = primary or (ports.primarySpacing and ports.primarySpacing())
		local inset = if reserveStar then 50 else 34
		local previous = view.name.Position.X.Offset
		if previous ~= inset then
			-- Keep the measured chips boundary without reading AbsoluteSize
			-- again for every row as the Selection card becomes visible.
			view.name.Size = UDim2.new(1, view.name.Size.X.Offset + previous - inset, 1, 0)
			view.name.Position = UDim2.fromOffset(inset, 0)
		end
		local mark = view.primaryMark
		if primary and not mark then
			local fresh = Icons.mount(view.frame, "PrimaryStar", Gui.colors.accent, 16)
			fresh.Position = UDim2.fromOffset(41, 17)
			view.primaryMark, mark = fresh, fresh
		end
		if mark then
			mark.Visible = primary == true
		end
		if primary and primaryChoice and choiceTarget == row.emitter then
			primaryChoice.Visible = false
		end
		local state = if ports.soloState then ports.soloState(row.emitter) else "normal"
		local soloed, hidden = state == "solo", state == "hidden"
		view.eye.Active = state ~= "outside" and state ~= "blocked"
		view.eye.BackgroundTransparency = if soloed then 0 else 1
		view.eyeStroke.Enabled = soloed
		view.eyeOn.Visible, view.eyeOff.Visible = not hidden, hidden
		Icons.color(
			view.eyeOn,
			if ports.light and ports.light()
				then (if soloed then Light.text else Light.secondary)
				else (if soloed
					then Gui.colors.accent
					else if view.eye.Active then Gui.colors.muted else Gui.colors.dim)
		)
		view.eye:SetAttribute("SoloState", state)
		view.eye:SetAttribute(
			"Hint",
			if state == "outside"
				then "Solo works only for emitters in Workspace."
				elseif state == "blocked" then "Solo belongs to another Studio user."
				else eyeHint
		)
		view.name.TextTransparency = if hidden then 0.6 else 0
		local streamText, burstText, burstHint, streamHint = nil, nil, nil, nil
		if row.config then
			streamText, burstText, burstHint, streamHint = Amount.chips(row.config)
		end
		view.roblox.Visible = not row.controlled
		view.stream.frame.Visible = streamText ~= nil
		if streamText and view.stream.label.Text ~= streamText then
			view.stream.label.Text = streamText
		end
		view.stream.frame:SetAttribute("Hint", streamHint or "")
		view.burst.frame.Visible = burstText ~= nil
		if burstText and view.burst.label.Text ~= burstText then
			view.burst.label.Text = burstText
		end
		view.burst.frame:SetAttribute("Hint", burstHint or "")
		for _, label in { view.stream.label, view.burst.label } do
			label.TextTransparency = if hidden then 0.6 else 0
		end
		local selected = picked[row.emitter] == true
		view.selectionStroke.Enabled = selected
		view.frame:SetAttribute("PFXGroupSelected", selected)
		Gui.paint(
			view.frame,
			"BackgroundColor3",
			if selected then Gui.tint("selection", Tokens.selFill) else rowHover
		)
		local isOpen = opened[row.emitter] ~= nil
		view.right.Visible, view.down.Visible = not isOpen, isOpen
		if isOpen or selected then
			view.frame.BackgroundTransparency = 0
		end
	end
	local function renderList(area: { x: number, y: number, w: number, h: number }?)
		list.Visible = area ~= nil and #rows > 0
		if not area or #rows == 0 then
			return
		end
		list.Position, list.Size = UDim2.fromOffset(area.x, area.y), UDim2.fromOffset(area.w, area.h)
		while #views < #rows do
			table.insert(views, makeRow(#views + 1, rowScope))
		end
		while #views > #rows do
			local view = table.remove(views) :: RowView
			view.frame:Destroy()
		end
		local y = 0
		for i, row in rows do
			local view = views[i]
			view.frame.Position = UDim2.fromOffset(0, y)
			view.frame.Visible = true
			paintRow(view, row)
			y += Card.rowPitch
			if opened[row.emitter] ~= nil then
				local owner = opened[row.emitter]
				owner.frame.Position, owner.frame.Size =
					UDim2.fromOffset(32, y), UDim2.new(1, -32, 0, owner.height)
				y += owner.height + 6
			elseif
				not picked[row.emitter]
				and view.frame.BackgroundTransparency == 0
				and not view.frame.GuiState.Name:find("Hover")
			then
				view.frame.BackgroundTransparency = 1
			end
		end
		more.Visible = overflow > 0
		if overflow > 0 then
			more.Text = "+" .. overflow .. " more in Explorer selection"
			more.Position, more.Size = UDim2.fromOffset(8, y), UDim2.new(1, -16, 0, 18)
		end
	end
	render = function()
		if not root.Visible or scope.destroyed or rendering then
			return
		end
		rendering = true
		local state = ports.state()
		readRows()
		local bounds = PanelScale.logicalSize(root)
		local skipped = {}
		for _, entry in state.skipped do
			if
				string.sub(entry.reason, 1, #nativeReason) ~= nativeReason
				and entry.reason ~= "Excluded by Solo."
				and entry.reason ~= "All emission tracks are muted or empty."
			then
				table.insert(skipped, entry)
			end
		end
		local showProblem = #skipped > 0
		local detailsHeight = if expanded and showProblem then #skipped * 34 else 0
		local text = if note ~= "" then note else state.message
		local showMessage = text ~= ""
		local editorH = renderEditors()
		local listHeight = if #rows > 0
			then #rows * Card.rowPitch + editorH + (if overflow > 0 then 20 else 0)
			else 0
		local layout = Layout.calculate(
			bounds.X,
			bounds.Y,
			state.timer,
			showProblem,
			detailsHeight + (if showMessage then 20 else 0),
			listHeight,
			if state.playing then Playing.width else 0
		)
		viewport.Visible = layout.usable
		if not layout.usable then
			rendering = false
			return
		end
		local overlay = math.max(0, (root:GetAttribute("BottomOverlayHeight") :: number?) or 0)
		local visibleHeight = math.min(layout.h, math.max(0, bounds.Y - overlay))
		local y = math.min(layout.y, math.max(0, bounds.Y - overlay - visibleHeight))
		viewport.Position, viewport.Size =
			UDim2.fromOffset(layout.x, y), UDim2.fromOffset(layout.w, visibleHeight)
		viewport.CanvasSize = UDim2.fromOffset(0, layout.canvas)
		title.Text = state.title
		title:SetAttribute("Hint", state.title)
		-- A narrow card (200% in a small panel) splits the row so the count never
		-- overlaps the title; at normal widths the original 90 px column remains.
		local countWidth = math.min(90, math.max(0, math.floor(layout.inner * 0.45)))
		title.Position, title.Size =
			UDim2.fromOffset(layout.pad, layout.pad),
			UDim2.fromOffset(math.max(0, layout.inner - countWidth - 6), 20)
		count.Position, count.Size =
			UDim2.fromOffset(layout.pad + math.max(0, layout.inner - countWidth), layout.pad + 2),
			UDim2.fromOffset(countWidth, 16)
		count.Text = if state.preparing
			then "Preparing selection..."
			else tostring(state.count) .. " emitters"
		for id, button in buttons do
			local r = layout.controls[id]
			if id == "emit" then
				emitFeedback.layout(UDim2.fromOffset(r.x, r.y), UDim2.fromOffset(r.w, r.h))
			else
				button.Position, button.Size = UDim2.fromOffset(r.x, r.y), UDim2.fromOffset(r.w, r.h)
			end
		end
		playing.Visible = state.playing == true
		if playing.Visible then
			local r = layout.controls.playing
			playing.Position, playing.Size = UDim2.fromOffset(r.x, r.y), UDim2.fromOffset(r.w, r.h)
		end
		Feedback.enabled(buttons.emit, not state.preparing and state.previewable > 0)
		buttons.emit:SetAttribute(
			"Hint",
			if state.preparing
				then "Preparing selection..."
				else if state.previewable == 0
					then "Plain Roblox emitter: it emits by itself from Rate. Emit all does not control it."
					else "Emit the highlighted emitters, or the whole Explorer selection when none are highlighted"
		)
		Help.apply(buttons.emit, Help.fromText(buttons.emit:GetAttribute("Hint") :: string, "Emit all"))
		Feedback.enabled(buttons.stop, state.stoppable)
		Feedback.enabled(buttons.replay, state.stoppable or (not state.preparing and state.previewable > 0))
		Gui.paint(
			buttons.stop,
			"BackgroundColor3",
			if state.stoppable then stopLive else Gui.tint("segFill", Tokens.segFill)
		)
		Icons.color(stopIcon, if state.stoppable then Gui.colors.text else Gui.colors.dim)
		local soloOn, hasEligible = soloAllState()
		Feedback.enabled(buttons.soloAll, hasEligible)
		buttons.soloAll:SetAttribute(
			"Hint",
			if not hasEligible
				then "Solo works only for emitters in Workspace."
				elseif soloOn then "Turn off every eye in this list. Right-click: clear Solo for all"
				else "Solo all: turn on every eye in this list. Right-click: clear Solo for all"
		)
		local function paintToggle(button: TextButton, stroke: UIStroke, icon: Frame, on: boolean)
			Gui.paint(
				button,
				"BackgroundColor3",
				if on then Gui.tint("selection", Tokens.selFill) else Gui.tint("segFill", Tokens.segFill)
			)
			stroke.Enabled = on
			Icons.color(
				icon,
				if ports.light and ports.light()
					then (if on then Light.text else Light.secondary)
					else (if on then Gui.colors.accent else Gui.colors.muted)
			)
		end
		paintToggle(buttons.replay, loopStroke, loopIcon, state.replay)
		paintToggle(buttons.soloAll, soloAllStroke, soloAllIcon, soloOn)
		timer.Visible = state.timer
		if layout.timerInline then
			timer.Position, timer.Size =
				UDim2.fromOffset(layout.pad + layout.inner - 80, layout.timerY), UDim2.fromOffset(80, 14)
			timer.TextXAlignment = Enum.TextXAlignment.Right
		else
			timer.Position, timer.Size =
				UDim2.fromOffset(layout.pad, layout.timerY), UDim2.fromOffset(layout.inner, 14)
			timer.TextXAlignment = Enum.TextXAlignment.Left
		end
		if state.timer then
			local stamp = math.floor(state.elapsed * 100)
			if stamp ~= timerStamp then
				timerStamp = stamp
				timer.Text = string.format("%.2f s", state.elapsed)
			end
		else
			timerStamp = nil
		end
		renderList(layout.mixer)
		problem.Visible = showProblem
		problem.Position, problem.Size =
			UDim2.fromOffset(layout.pad, layout.problemY), UDim2.fromOffset(layout.inner, 20)
		problem.Text = "Could not preview "
			.. tostring(#skipped)
			.. "  |  "
			.. (if expanded then "Hide details" else "Details")
		message.Visible = showMessage
		if message.Text ~= text then
			message.Text = text
		end
		message.Position, message.Size =
			UDim2.fromOffset(layout.pad, layout.detailsY), UDim2.fromOffset(layout.inner, 16)
		rebuild(if expanded then skipped else {})
		for i, row in detailRows do
			row.Position, row.Size =
				UDim2.fromOffset(layout.pad, layout.detailsY + (if showMessage then 20 else 0) + (i - 1) * 34),
				UDim2.fromOffset(layout.inner, 32)
		end
		rendering = false
	end
	ports.hint(title, "")
	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(render))
	local visible = root.Visible
	local function updateVisibility(nextVisible: boolean, keepPicks: boolean?)
		visible = nextVisible
		if not nextVisible then
			lastPress = nil
			closeEditors()
			if primaryChoice then
				primaryChoice.Visible = false
			end
			choiceTarget = nil
			if not keepPicks then
				table.clear(picked)
				anchor = nil
			end
		end
		root.Visible = nextVisible
		if nextVisible then
			render()
		end
	end
	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(function()
		-- App writes render once after its synchronous state is ready.
		-- An independent property change still updates the card owner.
		if root.Visible ~= visible then
			updateVisibility(root.Visible)
		end
	end))
	listApi = {
		frame = list,
		rows = function(): { RowData }
			return rows
		end,
		views = function(): { RowView }
			return views
		end,
		editors = function(emitter: any?)
			local owner = opened[emitter or lastOpen]
			return if owner then owner.editors() else {}
		end,
		owner = function(emitter: any)
			return opened[emitter]
		end,
		open = toggleOpen,
		opened = function(): any
			return lastOpen
		end,
		solo = solo,
		press = rowPress,
		selection = selectedMembers,
		usePrimary = ports.usePrimary,
		clearSelection = function()
			lastPress = nil
			if next(picked) == nil then
				return
			end
			table.clear(picked)
			anchor = nil
			render()
		end,
	}
	return {
		root = root,
		setVisible = updateVisibility,
		card = viewport,
		title = title,
		count = count,
		buttons = buttons,
		actions = actions,
		timer = timer,
		problem = problem,
		activity = function(event: InputObject, preserve: boolean?)
			if not root.Visible or input:modalBlocked() then
				return
			end
			if
				(event.UserInputType == Enum.UserInputType.Keyboard and event.KeyCode == Enum.KeyCode.Escape)
				or (Input.isPress(event.UserInputType) and not preserve and not input:inside(viewport))
			then
				listApi.clearSelection()
			end
		end,
		render = render,
		prepareRows = prepareRows,
		details = function()
			return detailRows
		end,
		list = listApi,
	}
end
return Card
