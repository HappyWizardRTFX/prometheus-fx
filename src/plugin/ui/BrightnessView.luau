--!strict
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Tokens = require(script.Parent.DesignTokens)
local Scale = require(script.Parent.PanelScale)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Types = require(script.Parent.Parent.Shared.Types)
local Lighting = require(script.Parent.Parent.studio.ColorLighting)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Registry = require(script.Parent.Parent.editor.CommandRegistry)
local Arithmetic = require(script.Parent.Parent.editor.Arithmetic)
local Draft = require(script.Parent.TextDraft)
local Input = require(script.Parent.InputAdapter)
local Numeric = require(script.Parent.NumericControl)
local MasterPalette = require(script.Parent.MasterPalette)
local Assets = game:GetService("AssetService")

local View = {}

-- Darkens the graph and the presets while Light influence hides the brightness curve.
local function addNotice(view: any, graph: any, scope: Scope.Scope, change: (string, number) -> boolean)
	local graphShade = Gui.frame(graph.root, {
		Name = "LightingShade",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		BackgroundTransparency = 0.4,
		Interactable = false,
		Active = false,
		ZIndex = 15,
		Visible = false,
	})

	local presetShade = Gui.frame(view.toolbar, {
		Name = "PresetLightingShade",
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		BackgroundTransparency = 0.4,
		Interactable = false,
		Active = false,
		ZIndex = 11,
		Visible = false,
	})

	local banner = Gui.frame(graph.root, {
		Name = "LightingNotice",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, 24),
		Size = UDim2.new(1, -30, 0, 42),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		ZIndex = 16,
		Visible = false,
	})
	Gui.corner(banner, 6)

	Gui.label(banner, {
		Text = "Brightness curve needs Light influence 0",
		TextSize = 10,
		TextWrapped = true,
		Position = UDim2.fromOffset(8, 2),
		Size = UDim2.new(1, -76, 1, -4),
		ZIndex = 17,
	})

	local zero = Gui.button(banner, "Set to 0", {
		Name = "SetToZero",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -5, 0.5, 0),
		Size = UDim2.fromOffset(62, 28),
		TextSize = 10,
		ZIndex = 17,
	})
	Gui.corner(zero, 6)

	Registry.tag(zero, "Color.LightInfluence", 0)
	scope:track(zero.Activated:Connect(function()
		change("LightInfluence", 0)
	end))

	return graphShade, presetShade, banner, zero
end

