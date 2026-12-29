--!strict
-- Drags an envelope handle or a tangent handle.
local ValueRange = require(script.Parent.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Parent.Shared.curves.ScalarCurve)
local Viewport = require(script.Parent.Parent.Viewport)
local Presentation = require(script.Parent.Parent.GraphPresentation)
local TangentDrag = require(script.Parent.Parent.Parent.editor.TangentDrag)
local Edits = require(script.Parent.Parent.Parent.editor.SelectionEdits)
local EdgeDrag = require(script.Parent.Parent.EdgeDrag)
local Contract = require(script.Parent.Contract)

local HandleDragging = {}

type Mover = (Vector2, Vector2, number) -> ()

-- Changes the envelope of all chosen points by the distance the handle was moved.
local function envelopeMover(self: Contract.Graph, press: Contract.Press, index: number, k: Types.Key): Mover?
	local s, p, fixed, size = press.session, press.point, press.bounds, press.size
	local data = self.handleData[index]
	local env = s.document.source.channels.envelope
	local beforeEnvelope = if env then Curve.evaluate(env, k.t) else 0
	local selectedIds = Edits.ids(s.selection, k.id)
	local original = s.document
	local low, high, envelopeError = Edits.deltaBounds(original, s.definition, selectedIds, "envelope", true)
	if low == nil or high == nil then
		s.message = envelopeError or "Envelope edit could not be applied."
		s:emit()
		return nil
	end

	local enLow, enHigh = low, high
	if self.edgeBehavior == "Stop" then
		local screenLow, screenHigh =
			Edits.edgeBounds(original, selectedIds, "envelope", fixed.bottom, fixed.top)
		enLow, enHigh = math.max(enLow, screenLow), math.min(enHigh, screenHigh)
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

	return function(point: Vector2, delta: Vector2, seconds: number)
		local dv = -delta.Y / math.max(1, size.Y) * (fixed.top - fixed.bottom)
		local rawAmount = beforeEnvelope + (if data.side == "upper" then dv else -dv)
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
			amount = Viewport.snap(amount, press.valueStep)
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
				visual = self.handleVisuals[index] :: GuiObject?,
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
				envelopePrecision = math.max(1e-9, (fixed.top - fixed.bottom) / math.max(1, size.Y) * 0.25),
			})

			applyEnvelopeBounds(nextBounds)
		else
			applyEnvelopeBounds(nextBounds)
			s.message = err or "Envelope edit could not be applied."
		end
	end
end

-- Turns the tangent toward the mouse. A weighted tangent also changes its length.
local function tangentMover(
	self: Contract.Graph,
	press: Contract.Press,
	index: number,
	k: Types.Key,
	tangentSlope: number
): Mover
	local s, p, value, fixed, size = press.session, press.point, press.value, press.bounds, press.size
	local data = self.handleData[index]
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

	if data.displaced then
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

	if k.weighted and data.displaced then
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

	return function(_: Vector2, delta: Vector2, _: number)
		if data.displaced and delta.Magnitude < 0.5 then
			return
		end

		local rawPointer = p + delta
		local pointer = rawPointer

		if turn ~= 0 then
			local effectiveTurn = turn / (1 + delta.Magnitude / 24)
			local rawOffset = rawPointer - tangentOrigin
			local c, n = math.cos(effectiveTurn), math.sin(effectiveTurn)
			local rotated = Vector2.new(rawOffset.X * c - rawOffset.Y * n, rawOffset.X * n + rawOffset.Y * c)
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
end

function HandleDragging.start(self: Contract.Graph, event: InputObject, press: Contract.Press, index: number)
	local s, value, fixed = press.session, press.value, press.bounds
	local data = self.handleData[index]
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

	local move = if data.kind == "Envelope"
		then envelopeMover(self, press, index, key)
		else tangentMover(self, press, index, key, tangentSlope)
	if not move then
		return
	end

	self:captureEdit()

	if not self:beginEditGesture() then
		return
	end

	self.limitVisual = self.handleVisuals[index]
	self:beginPointer(event, move, function(cancel)
		self:endGesture(cancel)

		if cancel then
			self.bounds = fixed
			self.gridDirty = true
			self:render()
		end
	end, true, nil, data.kind == "Envelope")
end

return HandleDragging
