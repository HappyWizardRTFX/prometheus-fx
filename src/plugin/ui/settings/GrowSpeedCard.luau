--!strict
-- How fast the graph grows while a key is dragged past its edge.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Cards = require(script.Parent.Parent.SettingsCards)
local Tooltip = require(script.Parent.Parent.Tooltip)
local Input = require(script.Parent.Parent.InputAdapter)
local Numeric = require(script.Parent.Parent.NumericControl)
local Arithmetic = require(script.Parent.Parent.Parent.editor.Arithmetic)
local Draft = require(script.Parent.Parent.TextDraft)
local Context = require(script.Parent.Context)

local GrowSpeedCard = {}

-- Creates the slider and its number field.
function GrowSpeedCard.create(window: Context.Context)
	local growCard = window.card("Editor", "GrowSpeed", 34)
	window.growCard = growCard
	local growTitle = Cards.label(growCard, "How fast the graph grows", 2, 28)
	window.growTitle = growTitle
	growTitle.TextSize, growTitle.Size = 13, UDim2.new(0.45, -10, 0, 16)

	local growValue = Gui.textbox(
		growCard,
		{ Text = "0.1×", ClearTextOnFocus = false, BackgroundTransparency = 1, ZIndex = 97 }
	)
	window.growValue = growValue
	growValue.Name = "GrowValue"
	growValue.AnchorPoint = Vector2.new(1, 0)
	growValue.Position, growValue.Size, growValue.TextSize =
		UDim2.new(1, -10, 0, 6), UDim2.fromOffset(38, 20), 10
	growValue.TextXAlignment, growValue.Font = Enum.TextXAlignment.Right, Enum.Font.RobotoMono

	local slowIcon = Icons.mount(growCard, "GrowSlow", Gui.colors.muted, 16)
	slowIcon.Visible = false
	slowIcon.Position = UDim2.fromOffset(20, 40)

	local fastIcon = Icons.mount(growCard, "GrowFast", Gui.colors.muted, 16)
	fastIcon.Visible = false
	fastIcon.Position = UDim2.new(1, -20, 0, 40)

	local growTrack = Gui.frame(growCard, {
		Name = "GrowTrack",
		Position = UDim2.new(0.45, 0, 0, 16),
		Size = UDim2.new(0.55, -62, 0, 3),
		BackgroundColor3 = Gui.tint("border", Gui.colors.border),
		Interactable = false,
		ZIndex = 93,
	})
	window.growTrack = growTrack
	Gui.corner(growTrack, 2)

	local growFill = Gui.frame(growTrack, {
		Name = "GrowFill",
		Size = UDim2.fromScale(0, 1),
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		Interactable = false,
		ZIndex = 94,
	})
	window.growFill = growFill
	Gui.corner(growFill, 2)

	Gui.frame(growCard, {
		Name = "GrowDefaultTick",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.new(0.725, -31, 0, 18),
		Size = UDim2.fromOffset(2, 10),
		BackgroundColor3 = Gui.tint("secondaryInk", Gui.colors.dim),
		Interactable = false,
		ZIndex = 94,
	})

	local growKnob = Gui.frame(growCard, {
		Name = "GrowKnob",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Size = UDim2.fromOffset(10, 10),
		BackgroundColor3 = Gui.tint("knobSurface", Gui.colors.text),
		Interactable = false,
		ZIndex = 95,
	})
	window.growKnob = growKnob
	Gui.corner(growKnob, 8)

	local growHit = Gui.button(growCard, "", {
		Name = "GrowHit",
		Position = UDim2.new(0.45, 0, 0, 6),
		Size = UDim2.new(0.55, -56, 0, 24),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		ZIndex = 96,
	})
	window.growHit = growHit
	Tooltip.attach(
		growHit,
		"Grow speed — Click or drag to change how fast the graph expands.",
		window.scope
	)

	local growHelp = Cards.label(growCard, "only for Grow the graph", 18, 12)
	window.growHelp = growHelp
	growHelp.Size, growHelp.TextColor3 = UDim2.new(0.45, -10, 0, 12), Gui.colors.dim
	Cards.masterTextSize(growHelp, 11)
	Gui.textMinimum(growHelp, 3)

	local function growText(value: number): string
		return string.format("%.2g×", value)
	end
	window.growText = growText

	Cards.favoriteNumber({ growCard, growHit, growValue }, "GrowSpeed", "Grow speed", function()
		return window.prefs.growSpeed
	end, function(value)
		return window.invoke("GrowSpeed", value)
	end, growText)
end

