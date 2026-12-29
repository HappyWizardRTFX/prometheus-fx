--!strict
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Draft = require(script.Parent.TextDraft)
local Action = require(script.Parent.ActionLease)
local Tokens = require(script.Parent.DesignTokens).colors
local Playing = require(script.Parent.PreviewPlaying)
local Help = require(script.Parent.HelpContent)
local Feedback = require(script.Parent.ButtonFeedback)

local Header = {}
local labelWidth = math.ceil(
	game:GetService("TextService"):GetTextSize("Emit", 12, Enum.Font.GothamBold, Vector2.new(200, 28)).X
)
local emitWidthFull = 10 + 14 + 5 + labelWidth + 12

export type Actions = {
	emit: () -> (),
	stop: () -> (),
	replay: () -> (),
	settings: () -> (),
	gameCode: () -> (),
	group: (() -> ())?,
}

export type State = {
	title: string,
	parentLabel: string?,
	grouped: boolean?,
	hasTarget: boolean,
	native: boolean,
	hasTracks: boolean,
	previewable: boolean,
	-- Why this preview cannot start, when the fields above do not say it.
	reason: string?,
	readOnly: boolean,
	gameCodeOpen: boolean,
	replay: boolean,
	emitting: boolean,
	playing: boolean?,
	stoppable: boolean?,
}

