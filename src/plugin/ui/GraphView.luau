--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local PanelScale = require(script.Parent.PanelScale)
local ValueRange = require(script.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Stats = require(script.Parent.Parent.Shared.curves.CurveStats)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Viewport = require(script.Parent.Viewport)
local Styles = require(script.Parent.GraphStyle)
local Presentation = require(script.Parent.GraphPresentation)
local Markers = require(script.Parent.GraphMarkers)
local ClassicGrid = require(script.Parent.ClassicGrid)
local CurveGrid = require(script.Parent.CurveGrid)
local Palette = require(script.Parent.StudioPalette)
local Tint = require(script.Parent.Parent.editor.ThemeTint)
local TextService = game:GetService("TextService")
local Placement = require(script.Parent.HandlePlacement)
local Geometry = require(script.Parent.GraphGeometry)
local GeometryWork = require(script.Parent.GeometryWork)
local Renderer = require(script.Parent.PathRenderer)
local NativeView = require(script.Parent.NativeScalarView)
local TangentDrag = require(script.Parent.Parent.editor.TangentDrag)
local AxisDrag = require(script.Parent.Parent.editor.AxisDrag)
local KeyLevelMagnet = require(script.Parent.Parent.editor.KeyLevelMagnet)
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local KeyLevelGuide = require(script.Parent.KeyLevelGuide)
local Edits = require(script.Parent.Parent.editor.SelectionEdits)
local EdgeDrag = require(script.Parent.EdgeDrag)
local Bump = require(script.Parent.LimitFeedback)
local EnvelopeConstraint = require(script.Parent.Parent.editor.EnvelopeConstraint)
local Space = require(script.Parent.GraphSpace)
local Tokens = require(script.Parent.DesignTokens)
local Framing = require(script.Parent.CurveFraming)
local Movement = require(script.Parent.Parent.editor.KeyMovement)
local Commands = require(script.Parent.Parent.editor.Commands)
local HandleTips = require(script.Parent.HandleTips)
local EnvelopeWhisker = require(script.Parent.EnvelopeWhisker)
local canvasRight, canvasTop = 12, 24
local canvasBottom = require(script.Parent.PanelLayout).graphBottom
local plotInset, axisGap = 8, 4
local Graph = {}
Graph.__index = Graph
type GridItem = { line: Frame, label: TextLabel }
type Extent = { bottom: number, top: number }
export type Graph = typeof(setmetatable(
	{} :: {
		root: Frame,
		canvas: Frame,
		plot: Frame,
		captureSize: Vector2?,
		edgeMarker: Frame,
		edgeBadge: Frame,
		edgeLabel: TextLabel,
		input: Input.Input,
		scope: Scope.Scope,
		newKeyOptions: (() -> (Types.NewKeyShape, boolean))?,
		session: Session.Session?,
		bounds: Viewport.Bounds,
		viewProperty: string?,
		style: Styles.Style,
		markers: { Frame },
		markerVisuals: { Frame },
		limitVisual: GuiObject?,
		markerStrokes: { UIStroke },
		markerPainter: Markers.Controller?,
		hoveredId: string?,
		renderer: Renderer.Renderer,
		xGrid: { GridItem },
		yGrid: { GridItem },
		minor: { Frame },
		guide: { Frame },
		gridDirty: boolean,
		classicGrid: any,
		classicGridUnavailable: boolean,
		handles: { Frame },
		handleLines: { Frame },
		envelopeWhiskers: { EnvelopeWhisker.Controller },
		handleVisuals: { Frame },
		handleTips: HandleTips.Controller?,
		bump: Bump.Controller,
		levelGuide: typeof(KeyLevelGuide.new(nil :: any)),
		extraLevelGuides: { typeof(KeyLevelGuide.new(nil :: any)) },
		mouseSettings: { [string]: string }?,
		bumpAtLimits: boolean,
		lastConstraint: EnvelopeConstraint.Result?,
		lastConstraintWork: boolean,
		pendingBounds: { owner: Session.Session, epoch: number, bounds: Viewport.Bounds }?,
		pendingLimit: {
			owner: Session.Session,
			epoch: number,
			document: Types.Document,
			ids: { [string]: boolean },
			delta: number,
			increasing: boolean,
			visual: GuiObject?,
		}?,
		handleData: {
			{
				kind: string,
				t: number,
				value: number,
				side: string,
				slope: number?,
				displaced: boolean?,
			}
		},
		box: Frame,
		snap: boolean,
		snapStep: number,
		lineValue: number?,
		crossing: boolean,
		autoFit: boolean,
		autoShrink: boolean,
		edgeBehavior: string,
		growSpeed: number,
		gestureView: Viewport.Bounds?,
		keyDrag: boolean,
		dragValues: boolean,
		pendingPulse: { owner: Session.Session, documentId: string, ids: { [string]: boolean } }?,
		dragId: string?,
		tangentDisplay: { keyId: string, side: string, length: number }?,
		badges: { TextLabel },
		badgeLayoutKey: string,
		badgeExtent: Vector2,
		lastClick: number,
		lastPoint: Vector2,
		lastPicked: string?,
		lastPickAt: number,
		lastPickPoint: Vector2,
		prepared: number,
		onEnd: ((boolean?) -> ())?,
		onMenu: ((Vector2, InputObject) -> ())?,
		geometry: Geometry.Result?,
		geometrySource: Types.ValueSource?,
		geometryNative: Types.NativeSnapshot?,
		geometryBounds: Viewport.Bounds?,
		geometrySize: Vector2,
		geometryRevision: number,
		geometryKeep: boolean?,
		rangeGestureSource: Types.ValueSource?,
		rangeBaseline: { ValueRange.Contact }?,
		rangeBump: boolean?,
		geometryWork: {
			worker: GeometryWork.Work,
			epoch: number,
			source: Types.ValueSource?,
			native: Types.NativeSnapshot?,
			bounds: Viewport.Bounds,
			size: Vector2,
			revision: number,
			keep: boolean?,
			owner: Session.Session?,
		}?,
		paintStyle: Styles.Style?,
		editBefore: Stats.Extent?,
		editFocus: Extent?,
	},
	Graph
))
local function contactTime(self: Graph, time: number): number
	if self.dragId and self.session and self.input.active then
		for _, key in self.session:view().source.channels.value.keys do
			if key.id == self.dragId then
				return key.t
			end
		end
	end
	return time
end
local function segment(line: Frame, a: Vector2, b: Vector2, color: Color3, thickness: number)
	local d = b - a
	line.Visible = d.Magnitude > 0.01
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
	line.Size = UDim2.fromOffset(d.Magnitude, thickness)
	line.Rotation = math.deg(math.atan2(d.Y, d.X))
	line.BackgroundColor3 = color
end
local function modifier(self: Graph): boolean
	local m = self.input.modifiers
	return MouseGestures.held("toggleKey", self.mouseSettings, m)
		or MouseGestures.held("multiKey", self.mouseSettings, m)
end
local function promotePendingBounds(self: Graph)
	local s = self.session
	local staged = self.pendingBounds
	if staged and (not s or not s.constraintWork) then
		self.pendingBounds = nil
		if s and staged.owner == s and staged.epoch == s.epoch and not s.closed and not s.deleted then
			self.bounds = staged.bounds
			self.gridDirty = true
		end
	end
end
function Graph.new(
	parent: Frame,
	input: Input.Input,
	scope: Scope.Scope,
	newKeyOptions: (() -> (Types.NewKeyShape, boolean))?
): Graph
	local root = Gui.frame(parent, { BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1) })
	local canvas = Gui.frame(root, {
		Name = "Canvas",
		BackgroundColor3 = Styles.A.canvas,
		Active = true,
		ClipsDescendants = true,
		Position = UDim2.fromOffset(34, canvasTop),
		Size = UDim2.fromOffset(0, 0),
	})
	Gui.stroke(canvas, Gui.tint("border", Gui.colors.border))
	canvas:SetAttribute("PFXWheelOwner", "Graph")
	canvas:SetAttribute("PFXGraphCanvas", true)
	local plot = Gui.frame(canvas, {
		Name = "Plot",
		Position = UDim2.fromOffset(8, 8),
		Size = UDim2.new(1, -16, 1, -16),
		BackgroundTransparency = 1,
		ClipsDescendants = false,
		Active = false,
	})
	local edgeMarker = Gui.frame(canvas, {
		Name = "OffscreenKey",
		Size = UDim2.fromOffset(10, 10),
		Rotation = 45,
		AnchorPoint = Vector2.new(0.5, 0.5),
		Interactable = false,
		Visible = false,
		ZIndex = 10,
	})
	local edgeBadge = Gui.frame(canvas, {
		Name = "EdgeValueBadge",
		Size = UDim2.fromOffset(0, 14),
		AutomaticSize = Enum.AutomaticSize.X,
		Interactable = false,
		Visible = false,
		ZIndex = 11,
	})
	Gui.corner(edgeBadge, 7)
	Gui.stroke(edgeBadge, Styles.A.selected)
	local padding = Instance.new("UIPadding")
	padding.PaddingLeft, padding.PaddingRight = UDim.new(0, 5), UDim.new(0, 5)
	padding.Parent = edgeBadge
	local edgeLabel = Gui.label(edgeBadge, {
		Name = "Text",
		Size = UDim2.fromOffset(0, 14),
		AutomaticSize = Enum.AutomaticSize.X,
		TextSize = 10,
		Font = Enum.Font.Gotham,
		TextColor3 = Tokens.colors.badgeText,
		ZIndex = 12,
	})
	local box = Gui.frame(
		plot,
		{ BackgroundColor3 = Styles.A.selected, BackgroundTransparency = 0.8, ZIndex = 8, Visible = false }
	)
	Gui.stroke(box, Styles.A.selected)
	local self: Graph = setmetatable({
		root = root,
		canvas = canvas,
		plot = plot,
		captureSize = nil,
		edgeMarker = edgeMarker,
		edgeBadge = edgeBadge,
		edgeLabel = edgeLabel,
		input = input,
		scope = scope,
		session = nil,
		bounds = { left = -0.05, right = 1.05, bottom = -0.2, top = 3.2 },
		style = Styles.A,
		newKeyOptions = newKeyOptions,
		markers = {},
		markerVisuals = {},
		limitVisual = nil,
		markerStrokes = {},
		markerPainter = nil,
		hoveredId = nil,
		renderer = Renderer.new(plot, canvas, Vector2.new(plotInset, plotInset)),
		xGrid = {},
		yGrid = {},
		minor = {},
		guide = {},
		gridDirty = true,
		classicGrid = nil,
		classicGridUnavailable = false,
		handles = {},
		handleLines = {},
		envelopeWhiskers = {},
		handleVisuals = {},
		handleTips = nil,
		bump = Bump.new(plot),
		levelGuide = KeyLevelGuide.new(plot),
		extraLevelGuides = {},
		bumpAtLimits = true,
		lastConstraint = nil,
		lastConstraintWork = false,
		pendingBounds = nil,
		pendingLimit = nil,
		handleData = {},
		box = box,
		snap = false,
		snapStep = Preferences.snapStepDefault,
		crossing = true,
		autoFit = true,
		autoShrink = true,
		edgeBehavior = "Grow",
		growSpeed = 0.1,
		gestureView = nil,
		keyDrag = false,
		dragValues = false,
		pendingPulse = nil,
		dragId = nil,
		badges = {},
		badgeLayoutKey = "",
		badgeExtent = Vector2.new(58, 20),
		lastClick = 0,
		lastPoint = Vector2.zero,
		lastPicked = nil,
		lastPickAt = 0,
		lastPickPoint = Vector2.zero,
		prepared = 0,
		onEnd = nil,
		onMenu = nil,
		geometry = nil,
		geometrySource = nil,
		geometryBounds = nil,
		geometrySize = Vector2.zero,
		geometryRevision = -1,
		paintStyle = nil,
		editBefore = nil,
		editFocus = nil,
	}, Graph)
	scope:addCleanup(function()
		self:cancelGeometry()
		self.renderer:close()
		if self.classicGrid then
			self.classicGrid.close()
			self.classicGrid = nil
		end
	end)
	scope:track(root.Destroying:Connect(function()
		self.renderer.feedback.stop()
		self.bump.stop()
	end))
	for i = 1, 2 do
		table.insert(
			self.badges,
			Gui.label(plot, {
				Name = if i == 1 then "DragTime" else "DragValue",
				Text = "",
				Visible = false,
				Size = UDim2.fromOffset(58, 20),
				BackgroundTransparency = 0.1,
				Font = Enum.Font.RobotoMono,
				TextTruncate = Enum.TextTruncate.None,
				BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
				TextColor3 = if i == 1 then Gui.colors.blue else Gui.colors.curve,
				TextXAlignment = Enum.TextXAlignment.Center,
				ZIndex = 12,
			})
		)
		Gui.corner(self.badges[i], 2)
		Gui.stroke(self.badges[i], Gui.tint("border", Gui.colors.border))
	end
	for _ = 1, 24 do
		table.insert(self.xGrid, {
			line = Gui.frame(canvas, { ZIndex = 1 }),
			label = Gui.label(root, { TextSize = 10, Size = UDim2.fromOffset(62, 18) }),
		})
		table.insert(self.yGrid, {
			line = Gui.frame(canvas, { ZIndex = 1 }),
			label = Gui.label(
				root,
				{ TextSize = 10, TextXAlignment = Enum.TextXAlignment.Right, Size = UDim2.fromOffset(46, 18) }
			),
		})
	end
	for _ = 1, 192 do
		table.insert(self.minor, Gui.frame(canvas, { ZIndex = 1, Visible = false }))
	end
	for i = 1, 4 do
		table.insert(self.handleLines, Gui.frame(plot, { ZIndex = 5, Visible = false }))
		local handle = Gui.frame(plot, {
			Name = if i <= 2 then "EnvelopeHandle" else "TangentHandle",
			Size = UDim2.fromOffset(10, 10),
			AnchorPoint = Vector2.new(0.5, 0.5),
			ZIndex = 6,
			Visible = false,
			Active = true,
			InputSink = Enum.InputSink.All,
			BackgroundTransparency = 1,
		})
		local visual = Gui.frame(handle, {
			Name = "Visual",
			Size = UDim2.fromScale(1, 1),
			Active = false,
			Interactable = false,
			InputSink = Enum.InputSink.None,
			ZIndex = 6,
		})
		Gui.corner(visual, if i <= 2 then 2 else 10)
		if i <= 2 then
			self.envelopeWhiskers[i] = EnvelopeWhisker.new(plot, self.handleLines[i], visual, canvas, scope)
		end
		table.insert(self.handleVisuals, visual)
		table.insert(self.handles, handle)
		scope:track(handle.InputBegan:Connect(function(event)
			self:press(event)
		end))
	end
	self.handleTips = HandleTips.new(self.handleVisuals, scope)
	scope:track(root:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		self.gridDirty = true
		self:render()
	end))
	scope:track(plot:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		if self.captureSize and self.captureSize ~= PanelScale.logicalSize(plot) then
			self.input:finish(true)
		end
		self.gridDirty = true
		self:render()
	end))
	scope:track(canvas.InputChanged:Connect(function(event)
		self:wheel(event)
	end))
	scope:track(canvas.InputBegan:Connect(function(event)
		self:press(event)
	end))
	scope:track(canvas.MouseMoved:Connect(function()
		self:hoverPoint(input:position(plot))
	end))
	scope:track(canvas.MouseLeave:Connect(function()
		self:setHovered(nil)
	end))
	return self
