--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Tooltip = require(script.Parent.Tooltip)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Draft = require(script.Parent.TextDraft)
local Action = require(script.Parent.ActionLease)
local Placement = require(script.Parent.PopoverPlacement)
local T = require(script.Parent.DesignTokens).colors
local Light = require(script.Parent.ThemeTokens).light

local TextService, RunService = game:GetService("TextService"), game:GetService("RunService")

local PopupScale = require(script.Parent.PopupScale)
local PopupResize = require(script.Parent.PopupResize)
local SpawnCode = require(script.Parent.Parent.studio.SpawnCode)

local Panel = {}

export type Geometry = {
	requested: () -> Vector2,
	position: () -> Vector2,
	save: (Vector2, Vector2) -> (),
	reset: () -> (),
}

export type State = {
	light: boolean?,
	code: string,
	codeTarget: Instance?,
	diff: string,
	message: string,
	runtime: string,
	install: string,
	autoPlay: boolean,
	portable: boolean?,
	controlled: boolean,
	review: boolean,
	readOnly: boolean?,
}

export type Callbacks = {
	install: () -> (),
	autoPlay: (boolean) -> (),
	plain: () -> boolean,
	-- Selects the blocking object in Explorer (Conflict).
	reveal: (() -> ())?,
}

-- Plain words per runtime state (2026-11-11): what is true, what the game will
-- do, and the one action that helps. The primary button is never inert.
local copyText: { [string]: string } = {
	Missing = "Delay, bursts and repeats play in a game through a small PFX game script. Without it, this schedule will not run in game.",
	Incomplete = "Part of the PFX game script is missing in this place. Repair it so the game plays delay, bursts and repeats.",
	Outdated = "The PFX game script in this place is older than this plugin. Update it so the game plays the new settings.",
	Modified = "The PFX game script in this place was edited. Review the changes before replacing it.",
	Newer = "This place has a newer PFX game script than this plugin. Update the plugin before changing it.",
	Conflict = "The PFX game script cannot be added: another object already uses its name.",
	Permission = "Enable Script Injection for Prometheus FX in Plugins → Manage Plugins, then try again.",
	Current = "The PFX game script is installed. The game plays delay, bursts and repeats.",
}

local chipLabel: { [string]: string } = {
	Missing = "Not set up",
	Incomplete = "Needs repair",
	Outdated = "Update needed",
	Modified = "Edited script",
	Newer = "Newer script",
	Conflict = "Setup blocked",
	Permission = "Permission required",
	Current = "Ready in game",
}

local buttonLabel: { [string]: string } = {
	Missing = "Add script",
	Incomplete = "Repair script",
	Outdated = "Update script",
	Conflict = "Show the object",
	Permission = "Try again",
}

