--!strict
-- Emit, Play and Stop.
local Controller = require(script.Parent.Parent.PreviewController)
local Resolver = require(script.Parent.Parent.SelectionEmitters)
local Contract = require(script.Parent.Contract)

local Commands = {}

local function sameRoster(control: Controller.Controller, result: Resolver.Result): boolean
	local current = control.snapshot
	if not current or not control:canStop() or #result.members ~= #current.members then
		return false
	end

	for _, source in result.members do
		if not Resolver.contains(current, source) then
			return false
		end
	end

	return true
end

function Commands._admit(self: Contract.Preview, command: Contract.Explicit, result: Resolver.Result)
	local primary = self.controller
	local owner, kind = command.owner, command.kind
	local same = sameRoster(primary, result)
	if same then
		if command.replay then
			primary.fixed = true
			primary:setReplay(true)
			return
		end

		-- Re-Emit is a restart for this exact roster, including identical
		-- members reached through a different Explorer root.
		primary:startResolved(
			result,
			if primary.replayIntent then "Panel" else owner,
			kind,
			primary.replayIntent
		)

		return
	end

	for _, earlier in self.companions do
		if not command.replay and sameRoster(earlier, result) then
			local looping = earlier.replayIntent
			earlier:startResolved(result, if looping then "Panel" else owner, kind, looping)
			return
		end
	end

	if command.replay then
		-- A new explicit Loop owns its selected cohort. Other members of an
		-- earlier run keep their own clocks.
		self:_releaseMembers(result.members)
		primary = self.controller
		if primary.fixed and primary:canStop() then
			table.insert(self.companions, primary)
			primary = self:_newController()
			self.controller = primary
		end

		self.pausedScope, self.pausedReplay = nil, nil
		primary:startResolved(result, "Panel", kind, true)
		return
	end

	local reserved: { ParticleEmitter } = {}
	local membership: { [ParticleEmitter]: boolean } = {}
	local looping: { [Controller.Controller]: { [ParticleEmitter]: boolean } } = {}

	for _, source in result.members do
		local current = self:_owner(source)
		if current and current.fixed and current.replayIntent then
			local sources = looping[current] or {}
			sources[source] = true
			looping[current] = sources
		else
			table.insert(reserved, source)
			membership[source] = true
		end
	end

	if kind == "Selection" then
		-- Emit all never hands a doomed run to rows Roblox already plays.
		local previewable, kept = {}, {}

		for _, source in reserved do
			local info = self:inspect(source)
			if info.config and info.canEmit then
				table.insert(previewable, source)
				kept[source] = true
			end
		end

		if #previewable > 0 or next(looping) ~= nil then
			reserved, membership = previewable, kept
		end
	end

	for control, sources in looping do
		local roster = control.snapshot

		-- A wider group Emit leaves an independent Loop alone while it has
		-- anything else to start. A direct click always restarts its emitter.
		if #reserved == 0 or (kind ~= "Selection" and roster and #roster.members > 1) then
			self:_restartLoop(control, sources, kind)
		end
	end

	if #reserved == 0 and #result.members > 0 then
		return
	end

	self:_releaseMembers(reserved)
	local snapshot = result

	if #reserved ~= #result.members then
		snapshot = table.clone(result)
		snapshot.members, snapshot.membership = table.freeze(reserved), table.freeze(membership)
	end

	primary = self.controller
	local append = (primary.fixed and primary:canStop()) or self.pausedScope ~= nil
	local control = if append then self:_newController() else primary

	if append then
		-- The primary keeps its role; the group card reads its own run.
		table.insert(self.companions, control)
	end

	self.explicitMessage = ""
	control:startResolved(snapshot, owner, kind, false)
end

function Commands._resolveNext(self: Contract.Preview)
	local command = self.requests[1]
	if self.request or not command then
		return
	end

	table.remove(self.requests, 1)
	self.request = command
	self.resolveExplicit:resolve(command.roots, function(result)
		if self.closed or self.request ~= command then
			return
		end

		if not self.running then
			local roster = if command.excluded then Resolver.without(result, command.excluded) else result
			if #result.members == 0 or #roster.members > 0 then
				self:_admit(command, roster)
			end
		end

		self.request = nil
		self:_sync(true)
	end)
end

function Commands.emitExplicit(
	self: Contract.Preview,
	roots: { Instance },
	owner: string,
	kind: string,
	replay: boolean?
): boolean
	if self.closed or self.running or #roots == 0 or (owner == "Panel" and not self.visible) then
		return false
	end

	self.explicitMessage, self.suspended = "", false

	local command: Contract.Explicit =
		{ roots = table.clone(roots), owner = owner, kind = kind, replay = replay == true }
	table.insert(self.requests, command)
	self:_resolveNext()
	self:_sync()

	return true
end

function Commands.playExplicit(self: Contract.Preview, group: boolean?): boolean
	local grouped = group == true
	local started = self:emitExplicit(self:_roots(grouped), "Panel", if grouped then "Parent" else "Single")
	if started then
		self.group = grouped
	end

	return started
end

function Commands.emitRoots(
	self: Contract.Preview,
	roots: { Instance },
	owner: string?,
	kind: string?
): boolean
	if self.closed then
		return false
	end

	local started = self.controller:emit(roots, owner or "Panel", kind or "Selection")
	if started then
		self.observation:stop()
		self.pausedReplay = nil
		self.suspended = false
	end

	self:_sync()
	return started
end

function Commands.play(self: Contract.Preview, group: boolean?): boolean
	local grouped = group == true
	local started = self:emitRoots(self:_roots(grouped), "Panel", if grouped then "Parent" else "Single")
	if started then
		self.group = grouped
	end

	return started
end

function Commands.setReplay(
	self: Contract.Preview,
	value: boolean,
	roots: { Instance }?,
	kind: string?
): boolean
	if self.closed then
		return false
	end

	if self.pausedReplay ~= nil and roots == nil then
		if not value then
			self.pausedReplay, self.pausedScope = nil, nil
		end

		self:_sync()
		return true
	end

	local result = self.controller:setReplay(
		value,
		roots or self:_roots(self.group),
		kind or (if self.group then "Parent" else "Single")
	)
	if result then
		self.suspended = false
	end

	self:_sync()
	return result
end

function Commands.canStop(self: Contract.Preview): boolean
	return self.pausedReplay ~= nil
		or self.request ~= nil
		or #self.requests > 0
		or #self.companions > 0
		or next(self.pendingCleanup) ~= nil
		or self.controller:canStop()
end

function Commands._retryCleanup(self: Contract.Preview)
	for copy in self.pendingCleanup do
		if pcall(copy.close) then
			self.pendingCleanup[copy] = nil
		end
	end
end

function Commands.stop(self: Contract.Preview, _clear: boolean?)
	-- Preview Stop releases ownership; public runtime Complete/Kill is unchanged.
	-- Neither a second click nor frozen particles justify clearing source particles.
	self.suspended = true
	self.pausedReplay, self.pausedScope, self.request = nil, nil, nil
	self.pendingReplay, self.explicitMessage = false, ""
	table.clear(self.requests)
	self.resolveExplicit:cancel()
	self.observation:stop()
	self:_retryCleanup()

	for _, companion in self.companions do
		companion:close()
	end

	table.clear(self.companions)
	table.clear(self.suspendedBySolo)
	self.controller:stop()
	self:_sync()
end

return Commands