end
function Graph.wheel(self: Graph, event: InputObject)
	if
		event.UserInputType ~= Enum.UserInputType.MouseWheel
		or self.input.active
		or not self.input.widget.Enabled
		or self.input:modalBlocked(self.canvas)
		or self.root:GetAttribute("PFXBodyWheel") == true
	then
		return
	end
	self:zoomAt(Input.wheelDelta(event), self.input:position(self.plot))
end
function Graph.zoomAt(self: Graph, direction: number, point: Vector2): boolean
	if self.input.active or not self.input.widget.Enabled or self.input:modalBlocked(self.canvas) then
		return false
	end
	local factor = if direction > 0 then 0.85 else 1 / 0.85
	local b = self.bounds
	if (b.top - b.bottom) * factor < 1e-6 or (b.top - b.bottom) * factor > 1e8 then
		return false
	end
	self.pendingBounds = nil
	self.bounds = Viewport.zoom(
		b,
		Viewport.unproject(b, PanelScale.logicalSize(self.plot), point),
		factor,
		self:fixedTime()
	)
	self.gridDirty = true
	self:render()
	return true
end
function Graph.beginPointer(
	self: Graph,
	event: InputObject,
	move: (Vector2, Vector2, number) -> (),
	finish: (boolean) -> (),
	unclamped: boolean?,
	releaseWhen: (() -> boolean)?,
	continuous: boolean?
)
	self.input:finish(true)
	self.captureSize = PanelScale.logicalSize(self.plot)
	self.input:begin(event, self.plot, move, function(cancel)
		self.captureSize = nil
		finish(cancel)
	end, unclamped, releaseWhen, continuous)
end
function Graph.snapping(self: Graph): boolean
	return self.snap ~= MouseGestures.held("temporarySnap", self.mouseSettings, self.input.modifiers)
end
function Graph.fixedTime(self: Graph): boolean
	local s = self.session
	return s ~= nil and s.definition.view ~= nil and s.definition.view.fixedTime
end
function Graph.panFrom(self: Graph, fixed: Viewport.Bounds, size: Vector2, delta: Vector2)
	local dt = if self:fixedTime() then 0 else -delta.X / math.max(1, size.X) * (fixed.right - fixed.left)
	local dv = delta.Y / math.max(1, size.Y) * (fixed.top - fixed.bottom)
	self.pendingBounds = nil
	self.bounds = {
		left = fixed.left + dt,
		right = fixed.right + dt,
		bottom = fixed.bottom + dv,
		top = fixed.top + dv,
	}
	self.gridDirty = true
	self:render()
end
function Graph.setSession(
	self: Graph,
	session: Session.Session?,
	picking: boolean?,
	restored: Viewport.Bounds?
)
	local keep = session ~= nil
		and self.viewProperty == session.definition.id
		and picking == true
		and not self.autoFit
	self.renderer.feedback.stop()
	self.bump.stop()
	self.lastConstraint, self.pendingLimit, self.pendingBounds = nil, nil, nil
	self.rangeGestureSource, self.rangeBaseline, self.rangeBump = nil, nil, nil
	self.limitVisual = nil
	self.pendingPulse = nil
	self.input:finish(true)
	self.input:refreshModifiers()
	if session ~= self.session then
		self.geometry = nil
		self.renderer:render({ runs = {}, limited = false, points = 0 }, self.style)
	end
	self.session = session
	self.hoveredId = nil
	self.geometrySource = nil
	self.geometryNative = nil
	self.geometryBounds = nil
	self:cancelGeometry()
	self.paintStyle = nil
	self.editBefore = nil
	self.editFocus = nil
	if restored then
		self.bounds = table.clone(restored)
		self.gridDirty = true
	elseif not keep then
		self:fit(false)
	end
	if session then
		self.viewProperty = session.definition.id
	end
	self:render()
end
local function paintBadges(self: Graph)
	for i, badge in self.badges do
		local base = if i == 1 then self.renderer:pulseColor(self.style) else self.style.curve
		local background =
			Tint.composite(badge.BackgroundColor3, self.style.canvas, badge.BackgroundTransparency)
		Gui.paint(badge, "TextColor3", Palette.contrastColors(base, { background }, 4.5, 0))
	end
end
function Graph.setStyle(self: Graph, style: Styles.Style)
	self.bump.stop()
	self.style = style
	paintBadges(self)
	self.paintStyle = nil
	self.gridDirty = true
	self:render()
end
function Graph.stopFeedback(self: Graph)
	self.renderer.feedback.stop()
	self.bump.stop()
	self.pendingPulse, self.pendingLimit, self.pendingBounds = nil, nil, nil
	self.limitVisual = nil
	self.lastConstraint = if self.session then self.session.constraintResult else nil
end
function Graph.focusExtent(self: Graph, ids: { [string]: boolean }): Extent?
	local s = self.session
	if not s then
		return nil
	end
	local v = s:view().source.channels.value
	if not v then
		return nil
	end
	if s.readonly and Curve.validate(v, s.definition.maxAuthorKeys) then
		return nil
	end
	local bottom, top = math.huge, -math.huge
	for _, k in v.keys do
		if ids[k.id] then
			local p = ValueRange.sample(s:view().source, k.t, s.definition)
			bottom, top = math.min(bottom, p.value - p.envelope), math.max(top, p.value + p.envelope)
		end
	end
	return if bottom < math.huge then { bottom = bottom, top = top } else nil
end
function Graph.captureEdit(self: Graph)
	local s = self.session
	if not s or self.editBefore or not s:isEditable() then
		return
	end
	local d = s.definition.domain
	self.editBefore = Stats.bounds(s.document.source, d.min, d.max, s.definition)
	self.editFocus = self:focusExtent(s.selection)