function Panel.new(
	parent: Frame,
	scope: Scope.Scope,
	input: Input.Input,
	context: () -> Draft.Context?,
	generation: () -> number,
	changed: () -> (),
	settle: () -> boolean,
	read: () -> State,
	callbacks: Callbacks,
	anchor: GuiObject,
	hint: ((TextButton, string) -> ())?,
	geometry: Geometry?
)
	local shield = Gui.button(parent, "", {
		Name = "InGameShield",
		Size = UDim2.fromScale(1, 1),
		Visible = false,
		BackgroundTransparency = 1,
		Active = true,
		InputSink = Enum.InputSink.All,
		ZIndex = 79,
	})

	local frame = Gui.frame(parent, {
		Name = "InGamePanel",
		Size = UDim2.fromOffset(300, 320),
		Visible = false,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Active = true,
		InputSink = Enum.InputSink.All,
		ZIndex = 80,
	})
	Gui.corner(frame, 8)
	Gui.stroke(frame, Gui.tint("border", Gui.colors.border))

	input:addModal(shield, frame)

	local title = Gui.label(frame, {
		Name = "Title",
		Text = "In game",
		Position = UDim2.fromOffset(30, 6),
		Size = UDim2.new(1, -66, 0, 18),
		Font = Enum.Font.GothamMedium,
		TextSize = 12,
		ZIndex = 81,
	})

	-- The cross in the corner.
	local function addClose()
		local closeButton = Gui.button(frame, "", {
			Name = "Close",
			Position = UDim2.new(1, -27, 0, 8),
			Size = UDim2.fromOffset(20, 20),
			BackgroundTransparency = 1,
			ZIndex = 82,
		})
		Icons.mount(closeButton, "Close", Gui.colors.muted, 12)

		closeButton:SetAttribute("PFXCompactHint", true)
		Tooltip.attach(closeButton, "Close — Close the In game panel.", scope)

		return closeButton
	end

	local closeButton = addClose()

	-- The scrolling list that holds everything below the title.
	local function addContents()
		local scroll = Gui.scroller(frame, {
			Name = "Contents",
			Position = UDim2.fromOffset(11, 34),
			Size = UDim2.new(1, -22, 1, -45),
			CanvasSize = UDim2.new(),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ZIndex = 81,
		})

		local inset = Instance.new("UIPadding")
		inset.PaddingTop, inset.PaddingBottom = UDim.new(0, 2), UDim.new(0, 2)
		inset.PaddingLeft, inset.PaddingRight = UDim.new(0, 2), UDim.new(0, 2)
		inset.Parent = scroll

		return scroll, inset
	end

	local scroll, inset = addContents()

	local elements: { GuiObject } = {}
	local function label(name: string, text: string, color: Color3?): TextLabel
		local object = Gui.label(scroll, {
			Name = name,
			Text = text,
			Size = UDim2.new(1, 0, 0, 28),
			TextSize = 10,
			TextColor3 = color or Gui.colors.muted,
			TextWrapped = true,
			TextTruncate = Enum.TextTruncate.None,
			TextYAlignment = Enum.TextYAlignment.Top,
			ZIndex = 82,
		})
		table.insert(elements, object)

		return object
	end

	local nativeSurface = Gui.tint("panel", T.nativeFill)
	-- The colored line that names the state of the game script.
	local function addChip()
		local chip = Gui.frame(scroll, {
			Name = "Chip",
			Size = UDim2.new(1, 0, 0, 20),
			BackgroundColor3 = nativeSurface,
			ZIndex = 82,
		})
		Gui.corner(chip, 10)

		local chipStroke = Gui.stroke(chip, Gui.tint("chipStroke", T.nativeStroke))
		local chipDot = Gui.frame(chip, {
			Position = UDim2.fromOffset(6, 6),
			Size = UDim2.fromOffset(7, 7),
			BackgroundColor3 = T.chipNatDot,
			ZIndex = 83,
		})
		Gui.corner(chipDot, 7)

		local chipText = Gui.label(chip, {
			Position = UDim2.fromOffset(18, 0),
			Size = UDim2.new(1, -26, 0, 20),
			TextSize = 10,
			ZIndex = 83,
		})

		return chip, chipStroke, chipDot, chipText
	end

	local chip, chipStroke, chipDot, chipText = addChip()

	table.insert(elements, chip)
	local copy = label("Copy", "Works in every game. Nothing to install.")
	local nativeHint = label("NativeHint", "Plays while the emitter is Enabled.")

	local install = Gui.button(scroll, "Add script", {
		Name = "Install",
		Size = UDim2.new(1, 0, 0, 24),
		TextSize = 10,
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		TextColor3 = T.primaryText,
		ZIndex = 82,
	})

	Tooltip.attach(
		install,
		"Game script — Add or update the PFX script so bursts, delays and Either play in a running game.",
		scope
	)

	table.insert(elements, install)

	local divider = Gui.frame(scroll, {
		Name = "Divider",
		Size = UDim2.new(1, 0, 0, 1),
		BackgroundColor3 = Gui.tint("footerLine", T.footerLine),
		ZIndex = 82,
	})
	table.insert(elements, divider)

	local plays = label("Plays", "Starts in game")
	plays.Size = UDim2.new(1, 0, 0, 14)
	local radios, radioDots = {}, {}

	-- Adds one way to start the effect in a game.
	local function addStartChoice(name: string)
		local button = Gui.button(scroll, name, {
			Name = name,
			Size = UDim2.new(1, 0, 0, 20),
			BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextSize = 10,
			ZIndex = 82,
		})

		local padding = Instance.new("UIPadding")
		padding.PaddingLeft = UDim.new(0, 18)
		padding.Parent = button

		-- UIPadding also offsets children: place the circle back in the left
		-- gutter (padding 18 - 17 = 1 px from the edge) so it never covers text.
		local circle = Gui.frame(button, {
			Name = "Radio",
			Position = UDim2.fromOffset(-17, 5),
			Size = UDim2.fromOffset(10, 10),
			BackgroundTransparency = 1,
			ZIndex = 83,
		})
		Gui.corner(circle, 10)
		Gui.stroke(circle, Gui.colors.muted)

		local dot = Gui.frame(circle, {
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromScale(0.5, 0.5),
			Size = UDim2.fromOffset(4, 4),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			ZIndex = 84,
		})
		Gui.corner(dot, 4)

		radios[name], radioDots[name] = button, dot
		Tooltip.attach(
			button,
			if name == "Automatically"
				then "Automatically — Start this effect by itself when the game runs."
				else "From my code — Wait until your own script calls PFX.play or PFX.spawn.",
			scope
		)

		table.insert(elements, button)
	end

	for _, name in { "Automatically", "From my code" } do
		addStartChoice(name)
	end

	local automaticHint = label(
		"AutomaticHint",
		"Plays by itself — no code needed. Pick From my code to start it from a script.",
		Gui.colors.dim
	)
	automaticHint.TextSize = 10

	-- The code to copy.
	local function addCode()
		local codeViewport = Gui.scroller(scroll, {
			Name = "CodeScroll",
			Size = UDim2.new(1, 0, 0, 64),
			CanvasSize = UDim2.new(),
			ScrollingDirection = Enum.ScrollingDirection.Y,
			ZIndex = 82,
		})

		local code = Gui.textbox(codeViewport, {
			Name = "GameCode",
			MultiLine = true,
			TextEditable = false,
			TextWrapped = true,
			TextYAlignment = Enum.TextYAlignment.Top,
			TextXAlignment = Enum.TextXAlignment.Left,
			Font = Enum.Font.RobotoMono,
			TextSize = 10,
			Size = UDim2.new(1, 0, 0, 64),
			BackgroundColor3 = Gui.tint("insetField", T.insetField),
			ZIndex = 82,
		})

		return codeViewport, code
	end

	local codeViewport, code = addCode()

	table.insert(elements, codeViewport)
	local codeHint = label("CopyHint", "Select the code and press Ctrl+C.", Gui.colors.dim)
	codeHint.TextSize = 10

	local render: (boolean?) -> ()
	-- A click on the code selects all of it.
	local function selectCodeOnFocus()
		scope:track(code.Focused:Connect(function()
			task.defer(function()
				if scope.destroyed or not code:IsFocused() then
					return
				end

				render(true)

				if not code:IsFocused() then
					return
				end

				code.SelectionStart = 1
				code.CursorPosition = #code.Text + 1
				codeHint.Text = "Selected — press Ctrl+C to copy."
			end)
		end))

		scope:track(code.FocusLost:Connect(function()
			codeHint.Text = "Select the code and press Ctrl+C."
		end))
	end

	selectCodeOnFocus()

	local bottomDivider = divider:Clone()
	bottomDivider.Name, bottomDivider.Parent = "BottomDivider", scroll
	table.insert(elements, bottomDivider)

	-- The way back to an emitter without PFX settings.
	local function addPlain()
		local plain = Gui.button(scroll, "Back to plain Roblox emitter", {
			Name = "BackToPlain",
			Size = UDim2.new(1, 0, 0, 20),
			BackgroundTransparency = 1,
			TextSize = 10,
			TextColor3 = Gui.colors.warningText,
			TextXAlignment = Enum.TextXAlignment.Left,
			ZIndex = 82,
		})

		Tooltip.attach(
			plain,
			"Back to plain emitter — Remove PFX delays, bursts, repeats and Either from this emitter.",
			scope
		)

		table.insert(elements, plain)
		require(script.Parent.Parent.editor.CommandRegistry).tag(plain, "Emitter.BackToPlain")

		return plain
	end

	local plain = addPlain()

	local plainHint =
		label("PlainHint", "Removes delay, bursts and repeats. Ctrl+Z restores them.", Gui.colors.dim)
	plainHint.TextSize = 10

	-- The changes found in an edited game script.
	local function addDiff()
		local diffViewport = Gui.scroller(scroll, {
			Name = "DiffScroll",
			Size = UDim2.new(1, 0, 0, 64),
			CanvasSize = UDim2.new(),
			AutomaticCanvasSize = Enum.AutomaticSize.XY,
			ScrollingDirection = Enum.ScrollingDirection.XY,
			Visible = false,
			ZIndex = 82,
		})

		local diff = Gui.textbox(diffViewport, {
			Name = "RuntimeDiff",
			TextEditable = false,
			MultiLine = true,
			TextWrapped = false,
			TextTruncate = Enum.TextTruncate.None,
			AutomaticSize = Enum.AutomaticSize.XY,
			TextXAlignment = Enum.TextXAlignment.Left,
			TextYAlignment = Enum.TextYAlignment.Top,
			Font = Enum.Font.RobotoMono,
			TextSize = 10,
			BackgroundColor3 = Gui.tint("insetField", T.insetField),
			Size = UDim2.new(1, 0, 0, 154),
			Visible = false,
			ZIndex = 82,
		})

		return diffViewport, diff
	end

	local diffViewport, diff = addDiff()

	table.insert(elements, diffViewport)
	local message = label("RuntimeMessage", "", T.statusText)
	local localSize, localPosition = Vector2.zero, Vector2.new(-1, -1)

	local function requested(): Vector2
		local size = if geometry then geometry.requested() else localSize
		return Vector2.new(if size.X > 0 then size.X else 300, if size.Y > 0 then size.Y else 320)
	end

	local function position(): Vector2
		return if geometry then geometry.position() else localPosition
	end

	local sizing = PopupResize.new(parent, frame, scope, input, requested, function(size, pos)
		if geometry then
			geometry.save(size, pos)
		else
			localSize, localPosition = size, pos
		end
	end, position, settle, Vector2.new(240, 200))
	local moveHandle = sizing.handles.Move
	moveHandle.Name = "Move"

	if hint then
		hint(moveHandle, "Drag to move. Double-click to reset size and position.")
	end

	moveHandle.Position, moveHandle.Size = UDim2.fromOffset(0, 0), UDim2.new(1, -36, 0, 30)
	local grip = Icons.mount(moveHandle, "Grip", T.grip, 16)
	grip.Position = UDim2.fromOffset(18, 15)

	local function placeAtCode()
		sizing.place(function(size)
			local point = PanelScale.logicalPosition(anchor, parent)
			local rect = Placement.calculate(PanelScale.logicalSize(parent), {
				x = point.X + PanelScale.logicalSize(anchor).X - size.X,
				y = point.Y,
				width = PanelScale.logicalSize(anchor).X,
				height = PanelScale.logicalSize(anchor).Y,
			}, size)

			return Vector2.new(rect.x, rect.y)
		end)
	end

	local function resetSize()
		if sizing.active() then
			input:finish(true)
		end

		if geometry then
			geometry.reset()
		else
			localSize, localPosition = Vector2.zero, Vector2.new(-1, -1)
		end

		placeAtCode()
	end

	-- A double click on the title restores the size and position.
	local function resetOnDoubleClick()
		local lastTitleClick = -math.huge
		scope:track(moveHandle.InputBegan:Connect(function(event)
			if event.UserInputType ~= Enum.UserInputType.MouseButton1 then
				return
			end

			local now = os.clock()
			if now - lastTitleClick <= 0.35 then
				lastTitleClick = -math.huge
				resetSize()
				input:blockPress(event)
			else
				lastTitleClick = now
			end
		end))
	end

	resetOnDoubleClick()

	local reviewing = false
	local watchedTarget: Instance? = nil
	local disconnectPath: (() -> ())? = nil
	local function watch(target: Instance?)
		if watchedTarget == target then
			return
		end

		if disconnectPath then
			disconnectPath()
		end

		watchedTarget = target
		disconnectPath = if target
			then SpawnCode.watchPath(target, function()
				if not scope.destroyed and frame.Visible and code.Visible then
					render()
				end
			end)
			else nil
	end

	scope:addCleanup(function()
		watch(nil)
	end)

	local function close()
		if not frame.Visible then
			return
		end

		if sizing.active() then
			input:finish(true)
		end

		frame.Visible, shield.Visible = false, false
		watch(nil)
		code:ReleaseFocus(false)
		diff:ReleaseFocus(false)
		changed()
	end

	render = function(preserveCodeFocus)
		if not frame.Visible then
			return
		end

		local state = read()
		local factor = PanelScale.scaleOf(chipText)
		local portable = state.portable == true and not state.autoPlay
		local native, current = not state.controlled, state.runtime == "Current"
		local neutral = native or portable

		title.Text = if reviewing then "Review game script" else "In game"
		chipText.Text = if portable
			then "Manual emission"
			elseif native then "Plain Roblox"
			else chipLabel[state.runtime] or "Not set up"

		local chipBase = if neutral then T.nativeFill else if current then T.chipOkBg else T.chipNeedBg

		-- Runtime status colors are semantic and outside the authored accent family.
		chip:SetAttribute("PFXFixedPalette", true)
		local chipRole = if neutral then "panel" else if current then "selection" else "noticeSurface"
		Gui.paint(chip, "BackgroundColor3", Gui.tint(chipRole, chipBase))

		Gui.paint(
			chipStroke,
			"Color",
			Gui.tint(
				"chipStroke",
				if neutral then T.nativeStroke else if current then T.chipOkStroke else T.chipNeedStroke
			)
		)

		chipText.TextColor3 = if state.light
			then Light.text
			else if neutral then T.nativeText else if current then T.chipOkText else T.chipNeedText

		Gui.paint(
			chipDot,
			"BackgroundColor3",
			if neutral
				then T.chipNatDot
				else if current then Gui.tint("accent", T.timerEmit, nil, true) else T.chipNeedText
		)

		-- GetTextSize measures the legacy Font; the label renders its FontFace,
		-- which can be wider ("Needs…" truncation). Use the rendered bounds too.
		local measured = TextService:GetTextSize(chipText.Text, 10, chipText.Font, Vector2.new(1000, 20)).X
		chip.Size = UDim2.fromOffset(math.max(measured, chipText.TextBounds.X / factor) + 30, 20)

		copy.Text = if portable
			then "Use the code below to play this effect with native Roblox emission."
			elseif native then "Works in every game. Nothing to install."
			else copyText[state.runtime] or copyText.Missing

		chip.Visible, copy.Visible, nativeHint.Visible =
			not reviewing, not reviewing, native and not reviewing

		local conflict = state.runtime == "Conflict"
		install.Visible = not portable
			and state.controlled
			and (not current or reviewing)
			and state.runtime ~= "Newer"
			and (not conflict or callbacks.reveal ~= nil)
		install.Text = if reviewing then state.install else buttonLabel[state.runtime] or state.install

		-- Conflict's button selects the blocking object; it works in Play too.
		install.Active = conflict or (not RunService:IsRunning() and not current)

		local gameOnly: { GuiObject } =
			{ divider, plays, radios.Automatically, radios["From my code"], bottomDivider, plain, plainHint }
		for _, object in gameOnly do
			object.Visible = state.controlled and not reviewing
		end

		radios.Automatically.Active, radios["From my code"].Active, plain.Active =
			not state.readOnly, not state.readOnly, not state.readOnly

		radioDots.Automatically.Visible, radioDots["From my code"].Visible =
			state.autoPlay, not state.autoPlay

		code.Visible = (state.controlled or portable) and not state.autoPlay and not reviewing
		codeHint.Visible = code.Visible
		automaticHint.Visible = state.controlled and state.autoPlay and not reviewing

		if code.Text ~= state.code then
			if code:IsFocused() and not preserveCodeFocus then
				code:ReleaseFocus(false)
			end

			code.Text = state.code
		end

		watch(if code.Visible then state.codeTarget else nil)

		-- Placement works in unscaled units. The two stroke gutters also reduce the actual text box.
		local popupWidth = math.max(0, frame.Size.X.Offset)
		local textWidth = math.max(
			1,
			math.floor(
				popupWidth + scroll.Size.X.Offset - inset.PaddingLeft.Offset - inset.PaddingRight.Offset
			)
		)

		diff.Visible = reviewing
		if not diff:IsFocused() then
			diff.Text = state.diff
		end

		message.Visible, message.Text = state.message ~= "", state.message
		codeViewport.Visible, diffViewport.Visible = code.Visible, diff.Visible
		local otherHeight = 0

		for _, object in elements do
			if object.Visible and object ~= codeViewport and object ~= diffViewport then
				if object:IsA("TextLabel") and object ~= chipText and object ~= plays then
					local h = TextService:GetTextSize(
						object.Text,
						object.TextSize,
						object.Font,
						Vector2.new(textWidth, 10000)
					).Y
					object.Size = UDim2.new(1, 0, 0, math.max(math.ceil(h) + 1, object.TextSize + 2))
				end

				otherHeight += object.Size.Y.Offset + 7
			end
		end

		local remaining = math.max(64, frame.Size.Y.Offset - 34 - 11 - otherHeight)
		local contentWidth = math.max(1, textWidth - 16)
		local codeBounds =
			TextService:GetTextSize(code.Text, code.TextSize, code.Font, Vector2.new(contentWidth, 10000))
		local contentHeight = math.max(remaining, codeBounds.Y + 12)

		codeViewport.Size = UDim2.new(1, -12, 0, remaining)
		code.Size = UDim2.fromOffset(contentWidth, contentHeight)
		codeViewport.CanvasSize = code.Size

		-- Native automatic sizing uses the rendered glyph advances at the
		-- current panel scale, including long lines in unwrapped review text.
		diffViewport.Size = codeViewport.Size
		diff.Size = UDim2.fromOffset(contentWidth, remaining)
		diffViewport.CanvasSize = diff.Size

		local y = 0

		for _, object in elements do
			if object.Visible then
				if object:IsA("TextLabel") and object ~= chipText and object ~= plays then
					local h = TextService:GetTextSize(
						object.Text,
						object.TextSize,
						object.Font,
						Vector2.new(textWidth, 10000)
					).Y

					-- Native font bounds can extend beyond GetTextSize's integer height.
					object.Size = UDim2.new(1, 0, 0, math.max(math.ceil(h) + 1, object.TextSize + 2))
				end

				object.Position = UDim2.fromOffset(0, y)
				y += object.Size.Y.Offset + 7
			end
		end

		if
			not anchor.Parent
			or not anchor.Visible
			or PanelScale.logicalSize(parent).X < 56
			or PanelScale.logicalSize(parent).Y < 64
		then
			close()
			return
		end

		scroll.CanvasSize = UDim2.fromOffset(0, math.max(0, y - 7 + 4))
	end

	PopupScale.attach(frame, input.root, scope, function()
		sizing.reconcile()
		render()
	end, Vector2.new(240, 200))

	local pendingLayout = false
	scope:track(frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if pendingLayout or not frame.Visible then
			return
		end

		pendingLayout = true
		task.defer(function()
			pendingLayout = false

			if not scope.destroyed and frame.Visible then
				render()
			end
		end)
	end))

	-- Connects the buttons to what they do.
	local function bindActions()
		local handlers = {}
		local actionSpecs: { { id: string, button: TextButton, run: () -> () } } = {
			{ id = "close", button = closeButton, run = close },
			{
				id = "install",
				button = install,

				run = function()
					local state = read()
					if state.runtime == "Conflict" and not reviewing then
						if callbacks.reveal then
							callbacks.reveal()
						end

						return
					end

					callbacks.install()
				end,
			},
			{
				id = "automatically",
				button = radios.Automatically,

				run = function()
					callbacks.autoPlay(true)
				end,
			},
			{
				id = "fromCode",
				button = radios["From my code"],

				run = function()
					callbacks.autoPlay(false)
				end,
			},
			{
				id = "plain",
				button = plain,

				run = function()
					if callbacks.plain() then
						close()
					end
				end,
			},
		}

		for _, item in actionSpecs do
			handlers[item.id] = Action.bind(item.button, scope, input, context, generation, function()
				return settle()
			end, function()
				item.run()
				render()
				return true
			end)
		end

		return handlers
	end

	local handlers = bindActions()

	local function dismiss(event: InputObject)
		if Input.isPress(event.UserInputType) and not input:inside(frame) then
			input:blockPress(event)
			close()
		end
	end

	scope:track(shield.InputBegan:Connect(dismiss))
	scope:track(parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if frame.Visible then
			render()
		end
	end))

	scope:track(anchor:GetPropertyChangedSignal("AbsolutePosition"):Connect(function()
		if frame.Visible then
			render()
		end
	end))

	scope:track(anchor:GetPropertyChangedSignal("Visible"):Connect(function()
		if frame.Visible then
			render()
		end
	end))

	scope:track(anchor.Destroying:Connect(close))

	return {
		frame = frame,
		sizing = sizing,
		resetSize = resetSize,
		codeViewport = codeViewport,
		diffViewport = diffViewport,
		shield = shield,
		title = title,
		copy = copy,
		automaticHint = automaticHint,
		install = install,
		code = code,
		diff = diff,
		diffScroll = scroll,
		radios = radios,
		plain = plain,
		actions = handlers,

		open = function(review: boolean)
			reviewing = review
			frame.Visible, shield.Visible = true, true
			sizing.reconcile()

			if position().X < 0 then
				placeAtCode()
			end

			changed()
			render()
		end,

		close = close,
		dismiss = dismiss,
		render = render,

		typing = function()
			return code:IsFocused() or diff:IsFocused()
		end,

		releaseFocus = function()
			code:ReleaseFocus(false)
			diff:ReleaseFocus(false)
		end,
	}
end

return Panel