-- Connects dragging and typing.
function GrowSpeedCard.connect(window: Context.Context)
	local scope = window.scope
	local prefs = window.prefs
	local action = window.action
	local input = window.input
	local invoke = window.invoke
	local toggle = window.toggle
	local growValue = window.growValue
	local growHit = window.growHit

	-- Drag updates the local preview. Releasing the pointer writes once.
	window.growBefore = nil
	window.growShown = nil

	local growDraftEditing = function(): boolean
		return false
	end

	local function renderGrow()
		local speed = window.growShown or prefs.growSpeed
		local fraction = math.log10(speed * 100) / 2
		window.growFill.Size = UDim2.fromScale(fraction, 1)
		window.growKnob.Position = UDim2.new(0.45 + 0.55 * fraction, -62 * fraction, 0, 18)

		if not growValue:IsFocused() and not growDraftEditing() then
			growValue.Text = window.growText(speed)
		end
	end
	window.renderGrow = renderGrow

	local growOwner = { closed = false, message = "", emit = renderGrow }
	local function growContext(): Draft.Context?
		return if window.frame.Visible and not scope.destroyed
			then { owner = growOwner, epoch = 0, revision = prefs.growSpeed, keyId = "GrowSpeed" }
			else nil
	end

	local growDraft = Draft.bind(growValue, scope, growContext, function(text)
		local n = Arithmetic.evaluate(text, prefs.growSpeed)
		return n ~= nil and n >= 0.01 and n <= 1 and action("GrowSpeed", n) ~= false
	end, function()
		return prefs.growSpeed
	end)
	window.growDraft = growDraft

	-- Native focus can clear before the draft handler consumes FocusLost.
	growDraftEditing = growDraft.editing
	growDraft.enableLive({
		read = function()
			return prefs.growSpeed
		end,

		clamp = function(n)
			return n
		end,

		begin = function()
			window.growBefore, window.growShown = prefs.growSpeed, prefs.growSpeed
			return true
		end,

		change = function(n)
			if n < 0.01 or n > 1 then
				return false
			end

			window.growShown = n
			action("PreviewGrowSpeed", n)
			renderGrow()

			return true
		end,

		finish = function(cancel)
			local before, shown = window.growBefore, window.growShown
			window.growBefore, window.growShown = nil, nil

			if not cancel and before == prefs.growSpeed and shown and shown ~= before then
				action("GrowSpeed", shown)
			end

			action("PreviewGrowSpeed", prefs.growSpeed)
			renderGrow()
		end,
	})

	local function growValuePress(event: InputObject)
		if not input then
			return
		end

		local resetPressed = Input.isButton(event, "Right")
		local selectText = not resetPressed
			and (
				input:matches("allText", event, nil, growValue)
				or (
					Input.isButton(event, "Left")
					and input:snapshot(event, nil, growValue).action == "double-click"
				)
			)

		if (not resetPressed and not selectText) or input:isBlocked(event, growValue) then
			return
		end

		input:blockPress(event)

		if resetPressed then
			growDraft.cancel()
			growValue:ReleaseFocus(false)
			invoke("ResetGrowSpeed", 0.1)

			-- A deferred FocusLost must keep the freshly rendered reset value.
			growDraft.capture()
		else
			Numeric.selectAll(growValue)
		end
	end
	window.growValuePress = growValuePress

	scope:track(growValue.InputBegan:Connect(growValuePress))

	local function growBegin(): boolean
		if scope.destroyed or window.growBefore ~= nil then
			return false
		end

		window.growBefore, window.growShown = prefs.growSpeed, prefs.growSpeed
		return true
	end

	local function growPreview(value: number): boolean
		if window.growBefore == nil then
			return false
		end

		window.growShown = value
		renderGrow()
		return true
	end

	local function growFinish(cancel: boolean)
		local before, value = window.growBefore, window.growShown
		window.growBefore, window.growShown = nil, nil

		if before == nil or scope.destroyed then
			return
		end

		if not cancel and value ~= nil and value ~= before then
			invoke("GrowSpeed", value)
		else
			renderGrow()
		end
	end

	local function growValueAt(x: number): number
		local width = math.max(1, PanelScale.logicalSize(window.growTrack, growHit).X)
		return 0.01 * 100 ^ math.clamp(x / width, 0, 1)
	end
	window.growValueAt = growValueAt

	local function growPress(event: InputObject)
		if
			not input
			or event.UserInputType ~= Enum.UserInputType.MouseButton1
			or input:isBlocked(event, growHit)
		then
			return
		end

		if input.wheel then
			input.wheel.finish(false)
		end

		input:finish(false)

		if not growBegin() then
			return
		end

		local function move(position: Vector2)
			if not growPreview(growValueAt(position.X)) then
				input:finish(true)
			end
		end

		input:begin(event, growHit, move, growFinish)
		move(input:position(growHit))
	end
	window.growPress = growPress

	scope:track(growHit.InputBegan:Connect(growPress))
	toggle("Editor", "ModeFeedback", "Ripple keys", "One soft ring, barely there", "SettingRipple")
	toggle("Editor", "Bump", "Bump at limits", "A short line flashes at the limit", "SettingBump")
end

return GrowSpeedCard
