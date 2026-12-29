--!strict
-- Shows that a value has reached its limit.
local PanelScale = require(script.Parent.Parent.PanelScale)
local ValueRange = require(script.Parent.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Viewport = require(script.Parent.Parent.Viewport)
local Bump = require(script.Parent.Parent.LimitFeedback)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Limits = {}

function Limits.stopFeedback(self: Contract.Graph)
	self.renderer.feedback.stop()
	self.bump.stop()
	self.pendingPulse, self.pendingLimit, self.pendingBounds = nil, nil, nil
	self.limitVisual = nil
	self.lastConstraint = if self.session then self.session.constraintResult else nil
end

function Limits.indicateLimit(
	self: Contract.Graph,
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
					Helpers.contactTime(self, point.t),
					point.value
				),
				side = point.side,
			})
		end
	end

	self.bump.sync(feedback)
end

function Limits.rangeFeedback(self: Contract.Graph, contacts: { ValueRange.Contact }?)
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

return Limits
