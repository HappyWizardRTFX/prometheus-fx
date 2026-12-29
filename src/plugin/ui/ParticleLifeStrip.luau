--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Styles = require(script.Parent.GraphStyle)
local Types = require(script.Parent.Parent.Shared.Types)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Samples = require(script.Parent.Parent.editor.LifeSamples)
local LifeRange = require(script.Parent.Parent.editor.LifeRange)
local Source = require(script.Parent.Parent.studio.ParticleLifeSource)
local Format = require(script.Parent.Parent.editor.NumberFormat)
local LifeTexture = require(script.Parent.LifeTexture)
local Viewport = require(script.Parent.Viewport)

type Timeline = { plot: Frame, bounds: Viewport.Bounds }

local Strip = {}
local sampleCenterY = 13
local stripHint = "See how particles change size, shape, color, and fade over their lifetime."
function Strip.new(
	root: Frame,
	scope: Scope.Scope,
	changed: (() -> ())?,
	hint: ((GuiObject, string) -> ())?,
	texturePort: LifeTexture.Port?
)
	root.ClipsDescendants = true

	-- First expansion can precede native layout. Author the visible state before render can return.
	Gui.paint(root, "BackgroundColor3", Gui.tint("canvas", Styles.A.canvas))
	local gutter = 4
	local empty = Gui.label(root, {
		Name = "Empty",
		Text = "",
		Position = UDim2.fromOffset(gutter, 0),
		Size = UDim2.new(1, -2 * gutter, 1, 0),
		TextSize = 10,
		Visible = false,
		TextXAlignment = Enum.TextXAlignment.Center,
	})

	local sampleViewport = Gui.frame(root, {
		Name = "SamplesViewport",
		Position = UDim2.fromOffset(gutter, 0),
		Size = UDim2.new(1, -2 * gutter, 1, 0),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Interactable = false,
	})

	local area = Gui.frame(sampleViewport, {
		Name = "Samples",
		BackgroundColor3 = Gui.tint("lifeSamples", Styles.A.canvas:Lerp(Gui.colors.black, 0.35)),
		Position = UDim2.fromOffset(0, 3),
		Size = UDim2.new(1, 0, 1, -6),
		BackgroundTransparency = 0,
	})

	if hint then
		hint(root, stripHint)
	end

	Gui.corner(area, 6)

	local axis = Gui.frame(area, {
		Name = "TimeAxis",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
	})

	local cells: { any } = {}

	for i = 1, 13 do
		local cell = Gui.frame(axis, {
			Name = "Age" .. i,
			Visible = false,
			Size = UDim2.fromScale(1 / 7, 1),
			BackgroundTransparency = 1,
		})

		local hit = Gui.frame(cell, {
			Name = "SampleInfo",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			ZIndex = 8,
		})

		local clip = Gui.frame(cell, {
			Name = "TextureClip",
			Size = UDim2.fromOffset(16, 16),
			Position = UDim2.new(0.5, 0, 0, sampleCenterY),
			AnchorPoint = Vector2.new(0.5, 0.5),
			BackgroundTransparency = 1,
			ClipsDescendants = true,
			Interactable = false,
			ZIndex = 6,
			Visible = false,
		})

		local image = Instance.new("ImageLabel")
		image.Name, image.BackgroundTransparency, image.ScaleType, image.Interactable, image.ZIndex =
			"Texture", 1, Enum.ScaleType.Stretch, false, 6
		image.Size = UDim2.fromScale(1, 1)
		image:SetAttribute("PFXUserColor", true)
		image.Parent = clip

		if hint then
			hint(hit, "Particle life")
		end

		local function particle(name: string)
			local object = Gui.frame(cell, {
				Name = name,
				Visible = false,
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.new(0.5, 0, 0, sampleCenterY),
				Size = UDim2.fromOffset(16, 16),
				Interactable = false,
				ZIndex = 5,
			})
			object:SetAttribute("PFXUserColor", true)

			Gui.corner(object, 12)
			return object
		end

		local center, lower, upper = particle("Center"), particle("Lower"), particle("Upper")
		center.ZIndex = 6

		local lowStroke, highStroke =
			Gui.stroke(lower, Gui.tint("accent", Gui.colors.accent, nil, true)),
			Gui.stroke(upper, Gui.tint("accent", Gui.colors.accent, nil, true))
		lowStroke.Transparency, highStroke.Transparency = 0.55, 0.15

		local label = Gui.label(sampleViewport, {
			Name = "Value",
			Text = "",
			Position = UDim2.new(0, gutter, 1, -16),
			Size = UDim2.new(1, 0, 0, 12),
			TextSize = 10,
			TextMinimum = 3,
			TextXAlignment = Enum.TextXAlignment.Center,
			Interactable = false,
		})
		label:SetAttribute("PFXGraphSampleDigit", true)

		local limited = Gui.label(cell, {
			Name = "Limited",
			Text = "!",
			Position = UDim2.new(0.5, 9, 0, 0),
			Size = UDim2.fromOffset(6, 8),
			TextSize = 10,
			TextColor3 = Gui.colors.curve,
			Visible = false,
			Interactable = false,
			ZIndex = 7,
		})

		cells[i] = {
			root = cell,
			center = center,
			lower = lower,
			upper = upper,
			lowStroke = lowStroke,
			highStroke = highStroke,
			label = label,
			limited = limited,
			hit = hit,
			clip = clip,
			image = image,
		}
	end

	local lastSource: Types.ValueSource? = nil
	local lastNative: Types.NativeSnapshot? = nil
	local inputs: Samples.Inputs? = nil
	local lastInputs: Samples.Inputs? = nil
	local inputsDirty = true
	local active = true
	local target: Instance? = nil
	local watchScope: Scope.Scope? = nil
	local generation = 0
	local lastStyle: Styles.Style? = nil

	local lastWidth, lastProperty = -1, ""
	local model: Samples.Model? = nil
	local bounds: Samples.Bounds = { value = LifeRange.new(), envelope = LifeRange.new() }
	local renders = 0
	local render: (Session.Session?, Styles.Style, Instance?, Timeline?, { Types.ColorPoint }?) -> ()
	local current: Session.Session? = nil
	local currentTimeline: Timeline? = nil
	local followedPlot: Frame? = nil
	local followPlot: (Frame) -> ()
	local currentSwatch: { Types.ColorPoint }? = nil
	local lastSwatch: { Types.ColorPoint }? = nil
	local lastAxisLeft, lastAxisWidth = -1, -1

	local currentStyle = Styles.A
	local textureEnabled, appearanceDirty = false, true
	local textureAddress, textureColumns = "", 1 :: number?

	local texture = LifeTexture.new(cells[1].image, scope, function()
		appearanceDirty = true

		if changed then
			changed()
		end
	end, texturePort)

	local appearanceScope: Scope.Scope? = nil
	local function unwatchAppearance(keepTexture: boolean?)
		if appearanceScope then
			appearanceScope:destroy()
			appearanceScope = nil
		end

		if not keepTexture then
			texture.set("", 1)
			textureAddress, textureColumns = "", 1
		end

		appearanceDirty = true
	end

	local function unwatch(keepTexture: boolean?)
		generation += 1
		unwatchAppearance(keepTexture)

		if watchScope then
			watchScope:destroy()
			watchScope = nil
		end
	end

	scope:addCleanup(function()
		active = false
		unwatch()
		target = nil
		current = nil
		inputs = nil
	end)

	local function watch()
		local watched = target
		if not watched or watchScope then
			return
		end

		local watcher = Scope.new()
		watchScope = watcher
		local epoch = generation

		for _, property in Source.properties do
			watcher:track(watched:GetPropertyChangedSignal(property):Connect(function()
				if scope.destroyed or not active or epoch ~= generation or watched ~= target then
					return
				end

				-- The selected property's Session already owns its native preview
				-- notifications; only the other inputs need a fresh snapshot.
				local editedProperty = if current then current.definition.property else nil
				if
					current
					and not current.readonly
					and (
						editedProperty == property or (editedProperty == "Brightness" and property == "Color")
					)
				then
					return
				end

				inputsDirty = true

				if changed then
					changed()
				end
			end))
		end

		watcher:track(watched.AncestryChanged:Connect(function()
			if not scope.destroyed and active and epoch == generation then
				inputsDirty = true

				if changed then
					changed()
				end
			end
		end))
	end

	local function watchAppearance()
		if not target or not textureEnabled then
			if appearanceScope or textureAddress ~= "" then
				unwatchAppearance()
			end

			return
		end

		local watched = target

		if not appearanceScope then
			local watcher = Scope.new()
			appearanceScope = watcher
			local epoch = generation

			for _, property in Source.appearanceProperties do
				watcher:track(watched:GetPropertyChangedSignal(property):Connect(function()
					if active and not scope.destroyed and epoch == generation and target == watched then
						appearanceDirty = true

						if changed then
							changed()
						end
					end
				end))
			end
		end

		if appearanceDirty then
			textureAddress, textureColumns = Source.appearance(watched)
			texture.set(textureAddress, textureColumns)
		end
	end

	render = function(
		s: Session.Session?,
		style: Styles.Style,
		instance: Instance?,
		timeline: Timeline?,
		swatch: { Types.ColorPoint }?
	)
		current, currentStyle, currentTimeline, currentSwatch = s, style, timeline, swatch
		local nextTarget = if instance and Source.accepts(instance) then instance else nil
		if nextTarget ~= target then
			-- The asset is keyed by address and layout, independently of the emitter.
			-- Keep a live request/image across selection; set() replaces it if either key changed.
			local load = texture.state()
			unwatch(
				active and textureEnabled and nextTarget ~= nil and (load == "Loading" or load == "Loaded")
			)

			target = nextTarget
			inputsDirty = true
			inputs = nil
		end

		if
			not active
			or not root.Visible
			or PanelScale.logicalSize(root).X <= 0
			or PanelScale.logicalSize(root).Y <= 0
		then
			return
		end

		watch()
		watchAppearance()

		if timeline then
			followPlot(timeline.plot)
		end

		local source = if s and not s.deleted and not s.closed then s:view().source else nil
		local native = if s and s.readonly then s.expected.native else nil
		local width, property = PanelScale.logicalSize(root).X, if s then s.definition.property else ""
		local clipWidth = math.max(1, width - 2 * gutter)
		local axisLeft, axisWidth = gutter, clipWidth

		if timeline then
			local plotSize = PanelScale.logicalSize(timeline.plot)
			local plotLeft = PanelScale.logicalPosition(timeline.plot, root).X
			local first = Viewport.project(timeline.bounds, plotSize, 0, 0).X
			local last = Viewport.project(timeline.bounds, plotSize, 1, 0).X
			axisLeft, axisWidth = plotLeft + first, math.max(0, last - first)
		end

		if inputsDirty or property ~= lastProperty then
			inputs = if target and target:IsDescendantOf(game) then Source.capture(target) else nil
			inputsDirty = false
		end

		if
			source == lastSource
			and native == lastNative
			and width == lastWidth
			and style == lastStyle
			and property == lastProperty
			and inputs == lastInputs
			and swatch == lastSwatch
			and not appearanceDirty
			and axisLeft == lastAxisLeft
			and axisWidth == lastAxisWidth
		then
			return
		end

		lastSource, lastNative, lastWidth, lastStyle, lastProperty = source, native, width, style, property
		lastAxisLeft, lastAxisWidth = axisLeft, axisWidth

		-- The strip surface spans the panel. Only the age axis follows the
		-- scalar plot, including its pan and zoom.
		local localLeft = axisLeft - gutter
		axis.Position = UDim2.fromScale(localLeft / clipWidth, 0)
		axis.Size = UDim2.fromScale(axisWidth / clipWidth, 1)
		lastInputs, lastSwatch = inputs, swatch
		appearanceDirty = false
		renders += 1

		local digitColor =
			style.axisValue:Lerp(if style.id == "Light" then style.point else Gui.colors.text, 0.5)

		local digitTransparency = 0.625
		Gui.paint(
			root,
			"BackgroundColor3",
			Gui.tint("canvas", style.canvas, {
				{ color = style.axisTime, minimum = 4.5 },
				{ color = style.axisValue, minimum = 4.5 },
				{ color = digitColor, minimum = 3, transparency = digitTransparency },
			})
		)

		empty.TextColor3 = style.axisValue
		Gui.paint(
			area,
			"BackgroundColor3",
			Gui.tint(
				"lifeSamples",
				style.canvas:Lerp(Gui.colors.black, if style.id == "Light" then 0.08 else 0.35),
				{ { color = style.axisValue, minimum = 3 } }
			)
		)

		root:SetAttribute(
			"Hint",
			stripHint .. (if texture.state() == "Fallback" then " Texture can't be shown here." else "")
		)

		model = if source and inputs
			then Samples.combine(source, property, width, inputs, native, bounds)
			else nil
		empty.Visible = not model or model.error ~= nil

		-- With no emitter the graph's own empty state already says "Select an emitter".
		empty.Text = if not model then "" else model.error or "Size is zero"
		local textured = textureEnabled and texture.state() == "Loaded"
		local schematic = not textureEnabled or texture.state() == "Fallback" or texture.state() == "Off"
		local brightness = if source and property == "Brightness" then source.channels.value else nil

		for i, cell in cells do
			local sample = if model then model.samples[i] else nil
			cell.root.Visible = sample ~= nil and not empty.Visible
			cell.label.Visible = cell.root.Visible and property ~= "Color"

			if not sample or not model then
				continue
			end

			local fraction, span, centerFraction = (i - 1) / #model.samples, 1 / #model.samples, 0.5

			if timeline then
				local left = if i == 1 then 0 else (model.samples[i - 1].t + sample.t) / 2
				local right = if i == #model.samples then 1 else (sample.t + model.samples[i + 1].t) / 2
				fraction, span = left, right - left
				centerFraction = (sample.t - left) / math.max(1e-12, span)
			end

			cell.root.Position = UDim2.fromScale(fraction, 0)
			cell.root.Size = UDim2.fromScale(span, 1)
			local labelWidth = axisWidth / #model.samples
			local labelLeft = if timeline then axisWidth * sample.t - labelWidth / 2 else axisWidth * fraction
			cell.label.Position = UDim2.new((localLeft + labelLeft) / math.max(1, clipWidth), 0, 1, -16)
			cell.label.Size = UDim2.new(labelWidth / math.max(1, clipWidth), 0, 0, 12)
			cell.center.Position = UDim2.new(centerFraction, 0, 0, sampleCenterY)
			cell.clip.Position = cell.center.Position
			cell.limited.Position = UDim2.new(centerFraction, 9, 0, 0)

			if swatch then
				sample.color = Gradient.rgb(Gradient.sample(swatch, sample.t))
			end

			cell.center.BackgroundColor3 = sample.color
			cell.center.BackgroundTransparency = sample.alpha
			cell.center.Size = UDim2.fromOffset(sample.width, sample.height)
			cell.center.Visible = schematic
			cell.clip.Visible = textured
			cell.clip.Size = cell.center.Size
			cell.image.Image = if textureEnabled
					and texture.state() ~= "Off"
					and not string.find(string.lower(textureAddress), "rbxtemp", 1, true)
				then textureAddress
				else ""
			cell.image.Size = UDim2.fromScale(textureColumns or 1, textureColumns or 1)
			cell.image.ImageColor3, cell.image.ImageTransparency = sample.color, sample.alpha
			cell.lower.Size, cell.upper.Size =
				UDim2.fromOffset(sample.lowerWidth, sample.lowerHeight),
				UDim2.fromOffset(sample.upperWidth, sample.upperHeight)
			cell.lower.BackgroundTransparency, cell.upper.BackgroundTransparency = 1, 1
			cell.lower.BackgroundColor3, cell.upper.BackgroundColor3 = sample.color, sample.color
			cell.lowStroke.Enabled, cell.highStroke.Enabled = true, true
			cell.lowStroke.Color, cell.highStroke.Color = sample.color, sample.color
			cell.lowStroke.Transparency = 0.55 + 0.45 * sample.lowerAlpha
			cell.highStroke.Transparency = 0.15 + 0.85 * sample.upperAlpha
			cell.lower.Visible = schematic and sample.hasEnvelope == true and sample.lowerAlpha < 1
			cell.upper.Visible = schematic and sample.hasEnvelope == true and sample.upperAlpha < 1
			cell.lower.Position = cell.center.Position
			cell.upper.Position = cell.center.Position
			cell.limited.Visible = sample.limited

			local value = if brightness
				then math.max(0, Curve.evaluate(brightness, sample.t))
				elseif property == "Transparency" then sample.transparency
				elseif property == "Squash" then sample.particleSquash
				else sample.particleSize

			cell.label.TextColor3 = digitColor
			cell.label.TextTransparency = digitTransparency
			cell.label.Text = Format.short(value or 0)
			cell.hit:SetAttribute(
				"Hint",
				"Age "
					.. Format.short(sample.t)
					.. " - "
					.. property
					.. (
						if property == "Color"
							then " #" .. sample.color:ToHex()
							else " " .. Format.short(value or 0)
					)
			)

			cell.root:SetAttribute("Age", sample.t)
			cell.root:SetAttribute("Size", sample.particleSize)
			cell.root:SetAttribute("Transparency", sample.transparency)
			cell.root:SetAttribute("Squash", sample.particleSquash)
		end
	end

	local function redraw()
		if not scope.destroyed then
			render(current, currentStyle, target, currentTimeline, currentSwatch)
		end
	end

	-- The plot above the strip is placed last. Its report comes before the frame is shown, so the
	-- strip is drawn right then and moves together with the graph.
	followPlot = function(plot: Frame)
		if plot ~= followedPlot then
			followedPlot = plot
			scope:track(plot:GetPropertyChangedSignal("AbsoluteSize"):Connect(redraw))
		end
	end

	-- The strip learns its own size before the plot has moved. The later drawing is for the
	-- steps that leave the plot alone; after all others it finds nothing to change.
	-- The Color page has no plot, so nothing needs to be waited for there.
	local queued = false
	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if not currentTimeline then
			redraw()
			return
		end

		if queued then
			return
		end

		queued = true
		task.defer(function()
			queued = false
			redraw()
		end)
	end))

	return {
		root = root,
		area = area,
		cells = cells,
		empty = empty,
		render = render,

		setActive = function(value: boolean)
			if active ~= value then
				active = value
				inputsDirty = true

				if not active then
					unwatch()
				end
			end
		end,

		setTexture = function(value: boolean)
			if textureEnabled ~= value then
				textureEnabled = value
				appearanceDirty = true

				if not value then
					unwatchAppearance()
				end
			end
		end,

		textureState = texture.state,

		getModel = function()
			return model
		end,

		getRenderCount = function()
			return renders
		end,

		getConnectionCount = function()
			return (if watchScope then watchScope:connectedCount() else 0)
				+ (if appearanceScope then appearanceScope:connectedCount() else 0)
		end,
	}
end

return Strip
