--!strict
-- Does the work of one frame.
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Resolver = require(script.Parent.Parent.SelectionEmitters)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Updating = {}

local backgroundFrame = 0.1

-- A second player may already loop the emitter that is chosen now. It becomes the main one.
local function takeCompanion(self: Contract.Preview, target: ParticleEmitter)
	for i, companion in self.companions do
		if companion.replayIntent and Helpers.ownedBy(companion, target) then
			-- The transport controls and edits follow the selected active layer without restarting either player.
			self.companions[i], self.controller = self.controller, companion
			break
		end
	end
end

local function changeTarget(self: Contract.Preview, target: ParticleEmitter?, panelSingle: boolean)
	if panelSingle and not self.controller.fixed and not self.pausedScope then
		self.controller:stop()
	end

	self.target = target
	self.observation:reset(target)

	if target then
		local owner = self:_owner(target)
		local active = if owner then owner.session else nil
		if active and active.player and active.request then
			self:_observe(active.player, active)
		end
	end

	self.group = false
end

-- An edit can turn an emitter that Roblox plays into one that only PFX can play.
local function takeOverStream(
	self: Contract.Preview,
	target: ParticleEmitter?,
	visible: boolean,
	running: boolean,
	changed: boolean,
	edited: boolean
)
	local wasControlled = self.controlled
	local wasPlayableStream = self.playableStream

	if changed or edited then
		self.controlled = target ~= nil and self.readConfig(target) ~= nil
		self.playableStream = target ~= nil and Helpers.hasPlayableStream(self, target)
	end

	local becameControlled = not wasControlled and self.controlled
	local becamePlayableStream = not changed
		and not wasPlayableStream
		and self.playableStream
		and not self.suspended
	if
		edited
		and not changed
		and target
		and visible
		and not running
		and (becameControlled or becamePlayableStream)
		and self:_owner(target) == nil
		and (target.Enabled or (target:HasTag(Schema.durationTag) and target:HasTag(Schema.tag)))
	then
		-- Roblox was emitting this stream (or an already-controlled 0-rate stream just
		-- gained a reachable non-zero branch). Keep particles on screen.
		local source = target
		task.defer(function()
			if
				not self.closed
				and not self.suspended
				and self.target == source
				and self:_owner(source) == nil
				and (becameControlled or Helpers.hasPlayableStream(self, source))
			then
				self:emitExplicit({ source }, "Panel", "Single")
			end
		end)
	end
end

-- Gives an edit to the particles that are already flying. Returns true when nothing has to restart.
local function editLive(self: Contract.Preview, target: ParticleEmitter, visible: boolean): boolean
	local hotSwapped = false
	local owner = self:_owner(target)
	local member = if owner then Helpers.memberOf(owner, target) else nil
	if member and member.native and target.Enabled and not self.controlled then
		-- Roblox took this stream over. A refresh must not keep an empty Loop.
		self:releaseSources({ [target] = true })
	elseif owner and visible then
		local sources: { [ParticleEmitter]: boolean } = { [target] = true }

		if owner == self.controller then
			for _, entry in owner.session.members do
				if not entry.retired then
					sources[entry.source] = true
				end
			end

			if owner.snapshot then
				for _, source in owner.snapshot.members do
					if not sources[source] and self:_needsRestart(owner, source) then
						sources[source] = true
					end
				end
			end
		end

		local rest = self:_hotSwap(owner, sources)
		hotSwapped = owner == self.controller and next(rest) == nil

		if next(rest) then
			self:_followEndless(owner, rest)
		end
	end

	return hotSwapped
end

-- Starts the loop again with the edited settings.
local function restartLoop(
	self: Contract.Preview,
	target: ParticleEmitter?,
	fixed: Contract.Paused?,
	hotSwapped: boolean
)
	if fixed and not self.pausedScope then
		fixed.continuing = table.clone(self.controller.session.remaining)
	end

	if target and not self.group and self.ports.muted and self.ports.muted(target) then
		if self.pausedReplay == nil then
			self.observation:stop()
			self.pausedReplay, self.pausedScope = true, fixed
			self.controller:stop()
		end
	elseif not hotSwapped or self.pausedReplay ~= nil then
		if fixed then
			self.pausedReplay, self.pausedScope = nil, nil
			self.controller:startResolved(fixed.result, fixed.owner, fixed.kind, true, fixed.continuing)
		else
			self:stop()

			if self:play(self.group) then
				self:setReplay(true)
			end
		end
	end
end