end
function Graph.fit(self: Graph, selectionOnly: boolean, expandOnly: boolean?)
	if self.input.active then
		return
	end
	local s = self.session
	if not s then
		return
	end
	local v = s.document.source.channels.value
	local nativeOnly = s.readonly and (not v or Curve.validate(v, s.definition.maxAuthorKeys) ~= nil)
	if not v and not nativeOnly then
		return
	end
	local domain = if v then v.domain else s.definition.domain
	local extent = if nativeOnly
		then NativeView.bounds(s.expected.native)
		else Stats.bounds(s.document.source, domain.min, domain.max, s.definition)
	local focus = self:focusExtent(s.selection)
	self.pendingBounds = nil
	if expandOnly then
		self.bounds = Viewport.expand(self.bounds, self.editBefore or extent, extent, nil)
		if focus then
			self.bounds = Viewport.expand(self.bounds, self.editFocus or focus, focus, nil)
		end
		self.editBefore = nil
		self.editFocus = nil
	else
		-- Selection is authoritative; the current pointer is only a fallback.
		local hovered = if selectionOnly
				and not focus
				and not nativeOnly
				and v ~= nil
			then Presentation.hitKey(
				v,
				self.bounds,
				PanelScale.logicalSize(self.plot),
				self.input:position(self.plot),
				self.style.radius + 3,
				nil,
				s.selection,
				s.definition
			)
			else nil
		local ids = if hovered then { [hovered.id] = true } else s.selection
		local selected = if selectionOnly then self:focusExtent(ids) else nil
		local target = selected or extent
		local step = s.definition.valueStep or 0.01
		local scale = math.max(math.abs(target.bottom), math.abs(target.top))
		local numericFloor = math.max(1e-6, scale * 1e-6)
		local minimumSpan = if selected
			then math.max(
				numericFloor,
				if target.top - target.bottom <= numericFloor
					then (if scale > 0 then scale else 1) * 0.2
					else 0
			)
			else math.max(0.2, step * 4)
		local bottom, top = Viewport.fitVertical(target.bottom, target.top, selected ~= nil, minimumSpan)
		if not selected and not nativeOnly then
			local low, high = Framing.range(s.definition, extent)
			if low ~= nil and high ~= nil then
				bottom, top = low, high
			end
		end
		local left, right = domain.min, domain.max
		if selected and v and not self:fixedTime() then
			left, right = math.huge, -math.huge
			for _, k in v.keys do
				if ids[k.id] then
					left, right = math.min(left, k.t), math.max(right, k.t)
				end
			end
		end
		local dx = math.max(0.05, right - left)
		self.bounds = { left = left - dx * 0.1, right = right + dx * 0.1, bottom = bottom, top = top }
	end
	if self:fixedTime() then
		self.bounds =
			Viewport.lock(self.bounds, domain.min, domain.max, (s.definition.view :: Types.ViewPolicy).margin)
	end
	self.gridDirty = true
	self:render()
end
-- "Refit after I let go" for Off-screen and Stop: when the gesture pushed the
-- drawn curve (not only its keys) to or past the top/bottom of the view, grow
-- the value range like Fit all would. Only growth made by this gesture counts
-- (a click, a downward drag or content already off-screen never refits), and
-- the view only expands; it never zooms in.
function Graph.refitEdges(self: Graph): boolean
	local before, focusBefore = self.editBefore, self.editFocus
	self.editBefore, self.editFocus = nil, nil
	if self.input.active or not before then
		return false
	end
	local s = self.session
	if not s then
		return false
	end
	promotePendingBounds(self)
	self.pendingBounds = nil
	local v = s.document.source.channels.value
	if not v then
		return false
	end
	local extent = Stats.bounds(s.document.source, v.domain.min, v.domain.max, s.definition)
	local b = self.bounds
	local span = b.top - b.bottom
	if
		not (span > 0 and span < math.huge)
		or not (extent.top == extent.top and math.abs(extent.top) < math.huge)
		or not (extent.bottom == extent.bottom and math.abs(extent.bottom) < math.huge)
	then
		return false
	end
	local touch = math.max(1e-9, span * 0.002)
	local moved = math.max(1e-9, span * 1e-6)
	local padding = math.max(0.02, span * 0.1)
	local maximum, minimum = ValueRange.maximum(s.definition), ValueRange.minimum(s.definition)
	-- A side refits when what this gesture raised (lowered) reaches that edge:
	-- the curve's own top (bottom) grew there, or the dragged keys did.
	local focus = self:focusExtent(s.selection)
	local up = extent.top > before.top + moved and extent.top >= b.top - touch
	local down = extent.bottom < before.bottom - moved and extent.bottom <= b.bottom + touch
	if focusBefore and focus then
		up = up or (focus.top > focusBefore.top + moved and focus.top >= b.top - touch)
		down = down or (focus.bottom < focusBefore.bottom - moved and focus.bottom <= b.bottom + touch)
	end
	local nextBounds = table.clone(b)
	if up and not (maximum ~= nil and b.top >= maximum - touch) then
		nextBounds.top = math.max(b.top, extent.top + padding)
	end
	if down and not (minimum ~= nil and b.bottom <= minimum + touch) then
		nextBounds.bottom = math.min(b.bottom, extent.bottom - padding)
	end
	if Viewport.same(b, nextBounds) then
		return false
	end
	self.bounds = nextBounds
	self.gridDirty = true
	self:render()
	return true
end
function Graph.prepare(self: Graph, count: number)
	self.renderer:prepare(count)
	while #self.markers < count do
		local marker =
			Gui.frame(self.canvas, { Name = "Key", ZIndex = 7, AnchorPoint = Vector2.new(0.5, 0.5) })
		marker.Active = true
		marker.InputSink = Enum.InputSink.All
		self.scope:track(marker.InputBegan:Connect(function(event)
			self:press(event)
		end))
		marker.BackgroundTransparency = 1
		local visual = Gui.frame(marker, {
			Name = "Visual",
			Size = UDim2.fromScale(1, 1),
			Active = false,
			Interactable = false,
			InputSink = Enum.InputSink.None,
			ZIndex = 7,
		})
		Gui.corner(visual, 10)
		local outline = Gui.stroke(
			visual,
			Gui.tint(
				"selectedStroke",
				self.style.selected,
				{ { color = self.style.curve, minimum = 1.35 } },
				true
			),
			1.5
		)
		outline.Transparency = 1
		table.insert(self.markers, marker)
		table.insert(self.markerVisuals, visual)
		table.insert(self.markerStrokes, outline)
	end
	self.prepared = count
end
function Graph.grid(self: Graph)
	if not self.gridDirty then
		return
	end
	self.gridDirty = false
	local b, size, style = self.bounds, PanelScale.logicalSize(self.plot), self.style
	if style.classic and not self.classicGrid and not self.classicGridUnavailable then
		self.classicGrid = ClassicGrid.new()
		self.classicGridUnavailable = self.classicGrid == nil
	elseif not style.classic and self.classicGrid then
		self.classicGrid.close()
		self.classicGrid = nil
	end
	Gui.paint(
		self.canvas,
		"BackgroundColor3",
		if style.classic
			then style.canvas
			else Gui.tint("canvas", style.canvas, {
				{ color = style.axisTime, minimum = 4.5 },
				{ color = style.axisValue, minimum = 4.5 },
			})
	)
	local layout = if style.gridStyle == "Open" or style.gridStyle == "Rulers"
		then CurveGrid.layout(
			self.root,
			self.canvas,
			style,
			self.classicGrid,
			plotInset,
			canvasRight,
			axisGap
		)
		else nil
	local minorCount = 0
	for axis, pool in { self.xGrid, self.yGrid } do
		local low, high = if axis == 1 then b.left else b.bottom, if axis == 1 then b.right else b.top
		local pixels = if axis == 1 then size.X else size.Y
		local fixedTime = axis == 1 and self:fixedTime()
		local stride = if fixedTime and not layout then Viewport.timeLabelStride(pixels / (high - low)) else 1
		-- The Studio reference uses a sparse grid. Use readable decimal ticks
		-- and cap the value tick density as the editor grows.
		local step = if layout
			then CurveGrid.step(high - low, pixels, axis == 1, fixedTime)
			elseif fixedTime then (if style.classic then math.max(0.2, stride / 10) else 0.1)
			else Viewport.step(high - low, if style.classic then math.min(pixels, 280) else pixels)
		local tolerance = if layout then 1e-8 else 0
		local tickLow, tickHigh = low, high
		if layout and fixedTime and self.session then
			-- Leave the framing margins beyond the lifetime endpoints empty.
			local domain = self.session.definition.domain
			tickLow, tickHigh = math.max(low, domain.min), math.min(high, domain.max)
		end
		local first = math.ceil(tickLow / step - tolerance) * step
		for i, item in pool do
			local value = first + (i - 1) * step
			item.line.Visible = value <= tickHigh + tolerance * step and pixels > 0
			item.label.Visible = item.line.Visible and (stride == 1 or math.round(value * 10) % stride == 0)
			if not item.line.Visible then
				continue
			end
			local p = Viewport.project(
				b,
				size,
				if axis == 1 then value else b.left,
				if axis == 1 then b.bottom else value
			)
			if layout then
				layout.major(item.line, item.label, axis == 1, p, value, step)
				continue
			end
			if not self.classicGrid then
				item.line.BackgroundTransparency = 0
			end
			item.line.BackgroundColor3 = if style.classic
				then style.grid
				else if math.abs(value) < step * 1e-8
						or (axis == 1 and math.abs(value - 1) < step * 1e-8)
					then style.grid:Lerp(Gui.colors.muted, 0.2)
					else style.grid
			item.label.TextColor3 = if axis == 1 then Gui.colors.accent else style.axisValue
			if axis == 1 then
				item.line.Position = UDim2.fromOffset(p.X + 8, 0)
				item.line.Size = UDim2.new(0, 1, 1, 0)
				item.label.AnchorPoint = Vector2.new(0.5, 0)
				item.label.TextXAlignment = Enum.TextXAlignment.Center
				-- Anchor to the live root while a deferred grid repaint is pending.
				local fraction = (value - b.left) / (b.right - b.left)
				local start = self.canvas.Position.X.Offset + plotInset
				local endInset = canvasRight + plotInset
				local offset = start - (start + endInset) * fraction
				item.label.Position = UDim2.new(fraction, offset, 0, 3)
				local rootWidth = PanelScale.logicalSize(self.root).X
				local center = fraction * rootWidth + offset
				-- Tighten only the transparent box; centered glyphs keep the same position.
				item.label.Size =
					UDim2.fromOffset(math.max(1, math.min(62, 2 * math.min(center, rootWidth - center))), 18)
			else
				item.line.Position = UDim2.fromOffset(0, p.Y + 8)
				item.line.Size = UDim2.new(1, 0, 0, 1)
				local fraction = (b.top - value) / (b.top - b.bottom)
				item.label.Position = UDim2.new(0, canvasRight, fraction, 26 - 50 * fraction)
				item.label.Size = UDim2.fromOffset(self.canvas.Position.X.Offset - canvasRight - axisGap, 18)
			end
			item.label.Text = Gui.number(if math.abs(value) < step * 1e-8 then 0 else value)
			if self.classicGrid then
				self.classicGrid.line(item.line, axis == 1)
			end
		end
		if layout and not layout.rulers then
			continue
		end
		local subdivisions = if layout
			then CurveGrid.divisions(step, step / (high - low) * pixels)
			elseif not style.classic then 5
			elseif axis == 1 then 1
			else 2
		local small = step / subdivisions
		local minimumGap = if layout then 14 elseif style.classic then 36 elseif axis == 1 then 6 else 8
		if subdivisions > 1 and small / (high - low) * pixels >= minimumGap then
			for index = math.ceil(tickLow / small), math.floor(tickHigh / small) do
				if index % subdivisions == 0 then
					continue
				end
				minorCount += 1
				local line = self.minor[minorCount]
				if not line then
					break
				end
				local value = index * small
				local p = Viewport.project(
					b,
					size,
					if axis == 1 then value else b.left,
					if axis == 1 then b.bottom else value
				)
				line.Visible = true
				if layout then
					layout.line(line, axis == 1, p, false, true)
					continue
				end
				if not self.classicGrid then
					line.BackgroundTransparency = 0
				end
				line.BackgroundColor3 = if style.classic
					then style.grid
					else style.grid:Lerp(style.canvas, 0.55)
				if self.classicGrid then
					self.classicGrid.line(line, axis == 1)
				end
				line.Position =
					UDim2.fromOffset(if axis == 1 then p.X + 8 else 0, if axis == 1 then 0 else p.Y + 8)
				line.Size = if axis == 1 then UDim2.new(0, 1, 1, 0) else UDim2.new(1, 0, 0, 1)
			end
		end
	end
	for i = minorCount + 1, #self.minor do
		self.minor[i].Visible = false
	end
