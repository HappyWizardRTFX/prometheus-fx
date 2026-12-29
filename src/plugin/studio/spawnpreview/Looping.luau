--!strict
-- Plays effects again and lets an emitter join the next cycle.
local Controller = require(script.Parent.Parent.PreviewController)
local Resolver = require(script.Parent.Parent.SelectionEmitters)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Looping = {}

local function matchesRequest(
	command: Contract.Explicit,
	source: ParticleEmitter?,
	replayOnly: boolean
): boolean
	return (not replayOnly or command.replay) and (source == nil or Helpers.commandCovers(command, source))
end

local function cancelRequests(self: Contract.Preview, source: ParticleEmitter?, replayOnly: boolean)
	if self.request and matchesRequest(self.request, source, replayOnly) then
		self.request = nil
		self.resolveExplicit:cancel()
	end

	for i = #self.requests, 1, -1 do
		if matchesRequest(self.requests[i], source, replayOnly) then
			table.remove(self.requests, i)
		end
	end
end

local function pausedFor(self: Contract.Preview, source: ParticleEmitter): boolean
	return self.pausedReplay ~= nil
		and (
			if self.pausedScope
				then Resolver.contains(self.pausedScope.result, source)
				else self.target == source
		)
end

function Looping.replayingFor(self: Contract.Preview, source: ParticleEmitter?): boolean
	if not source then
		return self.live
	end

	if self.request and matchesRequest(self.request, source, true) then
		return true
	end

	for _, queued in self.requests do
		if matchesRequest(queued, source, true) then
			return true
		end
	end

	if pausedFor(self, source) then
		return self.pausedReplay == true
	end

	local owner = self:_owner(source)
	return owner ~= nil and owner.replayIntent
end

function Looping._muted(self: Contract.Preview, source: ParticleEmitter): boolean
	return self.options.allowed ~= nil and not self.options.allowed(source)
end

-- Solo takes an emitter out of its run until Solo ends. The value tells whether
-- the session already let it go.
function Looping._suspend(self: Contract.Preview, owner: Controller.Controller, source: ParticleEmitter)
	local waiting = self.suspendedBySolo[owner] or {}

	waiting[source] = false
	self.suspendedBySolo[owner] = waiting
end

-- A finite Loop brings its members back with the next cycle. An endless run has
-- no next cycle, so its members return beside it.
function Looping._returnsBeside(
	self: Contract.Preview,
	owner: Controller.Controller,
	source: ParticleEmitter
): boolean
	if Helpers.memberOf(owner, source) ~= nil then
		return false
	end

	return if owner.replayIntent then owner.session.forever else self:inspect(source).forever
end

function Looping._settleSuspended(self: Contract.Preview)
	for owner, waiting in self.suspendedBySolo do
		local leaving: { [ParticleEmitter]: boolean } = {}
		local returning: { [ParticleEmitter]: boolean } = {}

		for source, left in waiting do
			if not Helpers.ownedBy(owner, source) then
				waiting[source] = nil
			elseif not left then
				leaving[source], waiting[source] = true, true
			elseif not self:_muted(source) and owner.session.state ~= "Preparing" then
				waiting[source] = nil

				if self:_returnsBeside(owner, source) then
					returning[source] = true
				end
			end
		end

		if next(leaving) then
			owner.session:suspend(leaving)
		end

		if next(returning) then
			self:_split(owner, returning, owner.kind, owner.replayIntent)
		end

		if not next(waiting) then
			self.suspendedBySolo[owner] = nil
		end
	end
end

function Looping.loopingMember(self: Contract.Preview, source: ParticleEmitter): boolean
	local owner = self:_owner(source)
	return owner ~= nil and owner.replayIntent and owner.session.remaining[source] == true
end

-- A finished member of a repeating group waits for the shared next cycle, which
-- reads its settings again. A run that never ends has no next cycle, and a new
-- endless stream does not have to wait for one.
function Looping._joinsNextCycle(
	self: Contract.Preview,
	owner: Controller.Controller,
	source: ParticleEmitter
): boolean
	local session = owner.session

	if
		not owner.replayIntent
		or session.forever
		or not session.remaining[source]
		or Helpers.memberOf(owner, source) ~= nil
	then
		return false
	end

	local info = self:inspect(source)

	return info.config ~= nil and info.canEmit and not info.forever
end

function Looping.setLayerReplay(self: Contract.Preview, source: ParticleEmitter, value: boolean): boolean
	if self.closed or self.running or not self.visible then
		return false
	end

	if not value then
		cancelRequests(self, source, true)
	end

	if pausedFor(self, source) then
		if not value then
			self.pausedReplay, self.pausedScope = nil, nil
		end

		self:_sync()
		return true
	end

	local owner = self:_owner(source)
	local finished = value
		and owner ~= nil
		and not owner.replayIntent
		and owner.session.player ~= nil
		and owner.session.state ~= "Preparing"
		and Helpers.memberOf(owner, source) == nil

	if owner and not finished and (owner.fixed or not value) then
		local accepted = owner:setReplay(value)
		self:_sync()
		return accepted
	end

	if value then
		local roots: { Instance } = { source }
		return self:replayExplicit(true, roots, "Single")
	end

	self:_sync()
	return true
end

function Looping.replayExplicit(
	self: Contract.Preview,
	value: boolean,
	roots: { Instance }?,
	kind: string?
): boolean
	if value then
		if not roots and self.pausedReplay ~= nil then
			return self:setReplay(true)
		end

		return self:emitExplicit(
			roots or self:_roots(self.group),
			"Panel",
			kind or (if self.group then "Parent" else "Single"),
			true
		)
	end

	if self.pendingReplay then
		cancelRequests(self, nil, true)
	end

	return self:setReplay(false)
end

return Looping