-- Keeps the temporary copies like their emitters and stops those that cannot be copied any more.
local function syncCopies(self: Contract.Preview)
	for source, copy in self.copies do
		local owner = self.copyOwners[source]
		local result = if owner then owner.snapshot else nil
		if owner and result and not Resolver.contains(result, source) then
			local core = owner.session
			for _, member in core.members do
				if member.source == source then
					core:_drop(member, core.generation)
					break
				end
			end

			continue
		end

		local isolated = self:_isolated()
		if not isolated or not copy.sync() then
			if isolated and owner and self:_muted(source) then
				self:_suspend(owner, source)
				continue
			end

			if owner then
				owner:stop()
			end

			self.explicitMessage =
				"Temporary Lifetime preview was removed because its source or isolation changed."
		end
	end
end

-- Moves all players forward. Returns the time step that was really used.
local function advancePlayers(self: Contract.Preview, running: boolean, dt: number): number
	if
		not running
		and dt < math.huge
		and ((self.resumeFrame and dt > 1 / 30) or (self.ports.limitEditHitches and dt >= backgroundFrame))
	then
		dt = 1 / 30
	end

	self.resumeFrame = false

	if dt == dt and dt >= 0 and dt < math.huge then
		self.clock += dt
	end

	self.controller:update(dt)

	for i = #self.companions, 1, -1 do
		local companion = self.companions[i]
		companion:update(dt)

		if not companion:canStop() then
			companion:close()
			table.remove(self.companions, i)
		end
	end

	return dt
end

function Updating.update(
	self: Contract.Preview,
	target: ParticleEmitter?,
	visible: boolean,
	_live: boolean,
	revision: number,
	running: boolean,
	dt: number,
	advance: boolean?
)
	if self.closed then
		return
	end

	local changed, edited = self.target ~= target, self.revision ~= revision
	if changed and target and not self.pausedScope then
		takeCompanion(self, target)
	end

	local panelSingle = self.controller.owner == "Panel" and self.controller.kind ~= "Selection"
	self.visible, self.running = visible, running
	self.controller:context(visible, running)

	for _, companion in self.companions do
		companion:context(visible, running)
	end

	if running and (self.request or #self.requests > 0) then
		self:stop()
	end

	if self.pausedReplay ~= nil and (running or (not self.pausedScope and (changed or not visible))) then
		self:stop()
	end

	if changed then
		changeTarget(self, target, panelSingle)
	end

	self.revision = revision
	takeOverStream(self, target, visible, running, changed, edited)

	local hotSwapped = if edited
			and not changed
			and target
			and not running
		then editLive(self, target, visible)
		else false

	-- Only an existing Loop may refresh its own schedule. A one-shot,
	-- including its particle tail, must finish exactly once.
	local panelLoop = panelSingle
		and self.controller.replayIntent
		and self.controller:canStop()
		and not self.suspended

	local fixed = self.pausedScope
	if not fixed and self.controller.fixed and self.controller.snapshot then
		fixed =
			{ result = self.controller.snapshot, owner = self.controller.owner, kind = self.controller.kind }
	end

	if
		edited
		and not changed
		and visible
		and not running
		and (panelLoop or self.pausedReplay == true)
		and (not fixed or (target ~= nil and Resolver.contains(fixed.result, target)))
	then
		restartLoop(self, target, fixed, hotSwapped)
	end

	if advance == false then
		self:_sync()
		return
	end

	-- Viewport and dock focus events can arrive in either order. Focus or an
	-- explicit command wins within one frame. A lone blur has no global focus
	-- authority, so ordinary Heartbeats continue when the next focus is absent.
	if self.blurReceived or self.focusReceived then
		self.resumeFrame = self.resumeFrame or self.blurReceived or not self.editFocused
		self.editFocused = self.focusReceived
		self.blurReceived, self.focusReceived = false, false
	end

	local paused = not running and not self.editFocused and dt >= backgroundFrame

	syncCopies(self)

	if next(self.suspendedBySolo) then
		self:_settleSuspended()
	end

	if paused then
		self.resumeFrame = true
	else
		dt = advancePlayers(self, running, dt)
	end

	if self.resolveExplicit.message ~= "" then
		self.explicitMessage = self.resolveExplicit.message
		self.resolveExplicit.message = ""
		if self.request and self.request.replay then
			self.pendingReplay = false
		end

		self.request = nil
	end

	self:_resolveNext()

	if
		target
		and not self.controlled
		and self.observation.target == target
		and self.observation:read().elapsed > 0
		and not self:handleFor(target)
	then
		self.observation:reset(target)
	end

	if not paused then
		self.observation:tick(dt)
	end

	self:_sync()

	for index = #self.targets, 1, -1 do
		if self.resolved and not Resolver.contains(self.resolved, self.targets[index]) then
			table.remove(self.targets, index)
		end
	end
end

return Updating