end
function Graph.render(self: Graph)
	promotePendingBounds(self)
	local s = self.session
	local rootSize = PanelScale.logicalSize(self.root)
	local left = self.canvas.Position.X.Offset
	local canvasHeight = math.max(0, math.floor(rootSize.Y - canvasTop - canvasBottom + 0.0001))
	if self.gridDirty and not self.input.active then
		local bottom, top = self.bounds.bottom, self.bounds.top
		local pixels = math.max(1, canvasHeight - 2 * plotInset)
		local customGrid = self.style.gridStyle == "Open" or self.style.gridStyle == "Rulers"
		local step = if customGrid
			then CurveGrid.step(top - bottom, pixels, false, false)
			else Viewport.step(top - bottom, pixels)
		local widest, first = 8, math.ceil(bottom / step) * step
		for i = 0, 23 do
			local value = first + i * step
			if value > top then
				break
			end
			local text = if customGrid
				then CurveGrid.label(value, step)
				else Gui.number(if math.abs(value) < step * 1e-8 then 0 else value)
			widest =
				math.max(widest, TextService:GetTextSize(text, 10, Enum.Font.Gotham, Vector2.new(4096, 18)).X)
		end
		left = canvasRight
			+ axisGap
			+ math.min(math.ceil(widest) + 1, math.max(8, math.floor(rootSize.X / 3)))
		local position = UDim2.fromOffset(left, canvasTop)
		if self.canvas.Position ~= position then
			self.canvas.Position = position
		end
	end
	local canvasSize = UDim2.fromOffset(math.max(0, rootSize.X - left - canvasRight), canvasHeight)
	if self.canvas.Size ~= canvasSize then
		self.canvas.Size = canvasSize
		self.gridDirty = true
	end
	self:grid()
	s = self.session
	local source = if s then s:view().source else nil
	local value = if source then source.channels.value else nil
	local envelope = if source then source.channels.envelope else nil
	local native: Types.NativeSnapshot? = nil
	if s and s.readonly and (not value or Curve.validate(value, s.definition.maxAuthorKeys)) then
		native = s.expected.native
		source, value, envelope = nil, nil, nil
	end
	local count = if value then #value.keys else if native then #native.points else 0
	if count > self.prepared then
		self:prepare(count)
	end
	local size, b, style = PanelScale.logicalSize(self.plot), self.bounds, self.style
	local plotFrame = PanelScale.pixelFrame(self.plot)
	self.bump.color(Gui.colors.limit)
	if not self.bumpAtLimits then
		self.bump.stop()
	end
	local constrained = if s then s.constraintResult else nil
	local constraintWork = s ~= nil and s.constraintWork ~= nil
	if
		not constrained
		and not constraintWork
		and (self.lastConstraintWork or self.lastConstraint ~= nil)
		and not self.pendingLimit
	then
		self.bump.release()
	end
	self.lastConstraintWork = constraintWork
	if constrained ~= self.lastConstraint then
		self.lastConstraint = constrained
		if
			self.bumpAtLimits
			and s
			and not s.deleted
			and not s.closed
			and constrained
			and constrained.witness
		then
			local feedback: { Bump.Contact } = {}
			local witnesses: { EnvelopeConstraint.Witness } = constrained.contacts or { constrained.witness }
			for _, witness in witnesses do
				local center = if value then Curve.evaluate(value, witness.t) else 0
				local boundary = if witness.bound == "Minimum"
					then ValueRange.minimum(s.definition) or center
					else if witness.bound == "Maximum"
						then ValueRange.maximum(s.definition) or center
						else center
				table.insert(feedback, {
					position = Viewport.project(b, size, contactTime(self, witness.t), boundary),
					side = if witness.bound == "Minimum" then -1 else 1,
				})
			end
			self.bump.sync(feedback)
			if not self.input.active then
				self.limitVisual = nil
			end
		end
	end
	local pending = self.pendingLimit
	if pending and s and not s.constraintWork then
		self.pendingLimit = nil
		if
			pending.owner == s
			and pending.epoch == s.epoch
			and not s.deleted
			and not s.closed
			and not s.constraintError
			and not constrained
		then
			self:indicateLimit(
				pending.document,
				pending.ids,
				"envelope",
				pending.delta,
				pending.increasing,
				pending.visual
			)
		end
	end
	local guideCount = math.min(256, math.ceil(size.X / 9))
	while #self.guide < guideCount do
		table.insert(
			self.guide,
			Gui.frame(
				self.plot,
				{ Name = "SelectedValueGuide", BackgroundTransparency = 0.65, ZIndex = 2, Visible = false }
			)
		)
	end
	local function project(t: number, v: number): Vector2
		return Viewport.project(b, size, t, v)
	end
	local painter = self.markerPainter
	if not painter then
		painter = Markers.new(self.markers, self.markerVisuals, self.markerStrokes, Vector2.new(8, 8))
		self.markerPainter = painter
	end
	local activePainter = assert(painter, "Marker painter was not initialized")
	activePainter.render(
		if value then value.keys else nil,
		b,
		size,
		style,
		if s then s.selection else {},
		self.hoveredId,
		if s then s.definition else nil
	)
	local rangeKeep = if s then s.definition.keepInRange ~= false else nil
	if
		source ~= self.geometrySource
		or native ~= self.geometryNative
		or self.geometryKeep ~= rangeKeep
		or not Viewport.same(self.geometryBounds, b)
		or size ~= self.geometrySize
		or (s and s.revision ~= self.geometryRevision)
	then
		local revision = if s then s.revision else -1
		local epoch = if s then s.epoch else -1
		local editing = if s then s.operation ~= nil and not s.ending else false
		local function request()
			local snapshot = table.clone(b)
			local definition = if s then table.clone(s.definition) else nil
			local domain = if definition then definition.domain else nil
			return {
				source = source,
				native = native,
				bounds = snapshot,
				size = size,
				revision = revision,
				epoch = epoch,
				keep = rangeKeep,
				owner = s,
				worker = GeometryWork.new(function(checkpoint)
					if native and domain then
						return Geometry.detail(
							NativeView.build(native, domain, snapshot, size),
							size,
							checkpoint,
							14
						)
					elseif source then
						return Geometry.build(source, snapshot, size, checkpoint, definition, revision, 14)
					end
					return { runs = {}, limited = false, points = 0 }
				end),
			}
		end
		local current = self.geometryWork
		local changed = current ~= nil
			and (current.source ~= source or current.native ~= native or current.revision ~= revision)
		if
			not current
			or current.size ~= size
			or current.owner ~= s
			or current.epoch ~= epoch
			or current.keep ~= rangeKeep
			or (not editing and not Viewport.same(current.bounds, b))
			or (changed and (not editing or current.worker.portions == 0 or current.worker.problem ~= nil))
		then
			self:cancelGeometry()
			current = request()
			self.geometryWork = current
		end
		local activeWork = assert(current, "Geometry request was not created")
		-- Finish an immutable editing snapshot before accepting the latest request.
		-- Otherwise a continuously changing revision can cancel every incomplete build.
		-- The existing compute budget and exact geometry construction are unchanged.
		local completed = activeWork.worker:step(0.0025)
		if completed then
			self.geometry = completed
			self.geometrySource, self.geometryNative = activeWork.source, activeWork.native
			self.geometryBounds, self.geometrySize = table.clone(activeWork.bounds), activeWork.size
			self.geometryRevision, self.geometryKeep = activeWork.revision, activeWork.keep
			if
				activeWork.source == source
				and activeWork.native == native
				and activeWork.revision == revision
			then
				self:rangeFeedback(completed.contacts)
			end
			self.paintStyle = nil
			-- An unstarted successor keeps the App heartbeat alive after the last edit.
			-- A newer source can replace it freely before its first compute portion.
			self.geometryWork = if activeWork.source ~= source
					or activeWork.native ~= native
					or activeWork.revision ~= revision
					or not Viewport.same(activeWork.bounds, b)
				then request()
				else nil
		elseif activeWork.worker.problem and s then
			s.message = "The curve could not be drawn: " .. ErrorText.clean(activeWork.worker.problem)
		end
	end
	if self.geometry and self.paintStyle ~= style then
		self.renderer:render(self.geometry, style, size)
		if self.renderer.lastFailure and s then
			s.message = self.renderer.lastFailure
		end
		self.paintStyle = style
	end
	local pulseTargets, pulseBounds = self.renderer.pulseTargets, table.clone(b)
	local pulseDefinition = if s then table.clone(s.definition) else nil
	local diameter = style.radius * 2
	self.renderer.feedback.rebind(function()
		table.clear(pulseTargets)
		if value then
			for _, key in value.keys do
				table.insert(pulseTargets, {
					id = key.id,
					position = Presentation.keyPoint(pulseBounds, size, key, false, pulseDefinition),
					diameter = diameter,
				})
			end
		end
		return pulseTargets
	end, self.renderer:pulseColor(style))
	local pulse = self.pendingPulse
	if pulse then
		self.pendingPulse = nil
		if s and s == pulse.owner and s.document.id == pulse.documentId then
			self.renderer:pulse(style, pulse.ids)
		end
	end
	local active: Types.Key? = nil
	if value and s then
		for _, key in value.keys do
			if key.id == s.activeId then
				active = key
				break
			end
		end
	end
	local activePoint = if active
		then Presentation.keyPoint(b, size, active, false, if s then s.definition else nil)
		else nil
	local guideY = if activePoint then activePoint.Y else -1
	self.edgeMarker.Visible, self.edgeBadge.Visible = false, false
	if active and activePoint and s and s.selection[active.id] then
		local point = activePoint
		if point.Y < -8 or point.Y > size.Y + 8 then
			local above = point.Y < -8
			local x = math.clamp(point.X, 0, size.X) + 8
			self.edgeMarker.Visible, self.edgeBadge.Visible = true, true
			self.edgeMarker.BackgroundColor3 = style.selected
			self.edgeMarker.Position =
				UDim2.fromOffset(x, if above then 0 else PanelScale.logicalSize(self.canvas).Y)
			self.edgeLabel.Text = Gui.number(active.value)
			self.edgeLabel.TextColor3 = if style.id == "Light"
				then style.selected
				else Tokens.colors.badgeText
			Gui.paint(
				self.edgeBadge,
				"BackgroundColor3",
				if style.id == "Light"
					then Gui.tint("canvas", style.canvas, { { color = style.axisTime, minimum = 4.5 } })
					else Gui.tint("insetField", Tokens.colors.insetField)
			)
			local border = self.edgeBadge:FindFirstChildOfClass("UIStroke")
			if border then
				border.Color = style.selected
			end
			self.edgeBadge.Position = UDim2.fromOffset(
				math.clamp(
					x + 10,
					2,
					math.max(
						2,
						PanelScale.logicalSize(self.canvas).X - PanelScale.logicalSize(self.edgeBadge).X - 2
					)
				),
				if above then 3 else PanelScale.logicalSize(self.canvas).Y - 17
			)
		end
	end
	for i, badge in self.badges do
		badge.Visible = self.dragValues
			and self.dragId ~= nil
			and active ~= nil
			and self.input.active
			and self.input.state == "Dragging"
			and self.input.onFinish ~= nil
		if badge.Visible and active then
			badge.Text = Gui.number(if i == 1 then active.t else active.value)
		end
	end
	if self.badges[1].Visible and activePoint then
		local scale = PanelScale.scaleOf(self.plot)
		local key = self.badges[1].Text .. "|" .. self.badges[2].Text .. "|" .. tostring(scale)
		if key ~= self.badgeLayoutKey then
			local width, height = 58, 20
			for _, badge in self.badges do
				local bounds = TextService:GetTextSize(
					badge.Text,
					math.ceil(badge.TextSize * scale),
					badge.Font,
					Vector2.new(10000, 10000)
				)
				width, height = math.max(width, bounds.X / scale + 8), math.max(height, bounds.Y / scale + 2)
			end
			self.badgeExtent, self.badgeLayoutKey = Vector2.new(math.ceil(width), math.ceil(height)), key
		end
		local pos = activePoint
		local gap = 6
		local width = math.min(self.badgeExtent.X, math.max(1, (size.X - gap) / 2))
		local height = self.badgeExtent.Y
		local x = math.clamp(pos.X - width - gap / 2, 0, math.max(0, size.X - 2 * width - gap))
		local y = math.clamp(pos.Y - height - 10, 0, math.max(0, size.Y - height))
		for i, badge in self.badges do
			badge.Position, badge.Size =
				UDim2.fromOffset(x + (i - 1) * (width + gap), y), UDim2.fromOffset(width, height)
		end
		paintBadges(self)
		-- The drag badges already show both coordinates of the outside key.
		self.edgeBadge.Visible = false
	end
	local showGuide = active ~= nil
		and s ~= nil
		and s.selection[active.id] == true
		and guideY >= 0
		and guideY <= size.Y
	local period = math.max(9, size.X / math.max(1, guideCount))
	for i, dash in self.guide do
		dash.Visible = showGuide and i <= guideCount
		if dash.Visible then
			dash.Position = UDim2.fromOffset((i - 1) * period, guideY)
			dash.Size = UDim2.fromOffset(4, 1)
			dash.BackgroundColor3 = style.selected
		end
	end
	table.clear(self.handleData)
	if value and active then
		if not s or not s.definition.envelopeHint then
			local en = if envelope then Curve.evaluate(envelope, active.t) else 0
			self.handleData[1] =
				{ kind = "Envelope", t = active.t, value = active.value + en, side = "upper" }
			self.handleData[2] =
				{ kind = "Envelope", t = active.t, value = active.value - en, side = "lower" }
		end
		local tangentIndex = 3
		for i, k in value.keys do
			if k.id ~= active.id then
				continue
			end
			for _, side in { "in", "out" } do
				local outgoing = side == "out"
				local neighbor = if outgoing then value.keys[i + 1] else value.keys[i - 1]
				if
					neighbor
					and (if outgoing then k.interpolation == "Cubic" else neighbor.interpolation == "Cubic")
				then
					local weight = if k.weighted
						then (if outgoing then k.outWeight or 1 / 3 else k.inWeight or 1 / 3)
						else 1 / 3
					local dt = (neighbor.t - k.t) * weight
					local slope = Curve.slope(value, i, outgoing)
					self.handleData[tangentIndex] = {
						kind = "Tangent",
						t = k.t + dt,
						value = k.value + slope * dt,
						side = side,
						slope = slope,
					}
					tangentIndex += 1
				end
			end
			break
		end
	end
	local occupied: { Vector2 } = {}
	for i, h in self.handles do
		local data = self.handleData[i]
		h.ZIndex = 6
		h.Visible = data ~= nil
		local whisker = self.envelopeWhiskers[i]
		if not whisker then
			self.handleLines[i].ZIndex = 5
			self.handleLines[i].Visible = false
		end
		if data and active then
			local rawOrigin = project(active.t, active.value)
			local origin = activePoint or rawOrigin
			local p = project(data.t, data.value) + origin - rawOrigin
			local distance = math.abs(p.Y - origin.Y)
			if data.kind == "Tangent" then
				local sign = if data.side == "in" then -1 else 1
				local fallback = Vector2.new(
					sign * size.X / (self.bounds.right - self.bounds.left),
					-sign * (data.slope or 0) * size.Y / (self.bounds.top - self.bounds.bottom)
				)
				local grab = self.tangentDisplay
				local dragging = grab ~= nil and grab.keyId == active.id and grab.side == data.side
				local length = if not active.weighted
					then (if dragging and grab then grab.length else 40)
					else nil
				p, data.displaced = Placement.tangent(
					origin,
					p,
					size,
					fallback,
					if dragging then {} else occupied,
					length,
					if dragging then 12 else nil
				)
				if dragging then
					h.ZIndex, self.handleLines[i].ZIndex = 8, 7
				end
			else
				local keyCenter =
					Presentation.keyPoint(b, size, active, true, if s then s.definition else nil)
				origin = Vector2.new(math.round(keyCenter.X), math.round(keyCenter.Y))
				p = Placement.envelope(
					origin,
					origin + Vector2.new(0, if data.side == "upper" then -distance else distance),
					size,
					data.side == "upper"
				)
			end
			if data.kind ~= "Tangent" and Space.contains(origin, size) and not Space.contains(p, size) then
				-- P500: an Envelope bound beyond the graph stays pinned inside the canvas inset
				-- at -2 / size.Y + 2 so the full 10x10 handle remains visible and draggable.
				p = Vector2.new(p.X, math.clamp(p.Y, -2, size.Y + 2))
				distance = math.abs(p.Y - origin.Y)
			end
			h.Visible = Space.contains(p, size) and (data.kind ~= "Tangent" or Space.contains(origin, size))
			if h.Visible then
				table.insert(occupied, p)
			end
			h.Position = UDim2.fromOffset(p.X, p.Y)
			local handleColor: Color3 | typeof(Gui.tint("accent", Gui.colors.accent)) = if data.kind
					== "Envelope"
				then Gui.tint("accent", style.envelopeHandle, nil, true)
				else style.curve
			Gui.paint(h, "BackgroundColor3", handleColor)
			self.handleVisuals[i].ZIndex = h.ZIndex
			local tips = self.handleTips
			if tips then
				tips.render(i, if data.kind == "Tangent" then active else nil, origin, p, h.BackgroundColor3)
				local image = tips.image(i)
				if image then
					image.ZIndex = h.ZIndex
					for _, child in image:GetDescendants() do
						if child:IsA("GuiObject") then
							child.ZIndex = h.ZIndex
						end
					end
				end
			end
			Gui.paint(self.handleVisuals[i], "BackgroundColor3", handleColor)
			if whisker then
				if h.Visible then
					whisker.render(
						plotFrame,
						origin,
						p,
						distance,
						h.BackgroundColor3,
						style.filledEnvelope == true
					)
				else
					whisker.hide()
				end
			else
				segment(self.handleLines[i], origin, p, h.BackgroundColor3, 1)
				self.handleLines[i].Visible = self.handleLines[i].Visible and h.Visible
			end
		elseif whisker then
			whisker.hide()
		end
	end
