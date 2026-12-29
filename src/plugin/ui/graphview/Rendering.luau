--!strict
-- Draws the curve, its points and its handles.
local PanelScale = require(script.Parent.Parent.PanelScale)
local ValueRange = require(script.Parent.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Parent.Shared.curves.ScalarCurve)
local Viewport = require(script.Parent.Parent.Viewport)
local Presentation = require(script.Parent.Parent.GraphPresentation)
local Contract = require(script.Parent.Contract)
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Gui = require(script.Parent.Parent.Gui)
local Markers = require(script.Parent.Parent.GraphMarkers)
local CurveGrid = require(script.Parent.Parent.CurveGrid)
local TextService = game:GetService("TextService")
local Placement = require(script.Parent.Parent.HandlePlacement)
local Geometry = require(script.Parent.Parent.GraphGeometry)
local GeometryWork = require(script.Parent.Parent.GeometryWork)
local NativeView = require(script.Parent.Parent.NativeScalarView)
local Bump = require(script.Parent.Parent.LimitFeedback)
local EnvelopeConstraint = require(script.Parent.Parent.Parent.editor.EnvelopeConstraint)
local Space = require(script.Parent.Parent.GraphSpace)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Helpers = require(script.Parent.Helpers)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Styles = require(script.Parent.Parent.GraphStyle)

-- What one picture of the graph is made from.
type View = {
	session: Session.Session?,
	source: Types.ValueSource?,
	value: Types.ScalarCurve?,
	envelope: Types.ScalarCurve?,
	native: Types.NativeSnapshot?,
	bounds: Viewport.Bounds,
	size: Vector2,
	style: Styles.Style,
	plotFrame: any,
	active: Types.Key?,
	activePoint: Vector2?,
}

local Rendering = {}

local canvasBottom = require(script.Parent.Parent.PanelLayout).graphBottom

local function segment(line: Frame, a: Vector2, b: Vector2, color: Color3, thickness: number)
	local d = b - a
	line.Visible = d.Magnitude > 0.01
	line.AnchorPoint = Vector2.new(0.5, 0.5)
	line.Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2)
	line.Size = UDim2.fromOffset(d.Magnitude, thickness)
	line.Rotation = math.deg(math.atan2(d.Y, d.X))
	line.BackgroundColor3 = color
end

-- Leaves room for the numbers on the left and fits the canvas into the window.
local function placeCanvas(self: Contract.Graph)
	local rootSize = PanelScale.logicalSize(self.root)
	local left = self.canvas.Position.X.Offset
	local canvasHeight = math.max(0, math.floor(rootSize.Y - Helpers.canvasTop - canvasBottom + 0.0001))

	if rootSize ~= self.gridRoot then
		self.gridDirty = true
	end

	if self.gridDirty and not self.input.active then
		local bottom, top = self.bounds.bottom, self.bounds.top
		local pixels = math.max(1, canvasHeight - 2 * Helpers.plotInset)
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

		left = Helpers.canvasRight
			+ Helpers.axisGap
			+ math.min(math.ceil(widest) + 1, math.max(8, math.floor(rootSize.X / 3)))
		local position = UDim2.fromOffset(left, Helpers.canvasTop)
		if self.canvas.Position ~= position then
			self.canvas.Position = position
		end
	end

	local canvasSize = UDim2.fromOffset(math.max(0, rootSize.X - left - Helpers.canvasRight), canvasHeight)
	if self.canvas.Size ~= canvasSize then
		self.canvas.Size = canvasSize
		self.gridDirty = true
	end
end

-- Reads what has to be drawn. A curve that cannot be edited is shown as Studio stores it.
local function readView(self: Contract.Graph): View
	local s = self.session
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

	return {
		session = s,
		source = source,
		value = value,
		envelope = envelope,
		native = native,
		bounds = b,
		size = size,
		style = style,
		plotFrame = plotFrame,
		active = nil,
		activePoint = nil,
	}
end

-- Shows where the envelope meets the lowest or the highest allowed value.
local function showConstraint(self: Contract.Graph, view: View)
	local s, value, b, size = view.session, view.value, view.bounds, view.size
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
					position = Viewport.project(b, size, Helpers.contactTime(self, witness.t), boundary),
					side = if witness.bound == "Minimum" then -1 else 1,
				})
			end

			self.bump.sync(feedback)

			if not self.input.active then
				self.limitVisual = nil
			end
		end
	end
end

-- Shows a limit that had to wait until the envelope was checked.
local function showPendingLimit(self: Contract.Graph, view: View)
	local s = view.session
	local pending = self.pendingLimit
	if pending and s and not s.constraintWork then
		self.pendingLimit = nil

		if
			pending.owner == s
			and pending.epoch == s.epoch
			and not s.deleted
			and not s.closed
			and not s.constraintError
			and not s.constraintResult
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
end

