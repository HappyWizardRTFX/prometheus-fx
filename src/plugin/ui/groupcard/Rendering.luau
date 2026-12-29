--!strict
-- Draws the card.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Layout = require(script.Parent.Parent.GroupPreviewLayout)
local Tokens = require(script.Parent.Parent.DesignTokens).colors
local Light = require(script.Parent.Parent.ThemeTokens).light
local Playing = require(script.Parent.Parent.PreviewPlaying)
local Help = require(script.Parent.Parent.HelpContent)
local Feedback = require(script.Parent.Parent.ButtonFeedback)
local Context = require(script.Parent.Context)

local Rendering = {}

local stopLive = Gui.tint("buttonFill", Gui.colors.liveStop)

local nativeReason = "Native emission"

-- Creates render.
function Rendering.create(card: Context.Context)
	local ports = card.ports
	local root = card.root
	local viewport = card.viewport
	local playing = card.playing
	local title = card.title
	local count = card.count
	local buttons = card.buttons
	local timer = card.timer
	local problem = card.problem
	local message = card.message
	local rows = card.rows

	card.render = function()
		if not root.Visible or card.scope.destroyed or card.rendering then
			return
		end

		card.rendering = true
		local state = ports.state()
		card.readRows()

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
		local detailsHeight = if card.expanded and showProblem then #skipped * 34 else 0
		local text = if card.note ~= "" then card.note else state.message
		local showMessage = text ~= ""
		local editorH = card.renderEditors()
		local listHeight = if #rows > 0
			then #rows * Context.ROW_PITCH + editorH + (if card.overflow > 0 then 20 else 0)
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
			card.rendering = false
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
				card.emitFeedback.layout(UDim2.fromOffset(r.x, r.y), UDim2.fromOffset(r.w, r.h))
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

		Icons.color(card.stopIcon, if state.stoppable then Gui.colors.text else Gui.colors.dim)
		local soloOn, hasEligible = card.soloAllState()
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

		paintToggle(buttons.replay, card.loopStroke, card.loopIcon, state.replay)
		paintToggle(buttons.soloAll, card.soloAllStroke, card.soloAllIcon, soloOn)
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
			if stamp ~= card.timerStamp then
				card.timerStamp = stamp
				timer.Text = string.format("%.2f s", state.elapsed)
			end
		else
			card.timerStamp = nil
		end

		card.renderList(layout.mixer)
		problem.Visible = showProblem
		problem.Position, problem.Size =
			UDim2.fromOffset(layout.pad, layout.problemY), UDim2.fromOffset(layout.inner, 20)

		problem.Text = "Could not preview "
			.. tostring(#skipped)
			.. "  |  "
			.. (if card.expanded then "Hide details" else "Details")

		message.Visible = showMessage
		if message.Text ~= text then
			message.Text = text
		end

		message.Position, message.Size =
			UDim2.fromOffset(layout.pad, layout.detailsY), UDim2.fromOffset(layout.inner, 16)

		card.rebuild(if card.expanded then skipped else {})

		for i, row in card.detailRows do
			row.Position, row.Size =
				UDim2.fromOffset(layout.pad, layout.detailsY + (if showMessage then 20 else 0) + (i - 1) * 34),
				UDim2.fromOffset(layout.inner, 32)
		end

		card.rendering = false
	end
end

return Rendering