end
function Graph.cancelGeometry(self: Graph)
	if self.geometryWork then
		self.geometryWork.worker:cancel()
		self.geometryWork = nil
	end
end
function Graph.indicateLimit(
	self: Graph,
	doc: Types.Document,
	ids: { [string]: boolean },
	channel: string,
	delta: number,
	increasing: boolean,
	_visual: GuiObject?
)
	local s = self.session
	if not self.bumpAtLimits or not s then
		return
	end
	local best = math.huge
	local candidates: { { cost: number, t: number, value: number, side: number } } = {}
	local envelope = doc.source.channels.envelope
	local function candidate(cost: number, t: number, value: number, side: number)
		if cost == math.huge or cost ~= cost then
			return
		end
		best = math.min(best, cost)
		table.insert(candidates, { cost = cost, t = t, value = value, side = side })
	end
	for i, key in doc.source.channels.value.keys do
		if not ids[key.id] then
			continue
		end
		local amount = if envelope then envelope.keys[i].value else 0
		if channel == "envelope" then
			local changed = amount + delta
			if increasing then
				for _, range in
					{
						{
							ValueRange.minimum(s.definition) or -math.huge,
							ValueRange.maximum(s.definition) or math.huge,
						},
						{
							if self.edgeBehavior == "Stop" then self.bounds.bottom else -math.huge,
							if self.edgeBehavior == "Stop" then self.bounds.top else math.huge,
						},
					}
				do
					candidate(math.abs(changed - (key.value - range[1])), key.t, range[1], -1)
					candidate(math.abs(changed - (range[2] - key.value)), key.t, range[2], 1)
				end
			end
		else
			local changed = key.value + delta
			local side = if increasing then 1 else -1
			local limit = if increasing
				then ValueRange.maximum(s.definition)
				else ValueRange.minimum(s.definition)
			if limit then
				candidate(math.abs(changed - (limit - amount * side)), key.t, limit, side)
			end
			if self.edgeBehavior == "Stop" then
				local edge = if increasing then self.bounds.top else self.bounds.bottom
				candidate(math.abs(changed - edge), key.t, edge, side)
			end
		end
	end
	if best == math.huge then
		self.bump.sync({})
		return
	end
	local feedback: { Bump.Contact } = {}
	local used: { [number]: boolean } = {}
	for _, point in candidates do
		if not used[point.side] and point.cost <= best + 1e-9 * math.max(1, math.abs(best)) then
			used[point.side] = true
			table.insert(feedback, {
				position = Viewport.project(
					self.bounds,
					PanelScale.logicalSize(self.plot),
					contactTime(self, point.t),
					point.value
				),
				side = point.side,
			})
		end
	end
	self.bump.sync(feedback)
