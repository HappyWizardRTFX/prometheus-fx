--!strict
-- Adds and deletes points, and begins and ends an edit.
local PanelScale = require(script.Parent.Parent.PanelScale)
local ValueRange = require(script.Parent.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Stats = require(script.Parent.Parent.Parent.Shared.curves.CurveStats)
local Gui = require(script.Parent.Parent.Gui)
local Viewport = require(script.Parent.Parent.Viewport)
local Presentation = require(script.Parent.Parent.GraphPresentation)
local Geometry = require(script.Parent.Parent.GraphGeometry)
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Commands = require(script.Parent.Parent.Parent.editor.Commands)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Editing = {}

function Editing.snapping(self: Contract.Graph): boolean
	return self.snap ~= MouseGestures.held("temporarySnap", self.mouseSettings, self.input.modifiers)
end

function Editing.captureEdit(self: Contract.Graph)
	local s = self.session
	if not s or self.editBefore or not s:isEditable() then
		return
	end

	local d = s.definition.domain
	self.editBefore = Stats.bounds(s.document.source, d.min, d.max, s.definition)
	self.editFocus = self:focusExtent(s.selection)
end

function Editing.setHovered(self: Contract.Graph, id: string?)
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

function Editing.deleteHovered(self: Contract.Graph, point: Vector2)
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

function Editing.deleteSelected(self: Contract.Graph): boolean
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

function Editing.endGesture(self: Contract.Graph, cancel: boolean)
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

function Editing.beginEditGesture(self: Contract.Graph): boolean
	self.input:finish(true)
	self.bump.release()
	local s = self.session
	if not s or not s:begin() then
		return false
	end

	Helpers.promotePendingBounds(self)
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

function Editing.lineTime(self: Contract.Graph, point: Vector2, radius: number): number?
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
function Editing.valueStep(self: Contract.Graph, bounds: Viewport.Bounds, size: Vector2): number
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

function Editing.hoverPoint(self: Contract.Graph, point: Vector2)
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

function Editing.insertAt(
	self: Contract.Graph,
	point: Vector2,
	radius: number,
	hold: boolean?
): (boolean, Types.Key?)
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

return Editing
