--!strict
-- The gradient itself, its border and the time axis.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Viewport = require(script.Parent.Parent.Viewport)
local Gui = require(script.Parent.Parent.Gui)
local RampLayout = require(script.Parent.Parent.Parent.editor.ColorRampLayout)
local StopStrip = require(script.Parent.Parent.ColorStopStrip)
local Context = require(script.Parent.Context)

local Ramp = {}

-- Creates the page and the gradient.
function Ramp.create(editor: Context.Context)
	local scope = editor.scope

	local colorViewport = Gui.scroller(editor.parent, {
		Name = "ColorViewport",
		Size = UDim2.fromScale(1, 1),
		ScrollingDirection = Enum.ScrollingDirection.Y,
		ScrollBarThickness = 4,
		Visible = false,
	})

	local root = Gui.frame(colorViewport, {
		Name = "ColorGradient",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.tint("background", Gui.colors.background),
		Active = true,
		Visible = false,
	})
	editor.root = root

	editor.contentExtra = 0
	local function fitColor()
		local h = math.max(338 + editor.contentExtra, PanelScale.logicalSize(colorViewport).Y)
		colorViewport.CanvasSize = UDim2.fromOffset(0, h)
		root.Size = UDim2.new(1, if h > PanelScale.logicalSize(colorViewport).Y then -4 else 0, 0, h)
		colorViewport.Visible = root.Visible
	end
	editor.fitColor = fitColor

	scope:track(root:GetPropertyChangedSignal("Visible"):Connect(fitColor))
	scope:track(colorViewport:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitColor))
	fitColor()

	local rampInset = RampLayout.defaultInset
	editor.rampInset = rampInset
	local defaultBottom = RampLayout.defaultTop + RampLayout.defaultHeight
	editor.defaultBottom = defaultBottom
	local defaultPosition = UDim2.new(0.5, 0, 0, RampLayout.defaultTop)
	editor.defaultPosition = defaultPosition
	local defaultSize = UDim2.new(1, -2 * rampInset, 0, RampLayout.defaultHeight)
	editor.defaultSize = defaultSize
	editor.stopTop, editor.inspectorTop = defaultBottom, defaultBottom + 31

	local ramp = Gui.frame(root, {
		Name = "GradientRamp",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = defaultPosition,
		Size = defaultSize,
		BackgroundColor3 = Gui.tint("canvas", Gui.colors.canvas),
		Active = true,
	})
	editor.ramp = ramp
	require(script.Parent.Parent.Tooltip).gestures(ramp, "Ramp", "Color gradient", scope)

	Gui.corner(ramp, 8)
	ramp.ClipsDescendants = true

	-- Child gradient strips use rectangular clipping. Cover only the area outside
	-- the same 8px curve, keeping coincident RGB stops and the hit surface intact.
	local edge = Gui.frame(ramp, {
		Name = "RoundedEdge",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		Interactable = false,
		ZIndex = ramp.ZIndex + 1,
	})
	Gui.corner(edge, 8)

	local outer = Instance.new("UIStroke")
	outer.Name = "Outer"
	outer.BorderStrokePosition = Enum.BorderStrokePosition.Outer
	outer.Thickness = 8
	outer.Color = root.BackgroundColor3
	outer.Parent = edge
	scope:track(root:GetPropertyChangedSignal("BackgroundColor3"):Connect(function()
		outer.Color = root.BackgroundColor3
	end))

	local border = Gui.stroke(edge, Gui.tint("border", Gui.colors.border))
	border.BorderStrokePosition = Enum.BorderStrokePosition.Inner
	ramp:SetAttribute("PFXUserColor", true)
end

-- Creates the stops layer, the time axis and the starting state.
function Ramp.createAxis(editor: Context.Context)
	local scope = editor.scope
	local axisColor = editor.axisColor
	local root = editor.root
	local rampInset = editor.rampInset
	local ramp = editor.ramp

	local stopLayer = Gui.frame(root, {
		Name = "Stops",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.new(0.5, 0, 0, editor.stopTop),
		Size = UDim2.new(1, 20 - 2 * rampInset, 0, 26),
		BackgroundTransparency = 1,
		Active = true,
	})
	editor.stopLayer = stopLayer
	editor.stopStrip = StopStrip.new(stopLayer, ramp, scope)
	local timeLabels: { TextLabel } = {}
	editor.timeLabels = timeLabels

	local function defaultTick(t: number): UDim2
		return UDim2.new(t, math.round(rampInset * (1 - 2 * t)), 0, RampLayout.defaultTop - 19)
	end
	editor.defaultTick = defaultTick

	for i = 0, 10 do
		timeLabels[i + 1] = Gui.label(root, {
			Text = Gui.number(i / 10),
			AnchorPoint = Vector2.new(0.5, 0),
			Position = defaultTick(i / 10),
			Size = UDim2.fromOffset(28, 16),
			TextXAlignment = Enum.TextXAlignment.Center,
			TextSize = 10,
			TextColor3 = axisColor(),
		})
	end

	editor.axisInk = axisColor()

	local function fitTimeLabels()
		local stride = Viewport.timeLabelStride(PanelScale.logicalSize(ramp).X)

		for i, label in timeLabels do
			label.Visible = (i - 1) % stride == 0
		end
	end

	scope:track(ramp:GetPropertyChangedSignal("AbsoluteSize"):Connect(fitTimeLabels))
	fitTimeLabels()
	editor.markers = {}
	editor.markerPaint = {}
	editor.stopColors = {}
	editor.paintedSource = nil
	editor.segments = {}
	editor.closeShelf = function() end

	editor.actionGeneration = function()
		return 0
	end
end

return Ramp