end
function Graph.setHovered(self: Graph, id: string?)
	if self.hoveredId == id then
		return
	end
	self.hoveredId = id
	local s = self.session
	local curve = if s then s:view().source.channels.value else nil
	if not curve then
		return
	end
	for i, key in curve.keys do
		if not self.markers[i] then
			continue
		end
		local fill, transparency =
			Presentation.marker(self.style, s ~= nil and s.selection[key.id] == true, id == key.id)
		self.markers[i].BackgroundColor3 = fill
		self.markerVisuals[i].BackgroundColor3 = fill
		Gui.paint(
			self.markerStrokes[i],
			"Color",
			if self.style.classic
				then self.style.selectedBorder or self.style.selected
				else Gui.tint(
					"selectedStroke",
					self.style.selected,
					{ { color = self.style.curve, minimum = 1.35 } },
					true
				)
		)
		self.markerStrokes[i].Transparency = transparency
		self.markerStrokes[i].Thickness = if self.style.classic then 0.8 else 1.5
	end
	Gui.invalidate(self.root, "Studio")
end
function Graph.deleteHovered(self: Graph, point: Vector2)
	self.input:finish(true)
	local s = self.session
	local curve = if s then s.document.source.channels.value else nil
	if s and s.ending then
		s:settle()
		curve = s.document.source.channels.value
	end
	if not s or not curve then
		return
	end
	local key, protected = Presentation.deletableKey(
		curve,
		self.bounds,
		PanelScale.logicalSize(self.plot),
		point,
		self.style.radius + 3,
		s.selection,
		s.definition
	)
	if not key then
		if protected then
			s.message = "The last key cannot be deleted."
			s:emit()
		end
		return
	end
	self:captureEdit()
	if s:command({ kind = "Delete", channel = "value", keyId = key.id, ids = { [key.id] = true } }) then
		local selection = table.clone(s.selection)
		selection[key.id] = nil
		s:select(selection, if s.activeId == key.id then nil else s.activeId)
		s:commit()
		self:setHovered(nil)
		if self.onEnd then
			self.onEnd()
		end
	end
end
function Graph.deleteSelected(self: Graph): boolean
	self.input:finish(true)
	local s = self.session
	if s and s.ending then
		s:settle()
	end
	local curve = if s then s.document.source.channels.value else nil
	if not s or not curve then
		return false
	end
	local ids: { [string]: boolean } = {}
	local count, anyId = 0, nil :: string?
	for _, key in curve.keys do
		if s.selection[key.id] then
			ids[key.id] = true
			count += 1
		end
	end
	if count == 0 then
		return false
	end
	if count >= #curve.keys then
		-- Every key is selected: keep the earliest one so the curve keeps a value.
		if #curve.keys < 2 then
			s.message = "The last key cannot be deleted."
			s:emit()
			return false
		end
		local first = curve.keys[1]
		for _, key in curve.keys do
			if key.t < first.t then
				first = key
			end
		end
		ids[first.id] = nil
	end
	for id in ids do
		anyId = id
		break
	end
	self:captureEdit()
	if s:command({ kind = "Delete", channel = "value", keyId = anyId, ids = ids }) then
		local selection = {}
		for id in s.selection do
			if not ids[id] then
				selection[id] = true
			end
		end
		s:select(selection, if s.activeId and ids[s.activeId] then nil else s.activeId)
		s:commit()
		self:setHovered(nil)
		if self.onEnd then
			self.onEnd()
		end
		return true
	end
	return false
end
function Graph.endGesture(self: Graph, cancel: boolean)
	self.dragId = nil
	self.levelGuide.hide()
	for _, guide in self.extraLevelGuides do
		guide.hide()
	end
	self.tangentDisplay = nil
	self.box.Visible = false
	local s = self.session
	if s then
		if cancel then
			s:cancel()
		else
			s:commit()
		end
	end
	if cancel then
		self.bump.stop()
		self.pendingBounds = nil
		self.pendingLimit = nil
		self.limitVisual = nil
		if self.gestureView then
			self.bounds = self.gestureView
			self.gridDirty = true
		end
		self.editBefore = nil
		self.editFocus = nil
	end
	if not cancel and (not s or not s.constraintWork) then
		self.limitVisual = nil
	end
	self.gestureView = nil
	self.keyDrag = false
	self.rangeGestureSource, self.rangeBaseline, self.rangeBump = nil, nil, nil
	if self.onEnd then
		self.onEnd(cancel)
	end
end

function Graph.beginEditGesture(self: Graph): boolean
	self.input:finish(true)
	self.bump.release()
	local s = self.session
	if not s or not s:begin() then
		return false
	end
	promotePendingBounds(self)
	self.pendingBounds = nil
	self:captureEdit()
	self.gestureView = table.clone(self.bounds)
	self.rangeGestureSource = s.document.source
	self.rangeBaseline = if self.geometrySource == s.document.source and self.geometry
		then self.geometry.contacts
		else ValueRange.partition(s.document.source, { 0, 1 }, s.definition, nil, s.revision).contacts
	self.rangeBump = false
	return true
end
function Graph.rangeFeedback(self: Graph, contacts: { ValueRange.Contact }?)
	local s = self.session
	if
		not s
		or not self.rangeGestureSource
		or not self.input.active
		or not self.bumpAtLimits
		or not ValueRange.active(s.definition)
	then
		return
	end
	local feedback: { Bump.Contact } = {}
	local sides: { [string]: boolean } = {}
	local currentContacts: { ValueRange.Contact } = contacts or {}
	local baseline: { ValueRange.Contact } = self.rangeBaseline or {}
	for _, contact in currentContacts do
		local existed = false
		for _, old in baseline do
			if
				old.side == contact.side
				and old.sign == contact.sign
				and old.t <= (contact.right or contact.t)
				and (old.right or old.t) >= contact.t
			then
				existed = true
				break
			end
		end
		if
			not existed
			and not sides[contact.side]
			and contact.t >= s.definition.domain.min
			and contact.t <= s.definition.domain.max
		then
			sides[contact.side] = true
			table.insert(feedback, {
				position = Viewport.project(
					self.bounds,
					PanelScale.logicalSize(self.plot),
					contact.t,
					contact.value
				),
				side = if contact.side == "Minimum" then -1 else 1,
			})
		end
	end
	if #feedback > 0 or self.rangeBump then
		self.bump.sync(feedback)
	end
	self.rangeBump = #feedback > 0
end
function Graph.lineTime(self: Graph, point: Vector2, radius: number): number?
	local s = self.session
	if
		not s
		or not s:isEditable()
		or not self.geometry
		or self.geometrySource ~= s:view().source
		or self.geometryRevision ~= s.revision
		or self.geometrySize ~= PanelScale.logicalSize(self.plot)
		or not Viewport.same(self.geometryBounds, self.bounds)
	then
		return nil
	end
	local hit, distance = Geometry.closest(self.geometry, point)
	if not hit or distance > radius then
		return nil
	end
	local projected = Viewport.unproject(self.bounds, PanelScale.logicalSize(self.plot), hit)
	self.lineValue = projected.Y
	local time = projected.X
	return if self:snapping() then Viewport.snap(time, self.snapStep) else time
end
-- Value snaps on a clean 1-2-5 step that follows the visible range:
-- 0.05 on a 0..1 graph, 0.5 on a 0..10 graph.
function Graph.valueStep(self: Graph, bounds: Viewport.Bounds, size: Vector2): number
	local vs = self.snapStep
	local span = bounds.top - bounds.bottom
	if span > 0 then
		local wanted = span * self.snapStep
		local power = 10 ^ math.floor(math.log10(wanted))
		local mantissa = wanted / power
		vs = power
			* (if mantissa < 1.5 then 1 elseif mantissa < 3.5 then 2 elseif mantissa < 7.5 then 5 else 10)
		local pixel = span / math.max(1, size.Y)
		if vs < pixel * 2 then
			vs *= math.max(1, math.ceil(pixel * 2 / vs - 1e-9))
		end
	end
	return vs
end
function Graph.hoverPoint(self: Graph, point: Vector2)
	local s = self.session
	local curve = if s then s:view().source.channels.value else nil
	local key = if curve and s
		then Presentation.hitKey(
			curve,
			self.bounds,
			PanelScale.logicalSize(self.plot),
			point,
			self.style.radius + 3,
			nil,
			s.selection,
			s.definition
		)
		else nil
	self:setHovered(if key then key.id else nil)
end
function Graph.insertAt(self: Graph, point: Vector2, radius: number, hold: boolean?): (boolean, Types.Key?)
	local s = self.session
	local t = self:lineTime(point, radius)
	if not s or not t then
		return false, nil
	end
	self:captureEdit()
	local command: Commands.Command = { kind = "Add", channel = "value", t = t }
	if self:snapping() and self.lineValue then
		local size = PanelScale.logicalSize(self.plot)
		command.value = Viewport.snap(self.lineValue, self:valueStep(self.bounds, size))
	end
	if self.newKeyOptions then
		command.keyShape, command.keyTangents = self.newKeyOptions()
	end
	if not s:command(command) then
		return false, nil
	end
	local added: Types.Key? = nil
	for _, key in s.document.source.channels.value.keys do
		if math.abs(key.t - t) < 1e-6 then
			added = key
			s:select({ [key.id] = true }, key.id)
			break
		end
	end
	if hold and added then
		s:anchorGesture()
	else
		s:commit()
	end
	return true, added
