--!strict
-- Moves, zooms and fits the visible part of the graph.
local PanelScale = require(script.Parent.Parent.PanelScale)
local ValueRange = require(script.Parent.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Parent.Shared.curves.ScalarCurve)
local Stats = require(script.Parent.Parent.Parent.Shared.curves.CurveStats)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Input = require(script.Parent.Parent.InputAdapter)
local Viewport = require(script.Parent.Parent.Viewport)
local Styles = require(script.Parent.Parent.GraphStyle)
local Presentation = require(script.Parent.Parent.GraphPresentation)
local NativeView = require(script.Parent.Parent.NativeScalarView)
local Framing = require(script.Parent.Parent.CurveFraming)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Viewing = {}

function Viewing.wheel(self: Contract.Graph, event: InputObject)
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

function Viewing.zoomAt(self: Contract.Graph, direction: number, point: Vector2): boolean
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

function Viewing.beginPointer(
	self: Contract.Graph,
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

function Viewing.fixedTime(self: Contract.Graph): boolean
	local s = self.session
	return s ~= nil and s.definition.view ~= nil and s.definition.view.fixedTime
end

function Viewing.panFrom(self: Contract.Graph, fixed: Viewport.Bounds, size: Vector2, delta: Vector2)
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

function Viewing.setSession(
	self: Contract.Graph,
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

function Viewing.setStyle(self: Contract.Graph, style: Styles.Style)
	self.bump.stop()
	self.style = style
	Helpers.paintBadges(self)
	self.paintStyle = nil
	self.gridDirty = true
	self:render()
end

function Viewing.focusExtent(self: Contract.Graph, ids: { [string]: boolean }): Contract.Extent?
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

function Viewing.fit(self: Contract.Graph, selectionOnly: boolean, expandOnly: boolean?)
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
function Viewing.refitEdges(self: Contract.Graph): boolean
	local before, focusBefore = self.editBefore, self.editFocus
	self.editBefore, self.editFocus = nil, nil
	if self.input.active or not before then
		return false
	end

	local s = self.session
	if not s then
		return false
	end

	Helpers.promotePendingBounds(self)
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

return Viewing
