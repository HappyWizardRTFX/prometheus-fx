--!strict
-- What a press on the graph does.
local PanelScale = require(script.Parent.Parent.PanelScale)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Input = require(script.Parent.Parent.InputAdapter)
local Presentation = require(script.Parent.Parent.GraphPresentation)
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)
local HandleDragging = require(script.Parent.HandleDragging)
local PointDragging = require(script.Parent.PointDragging)

local Pressing = {}

local function panGraph(self: Contract.Graph, event: InputObject, press: Contract.Press)
	local s, fixed, size = press.session, press.bounds, press.size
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
end

-- Finds the point under the mouse. Another click at the same place takes the next of several points.
local function pickPoint(self: Contract.Graph, press: Contract.Press): Types.Key?
	local s, p, value, fixed, size = press.session, press.point, press.value, press.bounds, press.size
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

	return pressedKey
end

-- Handle hit areas are independent of the visible point radius.
local function findHandle(self: Contract.Graph, p: Vector2): number?
	local hitHandle: number? = nil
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

	return hitHandle
end

-- Chooses all points inside the frame that the mouse draws.
local function selectBox(self: Contract.Graph, event: InputObject, press: Contract.Press)
	local s, p, value, fixed, size = press.session, press.point, press.value, press.bounds, press.size
	local previous = if Helpers.modifier(self) then table.clone(s.selection) else {}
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

function Pressing.press(self: Contract.Graph, event: InputObject)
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

	local press: Contract.Press = {
		session = s,
		point = p,
		value = value,
		bounds = fixed,
		size = size,
		timeStep = ts,
		valueStep = vs,
	}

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
		panGraph(self, event, press)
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

	local pressedKey = pickPoint(self, press)
	local hitHandle = if not pressedKey and Input.isButton(event, "Left") then findHandle(self, p) else nil
	if hitHandle then
		HandleDragging.start(self, event, press, hitHandle)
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
			press.value = s.document.source.channels.value :: Types.ScalarCurve
			self.lastClick = 0
		end
	end

	if hit then
		PointDragging.start(self, event, press, hit, inserted, selectionBeforeInsert, activeBeforeInsert)
		return
	end

	self.lastClick, self.lastPoint = now, p
	selectBox(self, event, press)
end

return Pressing