-- The dashed line at the height of the chosen point needs one part for each dash.
local function makeGuide(self: Contract.Graph, size: Vector2): number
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

	return guideCount
end

local function drawPoints(self: Contract.Graph, view: View)
	local s, value, b, size, style = view.session, view.value, view.bounds, view.size, view.style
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
end

-- Calculates the line of the curve, a small portion in every frame.
local function updateGeometry(self: Contract.Graph, view: View)
	local s, source, native = view.session, view.source, view.native
	local b, size = view.bounds, view.size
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
end

local function drawCurve(self: Contract.Graph, view: View)
	local s, value, b, size, style = view.session, view.value, view.bounds, view.size, view.style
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
end

local function findActive(view: View): (Types.Key?, Vector2?)
	local s, value, b, size = view.session, view.value, view.bounds, view.size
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

	return active, activePoint
end

-- A chosen point above or below the visible part gets a mark at the edge.
local function showEdgeMarker(self: Contract.Graph, view: View)
	local s, size, style = view.session, view.size, view.style
	local active, activePoint = view.active, view.activePoint
	self.edgeMarker.Visible, self.edgeBadge.Visible = false, false

	if active and activePoint and s and s.selection[active.id] then
		local point = activePoint
		if point.Y < -8 or point.Y > size.Y + 8 then
			local above = point.Y < -8
			local x = math.clamp(point.X, 0, math.max(0, size.X)) + 8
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
end

-- Shows the time and the value next to a point that is dragged.
local function showBadges(self: Contract.Graph, view: View)
	local size, active, activePoint = view.size, view.active, view.activePoint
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

		Helpers.paintBadges(self)

		-- The drag badges already show both coordinates of the outside key.
		self.edgeBadge.Visible = false
	end
end

local function showGuide(self: Contract.Graph, view: View, guideCount: number)
	local s, size, style, active = view.session, view.size, view.style, view.active
	local guideY = if view.activePoint then view.activePoint.Y else -1
	local visible = active ~= nil
		and s ~= nil
		and s.selection[active.id] == true
		and guideY >= 0
		and guideY <= size.Y

	local period = math.max(9, size.X / math.max(1, guideCount))

	for i, dash in self.guide do
		dash.Visible = visible and i <= guideCount
		if dash.Visible then
			dash.Position = UDim2.fromOffset((i - 1) * period, guideY)
			dash.Size = UDim2.fromOffset(4, 1)
			dash.BackgroundColor3 = style.selected
		end
	end
end

-- Finds the envelope handles and the tangent handles of the chosen point.
local function readHandles(self: Contract.Graph, view: View)
	local s, value, envelope, active = view.session, view.value, view.envelope, view.active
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
end

local function drawHandles(self: Contract.Graph, view: View)
	local s, b, size, style, plotFrame = view.session, view.bounds, view.size, view.style, view.plotFrame
	local active, activePoint = view.active, view.activePoint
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
			local rawOrigin = Viewport.project(b, size, active.t, active.value)
			local origin = activePoint or rawOrigin
			local p = Viewport.project(b, size, data.t, data.value) + origin - rawOrigin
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
				p = Vector2.new(p.X, math.clamp(p.Y, -2, math.max(-2, size.Y + 2)))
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

-- Whether the graph and every frame around it are switched on.
function Rendering.shown(self: Contract.Graph): boolean
	local node: Instance? = self.root

	while node and node:IsA("GuiObject") do
		if not node.Visible then
			return false
		end

		node = node.Parent
	end

	return true
end

local function draw(self: Contract.Graph)
	Helpers.promotePendingBounds(self)
	placeCanvas(self)
	self:grid()

	local view = readView(self)
	showConstraint(self, view)
	showPendingLimit(self, view)

	local guideCount = makeGuide(self, view.size)
	drawPoints(self, view)
	updateGeometry(self, view)
	drawCurve(self, view)

	view.active, view.activePoint = findActive(view)
	showEdgeMarker(self, view)
	showBadges(self, view)
	showGuide(self, view, guideCount)
	readHandles(self, view)
	drawHandles(self, view)
end

function Rendering.render(self: Contract.Graph)
	-- Reading a size can report the new size at once, in the middle of this drawing.
	-- The drawing already uses that size.
	local outer = self.drawing
	self.drawing = true
	local ok, problem = xpcall(function(): string?
		draw(self)
		return nil
	end, debug.traceback)
	self.drawing = outer

	if not ok then
		error(problem, 0)
	end
end

function Rendering.cancelGeometry(self: Contract.Graph)
	if self.geometryWork then
		self.geometryWork.worker:cancel()
		self.geometryWork = nil
	end
end

return Rendering
