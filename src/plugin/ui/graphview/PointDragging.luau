--!strict
-- Drags the chosen points of the curve.
local ValueRange = require(script.Parent.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Viewport = require(script.Parent.Parent.Viewport)
local AxisDrag = require(script.Parent.Parent.Parent.editor.AxisDrag)
local KeyLevelMagnet = require(script.Parent.Parent.Parent.editor.KeyLevelMagnet)
local MouseGestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local KeyLevelGuide = require(script.Parent.Parent.KeyLevelGuide)
local Edits = require(script.Parent.Parent.Parent.editor.SelectionEdits)
local EdgeDrag = require(script.Parent.Parent.EdgeDrag)
local Movement = require(script.Parent.Parent.Parent.editor.KeyMovement)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local PointDragging = {}

type Selection = { [string]: boolean }

-- How far the points can move in time, and the points whose level they can snap to.
type Reach = {
	earliest: number,
	latest: number,
	levels: { KeyLevelMagnet.Source },
	moving: { KeyLevelMagnet.Source },
	primaryIndex: number,
}

type Drag = {
	key: Types.Key,
	ids: Selection,
	control: boolean,
	moved: boolean,
	axis: any,
	edge: any,
	reach: Reach,
	lowestChange: number,
	highestChange: number,
	lowest: number,
	highest: number,
	document: Types.Document,
}

local function readReach(self: Contract.Graph, value: Types.ScalarCurve, ids: Selection, k: Types.Key): Reach
	local dtMin, dtMax = -math.huge, math.huge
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

	return {
		earliest = dtMin,
		latest = dtMax,
		levels = levels,
		moving = moving,
		primaryIndex = primaryIndex,
	}
end

-- Shows the lines to the points that are at the same level.
local function showLevels(
	self: Contract.Graph,
	size: Vector2,
	guides: { KeyLevelMagnet.Pair }?,
	dt: number,
	dv: number
)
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
				if n == 1 then self.style.selected else self.style.selected:Lerp(self.style.canvas, 0.4)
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
end

-- Moves the chosen points by the distance the mouse has moved.
local function pointMover(
	self: Contract.Graph,
	press: Contract.Press,
	drag: Drag
): (Vector2, Vector2, number) -> ()
	local s, p, fixed, size = press.session, press.point, press.bounds, press.size
	local ts, vs = press.timeStep, press.valueStep
	local k, ids, control, axis, edge = drag.key, drag.ids, drag.control, drag.axis, drag.edge
	local levels, moving, primaryIndex = drag.reach.levels, drag.reach.moving, drag.reach.primaryIndex
	local dtMin, dtMax = drag.reach.earliest, drag.reach.latest
	local dvMin, dvMax = drag.lowestChange, drag.highestChange
	local lowest, highest, gestureDocument = drag.lowest, drag.highest, drag.document
	local lastDt, lastDv = 0, 0
	local magnet = KeyLevelMagnet.group(levels, moving, primaryIndex)
	local lastSnap = self:snapping()
	local lastTemporary = MouseGestures.held("temporarySnap", self.mouseSettings, self.input.modifiers)

	return function(_: Vector2, delta: Vector2, seconds: number)
		local snapping = self:snapping()
		local temporary = MouseGestures.held("temporarySnap", self.mouseSettings, self.input.modifiers)
		if snapping ~= lastSnap or temporary ~= lastTemporary then
			magnet = KeyLevelMagnet.group(levels, moving, primaryIndex)
			lastSnap, lastTemporary = snapping, temporary
		end

		if control and not drag.moved and delta.Magnitude < 3 then
			return
		end

		delta = axis.resolve(delta, MouseGestures.held("axis", self.mouseSettings, self.input.modifiers))
		if axis.waiting or (delta == Vector2.zero and not drag.moved) then
			return
		end

		if control and not drag.moved then
			s:select(ids, k.id)
		end

		drag.moved = true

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

		showLevels(self, size, guides, dt, dv)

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
	end
end

-- “inserted” means that this press has just created the point; a cancelled drag removes it again.
function PointDragging.start(
	self: Contract.Graph,
	event: InputObject,
	press: Contract.Press,
	k: Types.Key,
	inserted: boolean,
	selectionBeforeInsert: Selection,
	activeBeforeInsert: string?
)
	local s, p, value, fixed, size = press.session, press.point, press.value, press.bounds, press.size
	local shift = MouseGestures.held("axis", self.mouseSettings, self.input.modifiers)

	local control = not inserted and MouseGestures.held("toggleKey", self.mouseSettings, self.input.modifiers)

	local previousSelection, previousActive = table.clone(s.selection), s.activeId
	local ids: { [string]: boolean } = if Helpers.modifier(self)
		then table.clone(s.selection)
		else if s.selection[k.id] then table.clone(s.selection) else {}
	ids[k.id] = true

	if not control then
		s:select(ids, k.id)
	end

	self:captureEdit()
	local axis = AxisDrag.new(shift)
	local reach = readReach(self, value, ids, k)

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

	local dvMin, dvMax = low, high

	if self.edgeBehavior == "Stop" then
		local screenLow, screenHigh = Edits.edgeBounds(s.document, ids, "value", fixed.bottom, fixed.top)
		dvMin, dvMax = math.max(dvMin, screenLow), math.min(dvMax, screenHigh)
	end

	if not self:beginEditGesture() then
		cancelInsertion()
		return
	end

	local lowest, highest = k.value, k.value

	for _, key in reach.moving do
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
	local drag: Drag = {
		key = k,
		ids = ids,
		control = control,
		moved = false,
		axis = axis,
		edge = edge,
		reach = reach,
		lowestChange = dvMin,
		highestChange = dvMax,
		lowest = lowest,
		highest = highest,
		document = gestureDocument,
	}

	self:beginPointer(event, pointMover(self, press, drag), function(cancel)
		self:endGesture(cancel)

		if cancel then
			self.bounds = fixed
			self.gridDirty = true
			self:render()
		end

		if inserted and cancel then
			s:select(selectionBeforeInsert, activeBeforeInsert)
		elseif control and not drag.moved and not cancel then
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
		elseif shift and not control and not drag.moved and not cancel and previousSelection[k.id] then
			previousSelection[k.id] = nil
			s:select(previousSelection, if previousActive == k.id then nil else previousActive)
		elseif (shift or control) and cancel then
			s:select(previousSelection, previousActive)
		end
	end, true, nil, true)

	self.keyDrag = self.input.active
end

return PointDragging
