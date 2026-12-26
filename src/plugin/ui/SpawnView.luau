--!strict
local PanelScale = require(script.Parent.PanelScale)
local RunService = game:GetService("RunService")
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local GameScriptNeed = require(script.Parent.Parent.studio.GameScriptNeed)
local Context = require(script.Parent.EmitterContext)
local Action = require(script.Parent.ActionLease)
local Header = require(script.Parent.EmitterHeader)
local Panel = require(script.Parent.InGamePanel)
local GameScriptRow = require(script.Parent.GameScriptRow)
local Cards = require(script.Parent.EmitterCards)
local Stack = require(script.Parent.EmitterStack)
local RowFlow = require(script.Parent.RowFlow)
local ScrollFieldClip = require(script.Parent.ScrollFieldClip)
local Footer = require(script.Parent.EmitterFooter)
local EmptyField = require(script.Parent.EmptyField)
local Strip = require(script.Parent.TimelineStrip)
local T = require(script.Parent.DesignTokens).colors
local Schema = require(script.Parent.Parent.Runtime.Schema)
local View = {}
export type Options = {
	requestRender: (() -> ())?,
	inGameGeometry: Panel.Geometry?,
	light: (() -> boolean)?,
	hint: (TextButton, string, Scope.Scope?) -> (),
	play: (boolean) -> (),
	stop: (boolean) -> (),
	live: () -> boolean,
	setLive: (boolean) -> (),
	placeCopy: () -> (),
	runtime: () -> (string, string),
	grouped: (() -> boolean)?,
	groupAutoPlayDiffers: (() -> boolean)?,
	install: () -> (),
	code: () -> string,
	import: (() -> ())?,
	importHint: (() -> string?)?,
	settings: (() -> boolean)?,
	runtimeState: (() -> string)?,
	autoAdded: (() -> boolean)?,
	-- Selects the object that blocks the PFX game script (Conflict state).
	revealConflict: (() -> ())?,
	review: (() -> (boolean, string, string))?,
	replaying: (() -> boolean)?,
	toggleReplay: (() -> ())?,
	layout: () -> string,
	timeline: () -> boolean,
	timer: (() -> (boolean, number, string, boolean))?,
	emitting: (() -> boolean)?,
	playing: (() -> boolean)?,
	canStop: (() -> boolean)?,
	-- Answers for a plain stream and for a whole group. A plain stream that
	-- Roblox emits returns false without a reason.
	canPreview: (() -> (boolean, string?))?,
}
function View.new(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	binding: Binding.Binding,
	options: Options
)
	local root = Gui.frame(parent, {
		Name = "EmitterEditor",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		Visible = false,
		ClipsDescendants = true,
	})
	local scroll = Gui.scroller(root, {
		Name = "Content",
		ClipsDescendants = true,
		Size = UDim2.fromScale(1, 1),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		CanvasSize = UDim2.new(),
		AutomaticCanvasSize = Enum.AutomaticSize.None,
	})
	local clipFields = ScrollFieldClip.new(scroll, scope)
	local body = Gui.frame(scroll, {
		Name = "Body",
		Position = UDim2.fromOffset(12, 8),
		Size = UDim2.new(1, -24, 0, 0),
		BackgroundTransparency = 1,
	})
	RowFlow.attach(body, 6)
	local tail = Instance.new("UIPadding")
	tail.PaddingBottom, tail.Parent = UDim.new(0, 6), body
	local function syncCanvas()
		local overlay = math.max(0, (root:GetAttribute("BottomOverlayHeight") :: number?) or 0)
		scroll.CanvasSize =
			UDim2.fromOffset(0, PanelScale.logicalSize(body).Y + body.Position.Y.Offset + overlay)
	end
	scope:track(body:GetPropertyChangedSignal("AbsoluteSize"):Connect(syncCanvas))
	scope:track(root:GetAttributeChangedSignal("BottomOverlayHeight"):Connect(syncCanvas))
	local small = Gui.label(root, {
		Name = "SmallWindow",
		Text = "Enlarge the panel",
		Size = UDim2.fromScale(1, 1),
		TextXAlignment = Enum.TextXAlignment.Center,
		Visible = false,
	})
	local empty = EmptyField.new(scroll, { variant = "Emitter" })
	local wasEmpty = false
	local layout: any = nil
	local layouts: { [string]: { scope: Scope.Scope, view: any } } = {}
	local currentLayout = ""
	local generation = 0
	local observedEpoch = binding.epoch
	local renderCount = 0
	local rendering = false
	local render: () -> ()
	local footer: any = nil
	local popup: any = nil
	local header: any = nil
	local controls: { [string]: any } = {}
	local fields: { any } = {}
	local function overlayChanged()
		generation += 1
		if header and popup then
			header.paintGameCode(popup.frame.Visible)
		end
	end
	local function context()
		return Context.read(binding, "emitter")
	end
	local function settle(): boolean
		if input.wheel then
			input.wheel.finish(false)
		end
		if layout and not layout.settle() then
			return false
		end
		if footer and not footer.settle() then
			return false
		end
		input:finish(false)
		return binding:finish(false)
	end
	local function changed()
		if options.requestRender then
			options.requestRender()
		elseif render then
			render()
		end
	end
	local function closePopovers()
		if popup then
			popup.close()
		end
	end
	local function grouped(): boolean
		return options.grouped ~= nil and options.grouped()
	end
	local function oneTarget(): boolean
		if grouped() then
			binding.message = "Select one emitter"
			changed()
			return false
		end
		return true
	end
	local function openGameCode(): boolean
		if not oneTarget() or not binding.target or not root.Visible then
			return false
		end
		if not popup.frame.Visible then
			popup.open(false)
		end
		return popup.frame.Visible
	end
	local function preview(): (boolean, string?)
		if options.canPreview then
			return options.canPreview()
		end
		return false, nil
	end
	local function canPlay(): boolean
		local e, config = binding.target, binding.config
		if options.canPreview and (grouped() or (e and not binding.controlled)) then
			return (preview())
		end
		return e ~= nil
			and e:IsDescendantOf(workspace)
			and (binding.controlled or grouped())
			and not binding.readOnly
			and config ~= nil
			and (config.stream ~= nil or #config.bursts > 0)
	end
	local function play(group: boolean)
		if not settle() then
			return
		end
		if canPlay() then
			options.play(group)
		else
			binding.message = if binding.target and not binding.target:IsDescendantOf(workspace)
				then "Place a copy in Workspace to preview this effect."
				else if not binding.controlled
					then select(2, preview()) or "This stream uses Roblox Enabled and Rate."
					else "Add a stream or a burst first"
			binding:emit()
		end
		changed()
	end
	header = Header.new(
		root,
		scope,
		input,
		context,
		function()
			return generation
		end,
		settle,
		{
			emit = function()
				play(false)
			end,
			group = function()
				play(true)
			end,
			stop = function()
				options.stop(false)
				changed()
			end,
			replay = function()
				if options.toggleReplay then
					options.toggleReplay()
				else
					options.setLive(not options.live())
				end
				changed()
			end,
			settings = function()
				if options.settings then
					options.settings()
				end
			end,
			gameCode = function()
				if popup.frame.Visible then
					popup.close()
				else
					openGameCode()
				end
			end,
		},
		options.hint
	)
	header.root.Position = UDim2.fromOffset(12, 8)
	header.root.Size = UDim2.new(1, -24, 0, 54)
	local gameRow = GameScriptRow.new(body)
	local gameActions = {}
	local function bindGame(name: string, button: TextButton, run: () -> ())
		gameActions[name] = Action.bind(
			button,
			scope,
			input,
			context,
			function()
				return generation
			end,
			settle,
			function()
				run()
				changed()
				return true
			end
		)
		require(script.Parent.Parent.editor.CommandRegistry).control(
			button,
			scope,
			"Emitter.Game." .. name,
			button.Text,
			"Emitter",
			nil,
			gameActions[name].invoke
		)
	end
	bindGame("add", gameRow.add, function()
		if not oneTarget() then
			return
		end
		local state = if options.runtimeState then options.runtimeState() else "Missing"
		if state == "Conflict" and options.revealConflict then
			options.revealConflict()
		elseif state == "Modified" then
			popup.open(true)
		else
			options.install()
		end
	end)
	options.hint(
		gameRow.add,
		"Adds the PFX game script once for this place: a ModuleScript in ReplicatedStorage and a LocalScript in StarterPlayerScripts."
	)
	popup = Panel.new(
		root,
		scope,
		input,
		context,
		function()
			return generation
		end,
		overlayChanged,
		settle,
		function()
			local _, install = options.runtime()
			local runtime = if options.runtimeState then options.runtimeState() else "Missing"
			local review, diff, message = false, "", binding.message
			if options.review then
				review, diff, message = options.review()
			end
			local _, portableCount, portableDuration = GameScriptNeed.read(binding.target)
			return {
				light = options.light ~= nil and options.light(),
				code = options.code(),
				codeTarget = binding.target,
				diff = diff,
				message = message,
				runtime = runtime,
				install = install,
				portable = portableCount ~= nil or portableDuration ~= nil,
				autoPlay = binding.autoPlay,
				controlled = binding.controlled,
				readOnly = binding.readOnly or RunService:IsRunning(),
				review = review,
			}
		end,
		{
			install = options.install,
			autoPlay = function(value)
				binding:setAutoPlay(value)
				changed()
			end,
			plain = function()
				local ok = oneTarget() and binding:backToPlain()
				changed()
				return ok
			end,
			reveal = options.revealConflict,
		},
		header.buttons.gameCode,
		options.hint,
		options.inGameGeometry
	)
	local timeline = Strip.new(body, scope, binding, options.hint, input)
	local function rowHeight(): number
		return math.round(30 * 1.25)
	end
	footer = Footer.new(body, scope, input, binding, changed, settle, rowHeight)
	local status = Gui.label(body, {
		Name = "Status",
		Text = "",
		Size = UDim2.new(1, 0, 0, 28),
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
	})
	local function banner(name: string, text: string, caption: string, run: () -> ())
		local frame = Gui.frame(body, {
			Name = name,
			Size = UDim2.new(1, 0, 0, 28),
			BackgroundColor3 = Gui.tint("insetField", T.insetField),
		})
		Gui.corner(frame, 5)
		local label = Gui.label(frame, {
			Name = "Copy",
			Text = text,
			Position = UDim2.fromOffset(8, 0),
			Size = UDim2.new(1, -94, 1, 0),
			TextSize = 10,
		})
		local button = Gui.button(frame, caption, {
			Name = "Action",
			Position = UDim2.new(1, -82, 0, 2),
			Size = UDim2.fromOffset(78, 24),
			TextSize = 10,
		})
		local action = Action.bind(button, scope, input, context, function()
			return generation
		end, function()
			return settle()
		end, function()
			run()
			changed()
			return true
		end)
		return { root = frame, label = label, button = button, action = action }
	end
	local outside =
		banner("OutsideWorkspace", "Place a copy in Workspace to preview", "Place copy", options.placeCopy)
	local import = banner("Import", "Emit attributes found", "Import", function()
		if options.import then
			options.import()
		end
	end)
	local rateWarning = banner("NativeRate", "", "Adopt rate", function()
		binding:adoptNativeRate()
	end)
	local recovery = Gui.frame(body, {
		Name = "SpawnRecovery",
		BackgroundColor3 = Gui.tint("insetField", T.insetField),
		Visible = false,
	})
	Gui.corner(recovery, 5)
	local title = Gui.label(recovery, {
		Name = "Title",
		Text = "Spawn settings were edited outside PFX",
		Position = UDim2.fromOffset(8, 4),
		Size = UDim2.new(1, -16, 0, 20),
		TextSize = 13,
		TextWrapped = true,
	})
	local details = Gui.label(recovery, {
		Name = "Details",
		Text = "",
		TextWrapped = true,
		TextTruncate = Enum.TextTruncate.None,
		TextSize = 11,
	})
	local repair =
		Gui.button(recovery, "", { Name = "Repair", Size = UDim2.new(1, -96, 0, 24), TextSize = 11 })
	local reset = Gui.button(
		recovery,
		"Start over",
		{ Name = "StartOver", Size = UDim2.fromOffset(76, 24), TextSize = 11 }
	)
	for button, handler in
		{
			[repair] = function()
				return oneTarget() and binding:repair()
			end,
			[reset] = function()
				return oneTarget() and binding:startOver()
			end,
		}
	do
		Action.bind(button, scope, input, context, function()
			return generation
		end, settle, handler)
	end
	local function recoveryHeight(): number
		local proposal = binding.recovery
		if not proposal then
			return 0
		end
		local text = game:GetService("TextService")
		local bounds = Vector2.new(math.max(1, PanelScale.logicalSize(body).X - 16), 10000)
		local titleHeight =
			math.max(20, text:GetTextSize(title.Text, title.TextSize, title.Font, bounds).Y + 2)
		title.Size = UDim2.new(1, -16, 0, titleHeight)
		details.Text = proposal.details
		local h = text:GetTextSize(details.Text, details.TextSize, details.Font, bounds).Y + 6
		details.Position, details.Size = UDim2.fromOffset(8, titleHeight + 6), UDim2.new(1, -16, 0, h)
		local y = titleHeight + h + 10
		repair.Text = "Repair → " .. proposal.outcome
		local stacked = bounds.X < 164
		repair.Position = UDim2.fromOffset(8, y)
		reset.Position = if stacked then UDim2.fromOffset(8, y + 28) else UDim2.new(1, -84, 0, y)
		repair.Size = UDim2.new(1, if stacked then -16 else -96, 0, 24)
		reset.Size = if stacked then UDim2.new(1, -16, 0, 24) else UDim2.fromOffset(76, 24)
		local height = y + (if stacked then 58 else 30)
		recovery.Size = UDim2.new(1, 0, 0, height)
		return height
	end
	local function paintTimer()
		local show, elapsed, state, running = false, 0, "Before", false
		if options.timer then
			show, elapsed, state, running = options.timer()
		end
		header.setTimer(show, elapsed, state)
		timeline.paint(elapsed, running)
	end
	local function mountLayout(): boolean
		local kind = if options.layout() == "Stack" then "Stack" else "Cards"
		if currentLayout == kind then
			return true
		end
		if layout and not settle() then
			return false
		end
		if layout then
			layout.cancel()
			layout.root:SetAttribute(
				"PFXActionRevision",
				(layout.root:GetAttribute("PFXActionRevision") :: number) + 1
			)
			layout.root.Visible = false
		end
		local cached = layouts[kind]
		if not cached then
			local layoutScope = Scope.new()
			local function hint(button: TextButton, text: string)
				options.hint(button, text, layoutScope)
			end
			local layoutOptions = { hint = hint, changed = changed, rowHeight = rowHeight }
			local mounted = if kind == "Stack"
				then Stack.new(body, layoutScope, input, binding, layoutOptions)
				else Cards.new(body, layoutScope, input, binding, layoutOptions)
			layoutScope:own(mounted.root)
			cached = { scope = layoutScope, view = mounted }
			layouts[kind] = cached
		end
		layout, currentLayout = cached.view, kind
		layout.root:SetAttribute(
			"PFXActionRevision",
			(layout.root:GetAttribute("PFXActionRevision") :: number) + 1
		)
		layout.root.Visible = true
		layout.prepareRows()
		table.clear(fields)
		table.insert(fields, layout.life)
		table.insert(fields, layout.stream.fields.value)
		for _, row in layout.streams do
			table.insert(fields, row.fields.value)
		end
		for _, row in layout.rows do
			table.insert(fields, row.fields.value)
		end
		controls.lifetime, controls.rate, controls.addBurst =
			layout.life, layout.stream.fields.value, layout.addBurst
		return true
	end
	render = function()
		if rendering or scope.destroyed then
			return
		end
		rendering = true
		if PanelScale.logicalSize(root).X <= 0 or PanelScale.logicalSize(root).Y <= 0 then
			header.root.Visible, scroll.Visible, small.Visible = false, false, true
			closePopovers()
			rendering = false
			return
		end
		if observedEpoch ~= binding.epoch then
			observedEpoch = binding.epoch
			closePopovers()
			if layout then
				layout.cancel()
			end
			footer.cancel()
		end
		if not mountLayout() then
			rendering = false
			return
		end
		renderCount += 1
		local target, config = binding.target, binding.config
		local extent = PanelScale.logicalSize(root)
		local compact = root:GetAttribute("PFXSmallLayout") == true
		local inset = if extent.X < 144 then 4 else 12
		local gutter = if compact then 6 elseif extent.X < 144 then 4 else 0
		local bodyOffset = -2 * inset - gutter
		header.root.Position = UDim2.fromOffset(inset, 8)
		header.root.Size = UDim2.new(1, -2 * inset, 0, header.root.Size.Y.Offset)
		body.Position = UDim2.fromOffset(inset, 8)
		body.Size = UDim2.new(1, bodyOffset, 0, 0)
		local whole, plain = grouped() and options.canPreview ~= nil, not binding.controlled and not grouped()
		local previewable, reason = false, nil :: string?
		if whole or (plain and target) then
			previewable, reason = preview()
		end
		header.render({
			hasTarget = target ~= nil,
			parentLabel = if grouped() then "selection" else binding:groupLabel(),
			grouped = grouped(),
			title = if target then target.Name else "Emitter",
			native = plain and not previewable,
			hasTracks = if whole
				then previewable
				else config ~= nil and (config.stream ~= nil or #config.bursts > 0),
			previewable = whole or (target ~= nil and target:IsDescendantOf(workspace)),
			reason = reason,
			readOnly = binding.readOnly,
			gameCodeOpen = popup.frame.Visible,
			replay = if options.replaying then options.replaying() else options.live(),
			emitting = options.emitting ~= nil and options.emitting(),
			playing = options.playing ~= nil and options.playing(),
			stoppable = options.canStop ~= nil and options.canStop(),
		})
		local headerHeight = header.root.Size.Y.Offset
		local usable = extent.X >= 88 and (compact or extent.Y >= headerHeight + 36)
		header.root.Visible, scroll.Visible, small.Visible = usable, usable, not usable
		header.root.Parent = if compact then scroll else root
		body.Position = UDim2.fromOffset(inset, if compact then headerHeight + 14 else 8)
		scroll.Position = UDim2.fromOffset(0, if compact then 0 else headerHeight + 14)
		scroll.Size = UDim2.new(1, 0, 0, math.max(0, extent.Y - scroll.Position.Y.Offset))
		local y = 0
		local order = 0
		local function place(object: GuiObject, height: number, visible: boolean)
			order += 1
			object.LayoutOrder = order
			object.Visible = visible
			if visible then
				y += height + 6
			end
		end
		local function placeBanner(
			entry: { root: Frame, label: TextLabel, button: TextButton },
			visible: boolean
		)
			local stacked = extent.X < 180
			local height = if stacked then 54 else 28
			entry.root.Size = UDim2.new(1, 0, 0, height)
			entry.label.Size = UDim2.new(1, if stacked then -16 else -94, 0, if stacked then 24 else height)
			entry.button.Position = if stacked then UDim2.fromOffset(4, 26) else UDim2.new(1, -82, 0, 2)
			entry.button.Size = if stacked then UDim2.new(1, -8, 0, 24) else UDim2.fromOffset(78, 24)
			place(entry.root, height, visible)
		end
		placeBanner(outside, target ~= nil and not target:IsDescendantOf(workspace))
		place(recovery, recoveryHeight(), not grouped() and binding.recovery ~= nil)
		outside.button.Active = target ~= nil
		local importHint = if not grouped() and options.importHint then options.importHint() else nil
		placeBanner(import, importHint ~= nil)
		import.button.Text = if binding.importDraft then "Confirm" else "Import"
		import.button.Active = importHint ~= nil and not binding.readOnly
		placeBanner(
			rateWarning,
			not grouped()
				and binding.controlled
				and binding.nativeRate > 0
				and target ~= nil
				and not target:HasTag(Schema.durationTag)
		)
		rateWarning.label.Text = "Native Rate " .. Gui.number(binding.nativeRate) .. " also emits."
		rateWarning.button.Active = not binding.readOnly
		timeline.root.Visible = target ~= nil and options.timeline()
		if timeline.root.Visible then
			timeline.render()
		end
		place(timeline.root, timeline.height(), timeline.root.Visible)
		local height = layout.render()
		for i = #fields - 1, #layout.rows do
			table.insert(fields, layout.rows[i].fields.value)
		end
		place(layout.root, height, target ~= nil)
		height = footer.render()
		place(footer.root, height, footer.root.Visible and target ~= nil)
		local message = binding.message
		if binding.readOnly then
			message = if binding.issues[1] then binding.issues[1].message else message
		elseif not binding.recovery and #binding.issues > 0 then
			local notices = {}
			for _, issue in binding.issues do
				table.insert(notices, issue.message)
			end
			message ..= (if message == "" then "" else " ") .. table.concat(notices, " ")
		end
		status.Text = message
		local needsScript, portableCount, portableDuration = GameScriptNeed.read(target)
		local state = if needsScript and options.runtimeState then options.runtimeState() else "Missing"
		local needsAction = not grouped()
			and target ~= nil
			and needsScript
			and portableCount == nil
			and state ~= "Current"
			and state ~= "Newer"
		local showGroupPlay = grouped() and options.groupAutoPlayDiffers and options.groupAutoPlayDiffers()
		local showGameRow = needsAction or showGroupPlay == true
		local gameHeight = gameRow.render(
			if target then target.ClassName else "",
			binding.controlled,
			portableCount,
			state,
			binding.readOnly,
			options.autoAdded and options.autoAdded(),
			showGameRow,
			portableDuration,
			if showGroupPlay then binding.autoPlay else nil
		)
		place(gameRow.root, gameHeight, showGameRow)
		local showEmpty = usable and target == nil and not grouped()
		local showStatus = message ~= "" and not (showEmpty and message == "Select an emitter.")
		place(status, 28, showStatus)
		local overlay = math.max(0, (root:GetAttribute("BottomOverlayHeight") :: number?) or 0)
		empty.Visible = showEmpty
		if showEmpty then
			if not wasEmpty then
				scroll.CanvasPosition = Vector2.zero
			end
			local topY = body.Position.Y.Offset + y
			local emptyHeight = math.max(96, PanelScale.logicalSize(scroll).Y - topY - 12 - overlay)
			empty.Position = UDim2.fromOffset(inset, topY)
			empty.Size = UDim2.new(1, bodyOffset, 0, emptyHeight)
			scroll.CanvasSize = UDim2.fromOffset(0, topY + emptyHeight + 8 + overlay)
		else
			scroll.CanvasSize = UDim2.fromOffset(0, y + 8 + overlay)
		end
		wasEmpty = showEmpty
		popup.render()
		paintTimer()
		clipFields()
		rendering = false
	end
	local pendingLayout: thread? = nil
	local function requestLayout()
		if pendingLayout or scope.destroyed or not root.Visible then
			return
		end
		pendingLayout = task.defer(function()
			pendingLayout = nil
			if not scope.destroyed and root.Parent and root.Visible then
				render()
			end
		end)
	end
	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		-- Recovery must not wait an extra deferred frame with a valid root and
		-- suspended controls. The ordinary resize path still coalesces work.
		if
			root.Visible
			and not header.root.Visible
			and PanelScale.logicalSize(root).X >= 88
			and PanelScale.logicalSize(root).Y >= header.root.Size.Y.Offset + 36
		then
			render()
		end
		requestLayout()
	end))
	local lastBodyWidth = PanelScale.logicalSize(body).X
	scope:track(body:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if PanelScale.logicalSize(body).X ~= lastBodyWidth then
			lastBodyWidth = PanelScale.logicalSize(body).X
			requestLayout()
		end
	end))
	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(function()
		if root.Visible then
			-- P499: a width cached while hidden (narrow panel, other tab) is stale now.
			lastBodyWidth = PanelScale.logicalSize(body).X
			requestLayout()
		end
		if not root.Visible then
			closePopovers()
			if layout then
				layout.cancel()
			end
			footer.cancel()
		end
	end))
	scope:addCleanup(function()
		if pendingLayout then
			task.cancel(pendingLayout)
			pendingLayout = nil
		end
		for _, cached in layouts do
			cached.scope:destroy()
		end
		table.clear(layouts)
	end)
	controls.play, controls.stop, controls.live =
		header.buttons.emit, header.buttons.stop, header.buttons.replay
	controls.placeCopy, controls.install, controls.code = outside.button, popup.install, popup.code
	controls.autoPlay, controls.status, controls.native =
		popup.radios.Automatically, status, rateWarning.button
	controls.onFinish, controls.effectLength = footer.whenDone, footer.effect
	return {
		root = root,
		body = body,
		scroll = scroll,
		header = header,
		popover = popup,
		inGame = gameRow,
		gameActions = gameActions,
		prepareCommands = mountLayout,
		timeline = timeline,
		footer = footer,
		controls = controls,
		fields = fields,
		render = render,
		settle = settle,
		play = play,
		tickTimer = function(_dt: number)
			if root.Visible then
				paintTimer()
			end
		end,
		getRenderCount = function()
			return renderCount
		end,
		getLayoutName = function()
			return currentLayout
		end,
		getLayout = function()
			return layout
		end,
		typing = function()
			return popup.typing() or (layout and layout.typing()) or footer.typing()
		end,
		cancelDrafts = function()
			if layout then
				layout.cancel()
			end
			footer.cancel()
		end,
		openGameCode = openGameCode,
		showCode = function(open: boolean)
			if open then
				if settle() then
					openGameCode()
				end
			else
				popup.close()
			end
		end,
		showReview = function()
			if oneTarget() and settle() then
				popup.open(true)
			end
		end,
		closePopovers = closePopovers,
		key = function(key: string): boolean
			if key == "Escape" and popup.frame.Visible then
				if popup.typing() then
					popup.releaseFocus()
				else
					closePopovers()
				end
				return true
			end
			return false
		end,
	}
end
return View