end
function Graph.press(self: Graph, event: InputObject)
	if not Input.isPress(event.UserInputType) or self.input:isBlocked(event) then
		return
	end
	if not self.input:claimPress(event) then
		return
	end
	self.input:captureModifiers(event)
	self.input:blur()
	local s = self.session
	if not s then
		return
	end
	if s.ending then
		s:settle()
	end
	local p = self.input:position(self.plot)
	local value = s.document.source.channels.value
	if not value then
		return
	end
	local fixed, size = table.clone(self.bounds), PanelScale.logicalSize(self.plot)
	local ts, vs = self.snapStep, self:valueStep(fixed, size)
	local hovered =
		Presentation.hitKey(value, fixed, size, p, self.style.radius + 3, nil, s.selection, s.definition)
	local click = self.input:snapshot(event, nil, self.plot)
	if
		next(s.selection) ~= nil and MouseGestures.matches("deleteSelectedKeys", click, self.mouseSettings)
	then
		self:deleteSelected()
		return
	end
	if hovered and MouseGestures.matches("dropKey", click, self.mouseSettings) then
		self:deleteHovered(p)
		return
	end
	if hovered and MouseGestures.matches("keyMenu", click, self.mouseSettings) and self.onMenu then
		self.input:finish(true)
		s:select(if s.selection[hovered.id] then s.selection else { [hovered.id] = true }, hovered.id)
		self.onMenu(p, event)
		return
	end
	local adds = MouseGestures.matches("add", click, self.mouseSettings) and self:lineTime(p, 6) ~= nil
	if not hovered and not adds and self.input:matches("pan", event, "drag", self.plot) then
		local panned = false
		self:beginPointer(event, function(_, delta)
			if delta.Magnitude >= 3 then
				panned = true
			end
			self:panFrom(fixed, size, delta)
		end, function(cancel)
			if cancel then
				self.bounds = fixed
				self.gridDirty = true
				self:render()
			elseif not panned and self.session == s and next(s.selection) ~= nil then
				-- A stationary press on empty graph space clears the key selection.
				s:select({}, nil)
			end
		end, true)
		return
	end
	if not Input.isButton(event, "Left") and not adds then
		self.input:finish(true)
		if not hovered and not self.input:modified(event) and next(s.selection) ~= nil then
			s:select({}, nil)
		end
		return
	end
	self.input:finish(true)
	local pressedKey =
		Presentation.hitKey(value, fixed, size, p, self.style.radius + 3, nil, s.selection, s.definition)
	if pressedKey then
		local now = os.clock()
		if now - self.lastPickAt < 0.8 and (p - self.lastPickPoint).Magnitude <= 4 and self.lastPicked then
			pressedKey = Presentation.hitKey(
				value,
				fixed,
				size,
				p,
				self.style.radius + 3,
				self.lastPicked,
				s.selection,
				s.definition
			)
		end
		self.lastPicked = if pressedKey then pressedKey.id else nil
		self.lastPickAt, self.lastPickPoint = now, p
	end
	-- Handle hit areas are independent of the visible point radius.
	local hitHandle: number? = nil
	if not pressedKey and Input.isButton(event, "Left") then
		local best = math.huge
		for i, h in self.handles do
			local data = self.handleData[i]
			if not data or not h.Visible then
				continue
			end
			local distance = (Vector2.new(h.Position.X.Offset, h.Position.Y.Offset) - p).Magnitude
			if distance <= 11 and distance < best then
				best = distance
				hitHandle = i
			end
		end
	end
	if hitHandle then
		local i = hitHandle
		local data = self.handleData[i]
		local key: Types.Key? = nil
		local tangentSlope = 0
		for j, k in value.keys do
			if k.id == s.activeId then
				key = table.clone(k)
				tangentSlope = Curve.slope(value, j, data.side == "out")
			end
		end
		if not key then
			return
		end
		local k = key
		local env = s.document.source.channels.envelope
		local beforeEnvelope = if env then Curve.evaluate(env, k.t) else 0
		local selectedIds = Edits.ids(s.selection, k.id)
		local original = s.document
		local enLow, enHigh = -math.huge, math.huge
		if i <= 2 then
			local low, high, envelopeError =
				Edits.deltaBounds(original, s.definition, selectedIds, "envelope", true)
			if low == nil or high == nil then
				s.message = envelopeError or "Envelope edit could not be applied."
				s:emit()
				return
			end
			enLow, enHigh = low, high
			if self.edgeBehavior == "Stop" then
				local screenLow, screenHigh =
					Edits.edgeBounds(original, selectedIds, "envelope", fixed.bottom, fixed.top)
				enLow, enHigh = math.max(enLow, screenLow), math.min(enHigh, screenHigh)
			end
		end
		local edge = EdgeDrag.new(
			p,
			fixed,
			size,
			k.value + (if data.side == "lower" then -beforeEnvelope else beforeEnvelope),
			ValueRange.minimum(s.definition),
			ValueRange.maximum(s.definition),
			self.growSpeed,
			nil,
			nil,
			if data.side == "lower" then -1 elseif data.side == "upper" then 1 else nil
		)
		local lastAmount: number? = nil
		local lastSlope = tangentSlope
		local lastPointer = p
		local tangentNeighbor: Types.Key? = nil
		for j, candidate in value.keys do
			if candidate.id == k.id then
				tangentNeighbor = if data.side == "in" then value.keys[j - 1] else value.keys[j + 1]
			end
		end
		local tangentOrigin = Presentation.keyPoint(fixed, size, k, false, s.definition)
		local unitX, unitY =
			(fixed.right - fixed.left) / math.max(1, size.X), (fixed.top - fixed.bottom) / math.max(1, size.Y)
		-- A displaced handle may sit off its true ray. Turn the pointer by that
		-- angle at grab so the first movement continues the current slope without a jump,
		-- then decay smoothly as the handle is pulled back inside the viewport.
		local sideSign = if data.side == "in" then -1 else 1
		local turn = 0
		if data.kind == "Tangent" and data.displaced then
			local trueDir = Vector2.new(sideSign / unitX, -sideSign * tangentSlope / unitY)
			local grab = p - tangentOrigin
			if trueDir.Magnitude > 1e-9 and grab.Magnitude > 1e-6 then
				local rawTurn = math.atan2(trueDir.Y, trueDir.X) - math.atan2(grab.Y, grab.X)
				turn = math.atan2(math.sin(rawTurn), math.cos(rawTurn))
			end
		end
		local grabPoint = p
		if turn ~= 0 then
			local offset = p - tangentOrigin
			local c, n = math.cos(turn), math.sin(turn)
			grabPoint = tangentOrigin + Vector2.new(offset.X * c - offset.Y * n, offset.X * n + offset.Y * c)
		end
		local weightPull: { grab: number, actual: number }? = nil
		if data.kind == "Tangent" and k.weighted and data.displaced then
			local _, _, _, raw = TangentDrag.pointer(
				k,
				tangentNeighbor,
				data.side,
				data.t,
				tangentOrigin,
				grabPoint,
				unitX,
				unitY,
				tangentSlope
			)
			local actual = if data.side == "in" then k.inWeight or 1 / 3 else k.outWeight or 1 / 3
			if raw and raw > 0 then
				weightPull = { grab = raw, actual = actual }
			end
		end
		self:captureEdit()
		if not self:beginEditGesture() then
			return
		end
		self.limitVisual = self.handleVisuals[i]
		self:beginPointer(event, function(point, delta, seconds)
			local dv = -delta.Y / math.max(1, size.Y) * (fixed.top - fixed.bottom)
			local rawAmount = beforeEnvelope + (if data.side == "upper" then dv else -dv)
			if data.kind == "Envelope" then
				local nextBounds: Viewport.Bounds?
				local limited: boolean?
				dv, nextBounds, limited = edge.update(
					point,
					seconds,
					self.edgeBehavior,
					if data.side == "lower" then -enHigh else enLow,
					if data.side == "lower" then -enLow else enHigh
				)
				local amount = beforeEnvelope + (if data.side == "upper" then dv else -dv)
				if self:snapping() then
					amount = Viewport.snap(amount, vs)
				end
				local wanted = amount
				amount = math.clamp(amount, beforeEnvelope + enLow, beforeEnvelope + enHigh)
				self.pendingLimit = if limited or wanted ~= amount
					then {
						owner = s,
						epoch = s.epoch,
						document = original,
						ids = selectedIds,
						delta = amount - beforeEnvelope,
						increasing = rawAmount >= beforeEnvelope,
						visual = self.handleVisuals[i] :: GuiObject?,
					}
					else nil
				if not self.pendingLimit and not s.constraintWork and not s.constraintResult then
					self.bump.release()
				end
				local function applyEnvelopeBounds(boundsValue: Viewport.Bounds?)
					if not boundsValue then
						return
					end
					if s.constraintWork ~= nil then
						-- Stage Grow bounds until the matching Envelope proof commits so the
						-- handle and curve never drop ahead of the updated document.
						self.pendingBounds = { owner = s, epoch = s.epoch, bounds = boundsValue }
					else
						self.pendingBounds = nil
						self.bounds = boundsValue
						self.gridDirty = true
					end
				end
				if amount == lastAmount then
					applyEnvelopeBounds(nextBounds)
					return
				end
				lastAmount = amount
				local edits, err = Edits.plan(
					original,
					s.definition,
					selectedIds,
					k.id,
					"envelope",
					false,
					nil,
					amount - beforeEnvelope,
					self.crossing
				)
				if edits then
					s:queueGesture({
						kind = "EditSelected",
						channel = "envelope",
						edits = edits,
						envelopePrecision = math.max(
							1e-9,
							(fixed.top - fixed.bottom) / math.max(1, size.Y) * 0.25
						),
					})
					applyEnvelopeBounds(nextBounds)
				else
					applyEnvelopeBounds(nextBounds)
					s.message = err or "Envelope edit could not be applied."
				end
			else
				if data.displaced and delta.Magnitude < 0.5 then
					return
				end
				local rawPointer = p + delta
				local pointer = rawPointer
				if turn ~= 0 then
					local effectiveTurn = turn / (1 + delta.Magnitude / 24)
					local rawOffset = rawPointer - tangentOrigin
					local c, n = math.cos(effectiveTurn), math.sin(effectiveTurn)
					local rotated =
						Vector2.new(rawOffset.X * c - rawOffset.Y * n, rawOffset.X * n + rawOffset.Y * c)
					if rawOffset.X * sideSign >= 0.55 and rotated.X * sideSign < 0.55 then
						rotated = Vector2.new(sideSign * 0.55, rotated.Y)
					end
					pointer = tangentOrigin + rotated
				end
				local sign = if data.side == "in" then -1 else 1
				local travel = pointer - lastPointer
				local hold = math.abs(travel.Y) <= 0.05
					and math.abs(travel.X) > 0.05
					and (pointer.X - tangentOrigin.X) * sign < 12
				local command, slope, length = TangentDrag.pointer(
					k,
					tangentNeighbor,
					data.side,
					data.t,
					tangentOrigin,
					pointer,
					unitX,
					unitY,
					lastSlope,
					weightPull,
					hold
				)
				lastSlope, lastPointer = slope, pointer
				self.tangentDisplay = { keyId = k.id, side = data.side, length = length }
				s:queueGesture(command)
			end
		end, function(cancel)
			self:endGesture(cancel)
			if cancel then
				self.bounds = fixed
				self.gridDirty = true
				self:render()
			end
		end, true, nil, data.kind == "Envelope")
		return
	end
	local hit = pressedKey
	local now = os.clock()
	local double = now - self.lastClick <= 0.28 and (p - self.lastPoint).Magnitude <= 8
	local clickAdds = MouseGestures.matches(
		"add",
		self.input:snapshot(event, nil, self.plot),
		self.mouseSettings
	) or (Input.isButton(event, "Left") and double and not self.input:modified(event))
	local shiftClick = MouseGestures.held("multiKey", self.mouseSettings, self.input.modifiers)
	local inserted = false
	local selectionBeforeInsert = s.selection
	local activeBeforeInsert = s.activeId
	if not hit and not shiftClick and clickAdds then
		local success, added = self:insertAt(p, if double then 14 else 6, true)
		if success and added then
			hit, inserted = added, true
			value = s.document.source.channels.value :: Types.ScalarCurve
			self.lastClick = 0
		end
	end
	if hit then
		local k = hit
		local shift = MouseGestures.held("axis", self.mouseSettings, self.input.modifiers)
		local control = not inserted
			and MouseGestures.held("toggleKey", self.mouseSettings, self.input.modifiers)
		local previousSelection, previousActive = table.clone(s.selection), s.activeId
		local ids: { [string]: boolean } = if modifier(self)
			then table.clone(s.selection)
			else if s.selection[k.id] then table.clone(s.selection) else {}
		ids[k.id] = true
		if not control then
			s:select(ids, k.id)
		end
		self:captureEdit()
		local dtMin, dtMax, dvMin, dvMax = -math.huge, math.huge, -math.huge, math.huge
		local axis, moved = AxisDrag.new(shift), false
		local levels: { KeyLevelMagnet.Source } = {}
		local moving: { KeyLevelMagnet.Source } = {}
		local primaryIndex = 0
		for i, key in value.keys do
			if not ids[key.id] then
				table.insert(levels, { time = key.t, value = key.value, index = i })
				continue
			end
			table.insert(moving, { time = key.t, value = key.value, index = i })
			if key.id == k.id then
				primaryIndex = i
			end
			local before, after = value.keys[i - 1], value.keys[i + 1]
			dtMin = math.max(
				dtMin,
				(
					if not self.crossing
							and before
							and not ids[before.id]
						then before.t + Movement.gap(key, before)
						else value.domain.min
				) - key.t
			)
			dtMax = math.min(
				dtMax,
				(
					if not self.crossing
							and after
							and not ids[after.id]
						then after.t - Movement.gap(key, after)
						else value.domain.max
				) - key.t
			)
		end
		local function cancelInsertion()
			if inserted then
				self:endGesture(true)
				s:select(selectionBeforeInsert, activeBeforeInsert)
			end
		end
		local low, high, rangeError = Edits.deltaBounds(s.document, s.definition, ids, "value", true)
		if low == nil or high == nil then
			cancelInsertion()
			s.message = rangeError or "Value edit could not be applied."
			s:emit()
			return
		end
		dvMin, dvMax = low, high
		if self.edgeBehavior == "Stop" then
			local screenLow, screenHigh = Edits.edgeBounds(s.document, ids, "value", fixed.bottom, fixed.top)
			dvMin, dvMax = math.max(dvMin, screenLow), math.min(dvMax, screenHigh)
		end
		if not self:beginEditGesture() then
			cancelInsertion()
			return
		end
		local lowest, highest = k.value, k.value
		for _, key in moving do
			lowest = math.min(lowest, key.value)
			highest = math.max(highest, key.value)
		end
		local edge = EdgeDrag.new(
			p,
			fixed,
			size,
			k.value,
			ValueRange.minimum(s.definition),
			ValueRange.maximum(s.definition),
			self.growSpeed,
			lowest,
			highest
		)
		self.limitVisual = nil
		for j, candidate in value.keys do
			if candidate.id == k.id then
				self.limitVisual = self.markerVisuals[j]
			end
		end
		local gestureDocument = if s.operation then s.operation.gestureBase or s.operation.doc else s.document
		local lastDt, lastDv = 0, 0
		local magnet = KeyLevelMagnet.group(levels, moving, primaryIndex)
		local lastSnap = self:snapping()
		local lastTemporary = MouseGestures.held("temporarySnap", self.mouseSettings, self.input.modifiers)
		self:beginPointer(event, function(_, delta, seconds)
			local snapping = self:snapping()
			local temporary = MouseGestures.held("temporarySnap", self.mouseSettings, self.input.modifiers)
			if snapping ~= lastSnap or temporary ~= lastTemporary then
				magnet = KeyLevelMagnet.group(levels, moving, primaryIndex)
				lastSnap, lastTemporary = snapping, temporary
			end
			if control and not moved and delta.Magnitude < 3 then
				return
			end
			delta = axis.resolve(delta, MouseGestures.held("axis", self.mouseSettings, self.input.modifiers))
			if axis.waiting or (delta == Vector2.zero and not moved) then
				return
			end
			if control and not moved then
				s:select(ids, k.id)
			end
			moved = true
			local dt, dv =
				delta.X / math.max(1, size.X) * (fixed.right - fixed.left),
				-delta.Y / math.max(1, size.Y) * (fixed.top - fixed.bottom)
			if axis.locked == "Vertical" then
				dt = lastDt
			elseif axis.locked == "Horizontal" then
				dv = lastDv
			end
			local rawDv = dv
			local hitLimit = false
			local verticalInput = axis.locked ~= "Horizontal" and delta.Y ~= 0
			if verticalInput then
				local nextBounds: Viewport.Bounds?
				local limited: boolean?
				dv, nextBounds, limited = edge.update(p + delta, seconds, self.edgeBehavior, dvMin, dvMax)
				if limited then
					hitLimit = true
					self:indicateLimit(gestureDocument, ids, "value", dv, rawDv >= 0, self.limitVisual)
				end
				if nextBounds then
					self.bounds = nextBounds
					self.gridDirty = true
				end
			end
			self.dragId = k.id
			local guides: { KeyLevelMagnet.Pair }? = nil
			local magnetic = false
			local frameLow, frameHigh = dvMin, dvMax
			if self.edgeBehavior == "Grow" then
				frameLow = math.max(frameLow, math.min(0, self.bounds.bottom - lowest))
				frameHigh = math.min(frameHigh, math.max(0, self.bounds.top - highest))
			end
			local levelHeld = MouseGestures.held("level", self.mouseSettings, self.input.modifiers)
			-- With Snap on, neighbor levels attract only while the level key is held,
			-- so Time and Value both follow the grid.
			if not temporary and verticalInput and (not snapping or levelHeld) then
				local units = (self.bounds.top - self.bounds.bottom) / math.max(1, size.Y)
				local snapped, _pair
				snapped, _pair, magnetic, guides = magnet(
					dv,
					units,
					frameLow,
					frameHigh,
					MouseGestures.held("level", self.mouseSettings, self.input.modifiers),
					seconds
				)
				dv = snapped
			end
			if snapping then
				if axis.locked ~= "Vertical" then
					dt = Viewport.snap(k.t + dt, ts) - k.t
				end
				if not magnetic and axis.locked ~= "Horizontal" then
					dv = Viewport.snap(k.value + dv, vs) - k.value
				end
			end
			local wantedDv = dv
			dt, dv = math.clamp(dt, dtMin, dtMax), math.clamp(dv, frameLow, frameHigh)
			if wantedDv ~= dv and (self.edgeBehavior ~= "Grow" or wantedDv < dvMin or wantedDv > dvMax) then
				hitLimit = true
				self:indicateLimit(gestureDocument, ids, "value", dv, wantedDv > dv, self.limitVisual)
			end
			if not hitLimit then
				self.bump.release()
			end
			if guides then
				for n, pair in guides do
					local guide = self.levelGuide
					if n > 1 then
						if not self.extraLevelGuides[n - 1] then
							self.extraLevelGuides[n - 1] = KeyLevelGuide.new(self.plot)
						end
						guide = self.extraLevelGuides[n - 1]
					end
					guide.show(
						Viewport.project(self.bounds, size, pair.target.time, pair.target.value),
						Viewport.project(self.bounds, size, pair.key.time + dt, pair.key.value + dv),
						pair.target.index,
						pair.target.value,
						if n == 1
							then self.style.selected
							else self.style.selected:Lerp(self.style.canvas, 0.4)
					)
				end
			else
				self.levelGuide.hide()
			end
			for i, g in self.extraLevelGuides do
				if not guides or i >= #guides then
					g.hide()
				end
			end
			if dt == lastDt and dv == lastDv then
				return
			end
			lastDt, lastDv = dt, dv
			s:queueGesture({
				kind = "Move",
				channel = "value",
				keyId = k.id,
				crossing = self.crossing,
				snapStep = if snapping and axis.locked ~= "Vertical" then self.snapStep else nil,
				ids = ids,
				dt = dt,
				dv = dv,
			})
		end, function(cancel)
			self:endGesture(cancel)
			if cancel then
				self.bounds = fixed
				self.gridDirty = true
				self:render()
			end
			if inserted and cancel then
				s:select(selectionBeforeInsert, activeBeforeInsert)
			elseif control and not moved and not cancel then
				if previousSelection[k.id] then
					previousSelection[k.id] = nil
				else
					previousSelection[k.id] = true
				end
				s:select(
					previousSelection,
					if previousSelection[k.id]
						then k.id
						else if previousActive == k.id then nil else previousActive
				)
			elseif shift and not control and not moved and not cancel and previousSelection[k.id] then
				previousSelection[k.id] = nil
				s:select(previousSelection, if previousActive == k.id then nil else previousActive)
			elseif (shift or control) and cancel then
				s:select(previousSelection, previousActive)
			end
		end, true, nil, true)
		self.keyDrag = self.input.active
		return
	end
	self.lastClick, self.lastPoint = now, p
	local previous = if modifier(self) then table.clone(s.selection) else {}
	s:select(previous, nil)
	self:beginPointer(event, function(current)
		local low = Vector2.new(math.min(p.X, current.X), math.min(p.Y, current.Y))
		local high = Vector2.new(math.max(p.X, current.X), math.max(p.Y, current.Y))
		self.box.Visible = true
		self.box.Position = UDim2.fromOffset(low.X, low.Y)
		self.box.Size = UDim2.fromOffset(high.X - low.X, high.Y - low.Y)
		local ids = table.clone(previous)
		local active: string? = nil
		for _, k in value.keys do
			local at = Presentation.keyPoint(fixed, size, k, false, s.definition)
			if at.X >= low.X and at.X <= high.X and at.Y >= low.Y and at.Y <= high.Y then
				ids[k.id] = true
				active = k.id
			end
		end
		s:select(ids, active)
	end, function(cancel)
		self.box.Visible = false
		if cancel then
			s:select(previous, nil)
		end
	end)
end
return Graph