function Header.new(
	parent: Instance,
	scope: Scope.Scope,
	input: Input.Input,
	context: () -> Draft.Context?,
	generation: () -> number,
	settle: () -> boolean,
	actions: Actions,
	hint: (TextButton, string) -> ()
)
	local root =
		Gui.frame(parent, { Name = "Header", Size = UDim2.new(1, 0, 0, 54), BackgroundTransparency = 1 })

	local dot = Gui.frame(root, {
		Name = "EffectDot",
		Position = UDim2.fromOffset(0, 9),
		Size = UDim2.fromOffset(6, 6),
		BackgroundColor3 = Gui.tint("curve", Gui.colors.curve),
	})
	Gui.corner(dot, 6)

	local dotHint = Gui.button(root, "", {
		Name = "EffectDotHint",
		Position = UDim2.fromOffset(0, 2),
		Size = UDim2.fromOffset(20, 20),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		ZIndex = root.ZIndex + 1,
	})
	dotHint:SetAttribute("HintOnly", true)

	hint(dotHint, "The particle emitter you're editing.")

	local name = Gui.label(root, {
		Name = "EffectName",
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -170, 0, 24),
		TextSize = 13,
	})

	local transport = Gui.frame(root, {
		Name = "Transport",
		Position = UDim2.fromOffset(0, 30),
		Size = UDim2.fromOffset(emitWidthFull + 68, 28),
		BackgroundTransparency = 1,
	})
	Gui.corner(transport, 7)

	local playing = Playing.new(root)
	local buttons: { [string]: TextButton } = {}
	local handlers: { [string]: any } = {}

	local specs: { { id: string, name: string, icon: string, size: number } } = {
		{ id = "settings", name = "Settings", icon = "Settings", size = 16 },
		{ id = "emit", name = "Emit", icon = "Emit", size = 14 },
		{ id = "stop", name = "Stop", icon = "Stop", size = 16 },
		{ id = "replay", name = "Loop", icon = "Repeat", size = 16 },
	}
	for _, item in specs do
		local id, kind = item.id, item.icon
		local button = Gui.button(if id == "settings" then root else transport, "", {
			Name = item.name,
			Size = UDim2.fromOffset(24, 24),
			BackgroundColor3 = Gui.tint("segFill", Tokens.segFill),
		})
		Icons.mount(button, kind, if id == "emit" then Gui.colors.onAccent else Gui.colors.text, item.size)

		if id ~= "settings" then
			local corner = button:FindFirstChildOfClass("UICorner")
			if corner then
				corner.CornerRadius = UDim.new(0, 7)
			end
		end

		buttons[id] = button
	end

	local gameCode = Gui.button(root, "", {
		Name = "GameCode",
		Position = UDim2.new(1, -52, 0, 0),
		Size = UDim2.fromOffset(24, 24),
		BackgroundColor3 = Gui.tint("segFill", Tokens.segFill),
		Visible = false,
	})
	local gameCodeIcon = Icons.mount(gameCode, "GameCode", Gui.colors.text, 16)

	buttons.gameCode = gameCode

	local function paintGameCode(open: boolean)
		Gui.paint(
			gameCode,
			"BackgroundColor3",
			if open then Gui.tint("selection", Tokens.selFill) else Gui.tint("segFill", Tokens.segFill)
		)

		Icons.color(gameCodeIcon, if open then Gui.colors.accent else Gui.colors.text)
	end

	Registry.tag(buttons.settings, "OpenSettings")
	local registry = Registry.of(dotHint)
	if registry then
		registry:exclude(dotHint, "Effect", "Label")
	end

	local emitLabel = Gui.label(buttons.emit, {
		Name = "Caption",
		Text = "Emit",
		TextSize = 12,
		Font = Enum.Font.GothamBold,
		TextColor3 = Gui.colors.onAccent,
		Position = UDim2.fromOffset(29, 0),
		-- Fractional panel scaling can round the glyph run wider than its measured logical width.
		Size = UDim2.fromOffset(labelWidth + 2, 28),
	})

	Gui.paint(buttons.emit, "BackgroundColor3", Gui.tint("accent", Gui.colors.accent))
	local emitFeedback = Feedback.emit(buttons.emit)

	local timer = Gui.label(root, {
		Name = "EffectTimer",
		Position = UDim2.fromOffset(144, 30),
		Size = UDim2.new(1, -144, 0, 24),
		Font = Enum.Font.RobotoMono,
		TextSize = 11,
		Visible = false,
		Text = "0.00 s",
		TextColor3 = Tokens.timerEmit,
	})

	for id, button in buttons do
		if id == "emit" or id == "replay" or id == "stop" then
			Registry.tag(button, "Emitter.Transport." .. id)
		elseif id == "gameCode" then
			Registry.tag(button, "Emitter.Game.code")
		elseif id ~= "settings" then
			Registry.control(
				button,
				scope,
				"Emitter.Transport." .. id,
				button.Name,
				"Emitter",
				if id == "stop" then "Stop" else "Emit",
				function()
					if not context() or (id ~= "stop" and not settle()) then
						return false
					end

					(actions :: any)[id]()
					return true
				end
			)
		end

		handlers[id] = Action.bind(
			button,
			scope,
			input,
			context,
			generation,
			function()
				return id == "stop" or settle()
			end,
			function()
				(actions :: any)[id]()
				return true
			end,
			if id == "emit" and actions.group
				then function()
					(actions.group :: () -> ())()
					return true
				end
				else nil,
			nil,
			if id == "emit" and actions.group then "emitParent" else nil
		)

		hint(
			button,
			({
				settings = "Settings — Change how the editor looks and works.",
				gameCode = "In game — Copy code or set up the PFX game script.",
				emit = "Emit — Play this effect once.",
				stop = "Stop — Stop spawning new particles.",
				replay = "Loop — Play this effect again and again.",
			})[id]
		)

		if id == "settings" or id == "emit" or id == "stop" or id == "replay" then
			button:SetAttribute("PFXLongHintDelay", true)
		end
	end

	Help.apply(gameCode, Help.fromText("Game code — copy a script for this effect", "Game code"))

	local function render(state: State)
		dotHint.Visible = state.hasTarget
		gameCode.Visible = state.hasTarget
		gameCode.Active = state.hasTarget and not state.grouped

		if state.grouped then
			Help.apply(gameCode, Help.fromText("Select one emitter"))
		elseif gameCode:GetAttribute("Hint") == "Select one emitter" then
			Help.apply(gameCode, Help.fromText("Game code — copy a script for this effect", "Game code"))
		end

		paintGameCode(state.gameCodeOpen)
		dot.Visible = state.hasTarget and not state.grouped
		dotHint.Visible = state.hasTarget and not state.grouped
		name.Visible = not state.grouped
		if name.Text ~= state.title then
			name.Text = state.title
			dotHint:SetAttribute("Hint", state.title .. "\n\nThe particle emitter you're editing.")
		end

		local width = math.max(0, PanelScale.logicalSize(root).X)
		local narrow = width < 250
		buttons.emit:SetAttribute("PFXCompactHint", narrow)

		local transportY = 30
		local emitWidth = if narrow then 28 else emitWidthFull
		local compactGap = math.max(0, math.floor((width - 84) / 2))
		local stopX = emitWidth + (if width < 96 then compactGap else 8)
		local replayX = stopX + 28 + (if width < 96 then compactGap else 4)
		local endX = replayX + 28
		transport.Size = UDim2.fromOffset(endX, 28)

		playing.Visible = state.playing == true
		local playingBelow = playing.Visible and width < endX + 8 + Playing.width
		playing.Position = UDim2.fromOffset(
			if playingBelow then 0 else endX + 8,
			if playingBelow then transportY + 30 else transportY
		)

		local timerStart = if playingBelow
			then Playing.width
			else endX + (if playing.Visible then 8 + Playing.width else 0)
		local timerBelow = playingBelow or width - timerStart - 8 < 60
		local separateTimer = playingBelow and width < Playing.width + 68
		local timerX = if separateTimer
			then 0
			elseif playingBelow then Playing.width + 8
			elseif timerBelow then 0
			else timerStart + 8

		local timerY = transportY + (if separateTimer then 58 elseif timerBelow then 30 else 0)
		root.Size = UDim2.new(
			root.Size.X.Scale,
			root.Size.X.Offset,
			0,
			math.max(
				transportY + 28,
				if separateTimer
					then timerY + 24
					elseif timerBelow then transportY + 30 + (if playingBelow then 28 else 24)
					else 0
			)
		)

		buttons.settings.Position = UDim2.new(1, -24, 0, 0)
		emitFeedback.layout(UDim2.fromOffset(0, 0), UDim2.fromOffset(emitWidth, 28))

		buttons.stop.Position, buttons.replay.Position =
			UDim2.fromOffset(stopX, 0), UDim2.fromOffset(replayX, 0)
		buttons.stop.Size, buttons.replay.Size = UDim2.fromOffset(28, 28), UDim2.fromOffset(28, 28)

		timer.Position, timer.Size =
			UDim2.fromOffset(timerX, timerY), UDim2.fromOffset(math.max(0, width - timerX), 24)

		emitLabel.Visible = not narrow
		local icon = buttons.emit:FindFirstChild("EmitIcon") :: Frame
		icon.Position = UDim2.fromOffset(if narrow then 14 else 17, 14)

		local native = state.native
		name.Size = UDim2.fromOffset(math.max(0, width - (if narrow then 70 else 98)), 24)
		local active = state.hasTracks and state.previewable and not state.readOnly and not native
		Feedback.enabled(buttons.emit, active)
		Feedback.enabled(buttons.stop, state.stoppable == true)
		Feedback.enabled(buttons.replay, active or state.replay)

		buttons.emit:SetAttribute(
			"Hint",
			if not state.previewable
				then "Place a copy in Workspace to preview this effect."
				else if not state.hasTracks
					then state.reason or "Add a stream or a burst first"
					else if native
						then state.reason
							or "This stream uses Roblox Enabled and Rate. It is already controlled by Roblox."
						else if state.readOnly
							then "Unsupported spawn data is read-only."
							else "Emit from the beginning · Right-click: all in this "
								.. (state.parentLabel or "parent")
		)

		if active then
			Help.apply(buttons.emit, {
				title = "Emit",
				width = 260,
				paragraphs = {},
				rows = {
					{ combo = "Click", result = "Emit from the beginning" },
					{
						combo = Help.combo("emitParent", input.mouseSettings),
						result = "Emit all in this " .. (state.parentLabel or "parent"),
					},
				},
			})
		else
			Help.apply(buttons.emit, Help.fromText(buttons.emit:GetAttribute("Hint") :: string, "Emit"))
		end

		buttons.stop:SetAttribute(
			"Hint",
			if state.stoppable
				then "Stop the active PFX preview. Existing particles keep their Roblox lifetime."
				else if native
					then "Roblox Enabled and Rate control this independent stream."
					else if state.emitting
						then "Stop emission. Particles fade."
						else "Stop preview and cancel Replay. Existing particles keep their Roblox lifetime."
		)

		buttons.replay:SetAttribute(
			"Hint",
			if state.replay
				then "Turn off Loop"
				elseif native then state.reason or "Roblox Enabled and Rate control this independent stream."
				else "Replay this preview automatically"
		)

		Help.apply(buttons.stop, Help.fromText(buttons.stop:GetAttribute("Hint") :: string, "Stop"))
		Help.apply(buttons.replay, Help.fromText(buttons.replay:GetAttribute("Hint") :: string, "Loop"))

		Gui.paint(
			buttons.replay,
			"BackgroundColor3",
			if state.replay
				then Gui.tint("selection", Gui.colors.replay)
				else Gui.tint("segFill", Tokens.segFill)
		)

		Icons.color(
			buttons.replay:FindFirstChild("RepeatIcon") :: Frame,
			if state.replay then Gui.colors.accent else Gui.colors.text
		)

		return 54
	end

	local function setTimer(show: boolean, elapsed: number, state: string)
		timer.Visible = show
		local text = string.format("%.2f s", elapsed)

		local color = if state == "Fading"
			then Tokens.timerFade
			else if state == "Completed" or state == "Stopped"
				then Tokens.timerDone
				else Tokens.timerEmit

		if timer.Text ~= text then
			timer.Text = text
		end

		if timer.TextColor3 ~= color then
			timer.TextColor3 = color
		end
	end

	return {
		root = root,
		buttons = buttons,
		transport = transport,
		actions = handlers,
		name = name,
		timer = timer,
		playing = playing,
		render = render,
		setTimer = setTimer,
		paintGameCode = paintGameCode,
	}
end

return Header