-- Draws the colors with their brightness. Falls back to a gradient if images are unavailable.
local function createPainter(result: ImageLabel, scope: Scope.Scope)
	local imageSize = Vector2.new(512, 1)
	local pixels = buffer.create(imageSize.X * 4)
	local image: EditableImage? = nil
	local fallback: UIGradient? = nil

	scope:addCleanup(function()
		local created = image
		if created then
			result.ImageContent = Content.none
			image = nil
			created:Destroy()
		end
	end)

	local function paint(colors: { Types.ColorPoint })
		if not image and not fallback then
			local ok, created = pcall(function()
				return Assets:CreateEditableImage({ Size = imageSize })
			end)
			if ok and created then
				image = created
				result.ImageContent = Content.fromObject(created)
			else
				local gradient = Instance.new("UIGradient")
				gradient.Parent = result
				fallback = gradient
				result.BackgroundColor3 = Gui.colors.white
				result.BackgroundTransparency = 0
			end
		end

		if fallback then
			local keys = {}

			for i = 0, 19 do
				local t = i / 19
				table.insert(keys, ColorSequenceKeypoint.new(t, Gradient.rgb(Gradient.sample(colors, t))))
			end

			fallback.Color = ColorSequence.new(keys)
		elseif image then
			local interval = 1

			for x = 0, imageSize.X - 1 do
				local t = x / (imageSize.X - 1)
				while interval < #colors and colors[interval + 1].t <= t do
					interval += 1
				end

				local a, b = colors[interval], colors[math.min(interval + 1, #colors)]
				local u = if b.t > a.t then (t - a.t) / (b.t - a.t) else 0
				local r = math.clamp(math.round((a.r + (b.r - a.r) * u) * 255), 0, 255)
				local g = math.clamp(math.round((a.g + (b.g - a.g) * u) * 255), 0, 255)
				local b8 = math.clamp(math.round((a.b + (b.b - a.b) * u) * 255), 0, 255)
				buffer.writeu32(pixels, x * 4, r + 256 * g + 65536 * b8 + 0xff000000)
			end

			image:WritePixelsBuffer(Vector2.zero, imageSize, pixels)
		end
	end

	return paint
end

function View.new(
	view: any,
	graph: any,
	scope: Scope.Scope,
	input: Input.Input,
	choose: (string) -> boolean,
	change: (string, number) -> boolean,
	beginEmission: () -> Lighting.EmissionGesture?,
	preferences: any
)
	local mode = Gui.frame(view.toolbar, {
		Name = "ColorModes",
		Position = UDim2.fromOffset(7, 5),
		Size = UDim2.fromOffset(65, 30),
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 5,
	})
	local palette = MasterPalette.new(mode, preferences)
	local toggles: { [string]: TextButton } = {}

	local icons: { [string]: Frame } = {}

	for i, row in { { "Gradient", "ColorTab", "Gradient" }, { "Brightness", "CurveTab", "Brightness curve" } } do
		local id, kind, caption = row[1], row[2], row[3]
		local button = Gui.button(mode, "", {
			Name = id,
			Position = UDim2.fromOffset(3 + (i - 1) * 26, 4),
			Size = UDim2.fromOffset(24, 24),
			ZIndex = 6,
		})
		Gui.corner(button, 6)

		icons[id] = Icons.mount(button, kind, Gui.colors.muted, 16)
		toggles[id] = button
		Registry.tag(button, "Color.Mode", id)
		view.hint(button, caption)

		scope:track(button.Activated:Connect(function()
			choose(id)
		end))
	end

	local resultRow, lightingRow = view.brightnessResult :: Frame, view.brightnessLighting :: Frame
	local result = Instance.new("ImageLabel")
	result.Name, result.BorderSizePixel, result.BackgroundTransparency = "Result", 0, 1
	result.Size, result.Position = UDim2.new(1, -42, 0, 16), UDim2.fromOffset(34, 0)
	result.Interactable = false
	result:SetAttribute("PFXUserColor", true)
	result.Parent = resultRow

	Gui.corner(result, 5)

	local graphShade, presetShade, banner, zero = addNotice(view, graph, scope, change)

	Gui.label(lightingRow, {
		Text = "Lighting (whole emitter)",
		TextSize = 12,
		TextColor3 = Gui.colors.text,
		Position = UDim2.fromOffset(12, 0),
		Size = UDim2.new(1, -24, 0, 20),
	})

	local lightingLabels: { TextLabel } = {}

	for i, name in { "Light influence", "Light emission", "Peak brightness" } do
		lightingLabels[i] = Gui.label(lightingRow, {
			Text = name,
			TextSize = 10,
			TextMinimum = 3,
			TextColor3 = Gui.colors.muted,
			Position = UDim2.fromOffset(12, 20 + (i - 1) * 23),
			Size = UDim2.new(0.5, -12, 0, 21),
		})
	end

	local influence = {}

	for i = 0, 1 do
		local button = Gui.button(lightingRow, tostring(i), {
			Name = "LightInfluence" .. i,
			Position = UDim2.new(0.5 + 0.25 * i, 0, 0, 20),
			Size = UDim2.new(0.25, -6, 0, 21),
			TextSize = 11,
		})
		Gui.corner(button, 6)

		influence[i] = button
		Registry.tag(button, "Color.LightInfluence", i)

		scope:track(button.Activated:Connect(function()
			change("LightInfluence", i)
		end))
	end

	local emissionButtons = {}

	for i = 0, 1 do
		local button = Gui.button(lightingRow, tostring(i), {
			Name = "LightEmission" .. i,
			Position = UDim2.new(0.5 + 0.125 * i, 0, 0, 43),
			Size = UDim2.new(0.125, -6, 0, 21),
			TextSize = 11,
		})
		emissionButtons[i] = button

		Registry.tag(button, "Color.LightEmission", i)
		scope:track(button.Activated:Connect(function()
			change("LightEmission", i)
		end))
	end

	local emission = Gui.textbox(lightingRow, {
		Name = "LightEmission",
		Position = UDim2.new(0.75, 0, 0, 43),
		Size = UDim2.new(0.25, -6, 0, 21),
		TextSize = 11,
	})

	local peak = Gui.label(lightingRow, {
		Name = "PeakBrightness",
		Text = "1",
		TextSize = 11,
		Position = UDim2.new(0.5, 0, 0, 66),
		Size = UDim2.new(0.125, -6, 0, 21),
		TextXAlignment = Enum.TextXAlignment.Center,
	})

	local owner: Instance? = nil
	local editingSession: Session.Session? = nil
	local emissionRead: number? = nil
	local emissionGesture: Lighting.EmissionGesture? = nil

	local function context(): Draft.Context?
		local session = editingSession

		return if session
			then {
				owner = Draft.owner(session),
				epoch = session.epoch,
				revision = session.revision,
				keyId = "LightEmission",
			}
			else nil
	end

	local function clamp(value: number): number
		return math.clamp(value, 0, 1)
	end

	local draft = Draft.bind(emission, scope, context, function(text)
		local value = Arithmetic.evaluate(text, emissionRead)
		return value ~= nil and change("LightEmission", clamp(value))
	end, function()
		return emissionRead
	end)

	local function finishEmission(cancel: boolean)
		local gesture = emissionGesture
		emissionGesture = nil

		if gesture then
			gesture.finish(cancel)
		end
	end

	scope:addCleanup(function()
		finishEmission(true)
	end)

	local numeric = Numeric.attach(emission, input, scope, {
		read = function()
			return emissionRead
		end,

		step = function()
			return 0.01
		end,

		clamp = clamp,
		steps = { 1, 0.1, 0.01, 0.001 },
		initialStep = 0.01,
		context = context,

		beforeDrag = function()
			draft.cancel()
			emission:ReleaseFocus(false)
		end,

		begin = function()
			emissionGesture = beginEmission()
			return emissionGesture ~= nil
		end,

		change = function(value)
			if not emissionGesture or not emissionGesture.move(value) then
				return false
			end

			emissionRead = value

			if not emission:IsFocused() then
				emission.Text = Gui.number(value)
			end

			return true
		end,

		finish = finishEmission,
		wheel = {
			hoverColor = Gui.tint("selectedStroke", Gui.colors.accent),
			showBadge = false,

			steps = function()
				return { base = 0.01, shift = 0.1, ctrl = 0.001 }
			end,

			prepare = function()
				if emission:IsFocused() or draft.retain() then
					if not draft.commit() then
						return false
					end

					draft.cancel()
					emission:ReleaseFocus(false)
				end

				return true
			end,

			valid = function()
				return editingSession ~= nil and emissionGesture ~= nil
			end,
		},
	})

	draft.enableLive(numeric.options)
	local envelopeField = view.fields[3].box :: TextBox
	view.hints.register(
		envelopeField,
		(envelopeField:GetAttribute("Hint") :: string?) or envelopeField.Name,
		scope
	)

	local paint = createPainter(result, scope)
	local displayed: { Types.ColorPoint }? = nil
	local shown: any = nil
	local lastEpoch = -1
	local lastMode: boolean? = nil
	local lastTarget = false
	local lastTextInk, lastMutedInk = Gui.colors.text, Gui.colors.muted
	local lastPeak: number? = nil
	local lastArtifact: Types.CompiledArtifact? = nil
	local lastLocked = false
	local lastReadback: ColorSequence? = nil
	local function render(
		colorTab: boolean,
		brightness: boolean,
		target: Instance?,
		session: Session.Session?,
		model: Lighting.Controller?
	)
		if owner ~= target or (editingSession and (session ~= editingSession or not brightness)) then
			finishEmission(true)
			draft.cancel()
			emission:ReleaseFocus(false)
			owner = target
			shown, lastReadback, lastPeak = nil, nil, nil
		end

		editingSession = if brightness then session else nil
		mode.Visible = colorTab

		-- Only the Color tab without Brightness hides this shared field; never leave the flag set elsewhere.
		envelopeField:SetAttribute("HintSuppressed", if colorTab and not brightness then true else nil)
		local hasTarget = target ~= nil

		if colorTab then
			local textInk = palette.resolve("text", Gui.colors.text)
			local mutedInk = palette.resolve("muted", Gui.colors.muted)
			local changed = lastMode ~= brightness or lastTarget ~= hasTarget
			if changed or lastTextInk ~= textInk or lastMutedInk ~= mutedInk then
				lastMode, lastTarget, lastTextInk, lastMutedInk = brightness, hasTarget, textInk, mutedInk

				for id, button in toggles do
					local selected = (id == "Brightness") == brightness
					button.Active, button.Interactable = hasTarget, true
					button:SetAttribute("Disabled", not hasTarget)

					Gui.paint(
						button,
						"BackgroundColor3",
						if selected
							then Gui.tint("selection", Tokens.colors.selFill)
							else Gui.tint("buttonFill", Gui.colors.button)
					)

					Icons.color(icons[id], if selected then textInk else mutedInk)
				end
			end
		end

		local actual = if brightness and model then model.readLighting() else nil
		local locked = actual ~= nil and actual.influence > 0

		if not emissionGesture then
			emissionRead = if actual then actual.emission else nil
		end

		graphShade.Visible, banner.Visible = locked, locked
		presetShade.Visible = locked and view.templateRoot.Visible

		if locked then
			presetShade.Position, presetShade.Size = view.templateRoot.Position, view.templateRoot.Size
		end

		if locked or lastLocked then
			for _, button in view.templates do
				button.Active, button.Interactable = not locked, not locked
			end

			local more = view.overflow.presetsMore
			more.Active, more.Interactable = not locked, not locked

			if locked and not lastLocked then
				view.overflow.close()
			end
		end

		lastLocked = locked

		if not actual or not session or not model then
			shown, displayed = nil, nil
			return
		end

		for i, button in influence do
			Gui.paint(
				button,
				"BackgroundColor3",
				if actual.influence == i
					then Gui.tint("selection", Tokens.colors.selFill)
					else Gui.tint("buttonFill", Gui.colors.button)
			)
		end

		for i, button in emissionButtons do
			Gui.paint(
				button,
				"BackgroundColor3",
				if emissionRead == i
					then Gui.tint("selection", Tokens.colors.selFill)
					else Gui.tint("buttonFill", Gui.colors.button)
			)
		end

		emission.TextEditable = emission:GetAttribute("NumericCapture") ~= true
		if
			not emission:IsFocused()
			and not draft.editing()
			and not draft.retain()
			and not numeric.dragging
		then
			emission.Text = Gui.number(emissionRead or actual.emission)
		end

		if actual.brightness ~= lastPeak then
			lastPeak = actual.brightness
			peak.Text = Gui.number(actual.brightness)
		end

		local artifact = session.appliedArtifact
		if
			shown ~= session
			or lastEpoch ~= session.epoch
			or lastArtifact ~= artifact
			or lastReadback ~= actual.color
		then
			shown, lastEpoch, lastArtifact, lastReadback = session, session.epoch, artifact, actual.color

			local appliedColors: { Types.ColorPoint }? = if artifact and not locked
				then artifact.displayColors
				else nil

			local colors: { Types.ColorPoint }

			if appliedColors then
				colors = appliedColors
			else
				local baseline = if session.operation then session.operation.snapshot.exposure else nil
				local original = Gradient.points(model.original(baseline).source)
				colors = if not locked and model.baked() then model.appliedDisplay(original) else original
			end

			displayed = colors
			paint(colors)
		end

		local canvas = graph.canvas :: Frame
		local offset = Scale.logicalPosition(canvas, resultRow).X
		result.Position = UDim2.fromOffset(math.round(offset), 0)
		result.Size = UDim2.fromOffset(math.round(Scale.logicalSize(canvas).X), 16)
	end

	return {
		render = render,

		samples = function()
			return displayed
		end,

		buttons = toggles,
		result = result,
		peak = peak,
		emission = emission,
		emissionButtons = emissionButtons,
		lightingLabels = lightingLabels,
		emissionNumeric = numeric,
		emissionDraft = draft,

		typing = function()
			return emission:IsFocused()
		end,

		zero = zero,
	}
end

return View
