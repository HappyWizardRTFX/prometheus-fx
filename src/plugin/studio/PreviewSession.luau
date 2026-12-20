--!strict
-- One manual Player, advanced by the application's existing update source.
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Player = require(script.Parent.Parent.Runtime.Player)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Signal = require(script.Parent.Parent.Runtime.Signal)
local Config = require(script.Parent.PreviewConfig)
local Session = {}
Session.__index = Session
export type Scope = {
	id: string | number,
	kind: string,
	owner: string,
	members: { ParticleEmitter },
	continuing: { [ParticleEmitter]: boolean }?,
	native: ((ParticleEmitter) -> boolean)?,
	valid: (ParticleEmitter) -> boolean,
	current: (() -> boolean)?,
}
export type Target = {
	emitter: ParticleEmitter,
	release: (() -> ())?,
	reuse: ((Schema.PlaybackConfig) -> boolean)?,
}
export type Ports = {
	reader: Config.Reader?,
	features: Config.Features?,
	allowed: ((ParticleEmitter) -> boolean)?,
	player: Player.Options?,
	now: (() -> number)?,
	prepare: ((ParticleEmitter, Schema.PlaybackConfig) -> Target)?,
	preflight: (({ ParticleEmitter }) -> (boolean, string?))?,
	guard: ((ParticleEmitter, Schema.PlaybackConfig) -> (boolean, string?))?,
	changed: (() -> ())?,
	activated: ((Player.Player, { ParticleEmitter }, Player.Handle, Scope) -> ())?,
	chunk: number?,
}
export type Skipped = { name: string, reason: string }
export type Member = {
	source: ParticleEmitter,
	playback: ParticleEmitter,
	handle: Player.Handle,
	config: Schema.PlaybackConfig,
	release: (() -> ())?,
	reuse: ((Schema.PlaybackConfig) -> boolean)?,
	links: { RBXScriptConnection },
	finished: Signal.Connection?,
	retired: boolean,
	forever: boolean,
	native: boolean,
}
type Preparation = { scope: Scope, members: { ParticleEmitter }, cursor: number, first: boolean }
export type Session = typeof(setmetatable(
	{} :: {
		ports: Ports,
		closed: boolean,
		generation: number,
		state: string,
		message: string,
		replay: boolean,
		player: Player.Player?,
		handle: Player.Handle?,
		request: Scope?,
		preparation: Preparation?,
		members: { Member },
		retained: { [ParticleEmitter]: Target },
		remaining: { [ParticleEmitter]: boolean },
		skipped: { Skipped },
		started: boolean,
		elapsed: number,
		t0: number?,
		gapAt: number?,
		forever: boolean,
		cycle: number,
		identity: string | number?,
		kind: string,
		owner: string,
		found: number,
		accepted: number,
		cleanupFailures: number,
		notifyFailures: number,
		lastNotice: number,
		updating: boolean,
		emissionFailure: string?,
	},
	Session
))
local function notify(self: Session)
	if self.ports.changed and not self.closed then
		local ok = pcall(self.ports.changed)
		if not ok then
			self.notifyFailures += 1
		end
	end
end
local function now(self: Session): number?
	local ok, value = pcall(self.ports.now or os.clock)
	return if ok
			and type(value) == "number"
			and value == value
			and math.abs(value) < math.huge
		then value
		else nil
end
local function elapsed(self: Session): boolean
	if not self.t0 then
		return true
	end
	local time = now(self)
	if not time then
		return false
	end
	self.elapsed = math.max(self.elapsed, time - self.t0, 0)
	return true
end
local function current(scope: Scope): boolean
	if not scope.current then
		return true
	end
	local ok, value = pcall(scope.current)
	return ok and value == true
end
local function valid(scope: Scope, source: ParticleEmitter): boolean
	if not source:IsDescendantOf(workspace) then
		return false
	end
	local ok, value = pcall(scope.valid, source)
	return ok and value == true
end
local function releaseTarget(self: Session, release: (() -> ())?)
	if release and not pcall(release) then
		self.cleanupFailures += 1
	end
end
local function releaseRetained(self: Session)
	local retained = self.retained
	self.retained = {}
	for _, target in retained do
		releaseTarget(self, target.release)
	end
end
local function retire(self: Session, member: Member, reuse: boolean?)
	if member.retired then
		return
	end
	member.retired = true
	for _, link in member.links do
		link:Disconnect()
	end
	table.clear(member.links)
	if member.finished then
		member.finished:Disconnect()
		member.finished = nil
	end
	local release = member.release
	member.release = nil
	if reuse and member.reuse and release then
		self.retained[member.source] = { emitter = member.playback, release = release, reuse = member.reuse }
	else
		releaseTarget(self, release)
	end
end
function Session.new(ports: Ports?): Session
	return setmetatable({
		ports = ports or {},
		closed = false,
		generation = 0,
		state = "Ready",
		message = "",
		replay = false,
		player = nil,
		handle = nil,
		request = nil,
		preparation = nil,
		members = {},
		retained = {},
		remaining = {},
		skipped = {},
		started = false,
		elapsed = 0,
		t0 = nil,
		gapAt = nil,
		forever = false,
		cycle = 0,
		identity = nil,
		kind = "",
		owner = "",
		found = 0,
		accepted = 0,
		cleanupFailures = 0,
		notifyFailures = 0,
		lastNotice = -1,
		updating = false,
		emissionFailure = nil,
	}, Session)
end
function Session._release(self: Session, continuing: boolean?): number
	self.generation += 1
	local generation, player, members = self.generation, self.player, self.members
	self.player, self.handle, self.preparation, self.members, self.t0, self.gapAt =
		nil, nil, nil, {}, nil, nil
	-- Detach owners before native cleanup or completion callbacks can reenter.
	for _, member in members do
		for _, link in member.links do
			link:Disconnect()
		end
		table.clear(member.links)
		if member.finished then
			member.finished:Disconnect()
			member.finished = nil
		end
	end
	if player then
		if not pcall(function()
			player:close()
		end) then
			self.cleanupFailures += 1
		end
		self.cleanupFailures += player.restoreFailures
	end
	for _, member in members do
		retire(self, member)
	end
	if not continuing then
		releaseRetained(self)
	end
	return generation
end
function Session.stop(self: Session)
	elapsed(self)
	self.replay, self.request, self.remaining = false, nil, {}
	local generation = self:_release()
	if self.generation ~= generation or self.closed then
		return
	end
	self.state, self.message = "Stopped", ""
	notify(self)
end
function Session._fail(self: Session, message: string)
	self.replay, self.request, self.remaining = false, nil, {}
	local generation = self:_release()
	if self.generation ~= generation or self.closed then
		return
	end
	self.state, self.message = "Failed", message
	notify(self)
end
local function unique(members: { ParticleEmitter }): { ParticleEmitter }
	local found: { [ParticleEmitter]: boolean } = {}
	local result = {}
	for _, source in members do
		if not found[source] then
			found[source] = true
			table.insert(result, source)
		end
	end
	return result
end
function Session._begin(self: Session, scope: Scope, members: { ParticleEmitter }, first: boolean): boolean
	local generation = self:_release(not first)
	if self.closed or self.generation ~= generation then
		return false
	end
	if not current(scope) then
		releaseRetained(self)
		self.replay, self.request, self.remaining, self.state = false, nil, {}, "Stopped"
		return false
	end
	local options: Player.Options = table.clone(self.ports.player or {})
	options.manual = true
	local emit = options.emit
	options.emit = function(emitter: ParticleEmitter, count: number)
		local ok, problem = pcall(function()
			if emit then
				emit(emitter, count)
			else
				emitter:Emit(count)
			end
			return true
		end)
		if not ok then
			if self.generation == generation then
				self.emissionFailure = ErrorText.clean(problem)
			end
			-- Player isolates failed runs. Preserve that behavior and additionally
			-- surface the fault to this preview session after the shared step.
			error(problem)
		end
	end
	local ok, player = pcall(Player.new, options)
	if not ok then
		self:_fail("Preview player could not be prepared: " .. ErrorText.clean(player))
		return false
	end
	if self.closed or self.generation ~= generation then
		player:close()
		return false
	end
	self.player, self.request = player, scope
	player.features = self.ports.features or Schema.features
	self.preparation = { scope = scope, members = members, cursor = 1, first = first }
	self.state, self.message, self.skipped, self.forever = "Preparing", "", {}, false
	self.identity, self.kind, self.owner = scope.id, scope.kind, scope.owner
	if first then
		self.remaining, self.found, self.cycle = {}, #members, 0
	end
	self.accepted = 0
	self.emissionFailure = nil
	notify(self)
	return self.generation == generation
end
function Session.emit(self: Session, scope: Scope): boolean
	if self.closed or self.state == "Preparing" or not current(scope) then
		return false
	end
	local members = unique(scope.members)
	local snapshot: Scope = {
		id = scope.id,
		kind = scope.kind,
		owner = scope.owner,
		members = table.freeze(table.clone(members)),
		continuing = scope.continuing,
		native = scope.native,
		valid = scope.valid,
		current = scope.current,
	}
	return self:_begin(snapshot, members, true)
end
function Session.setReplay(self: Session, value: boolean, scope: Scope?): boolean
	if self.closed then
		return false
	end
	self.replay = value
	if not value then
		releaseRetained(self)
		if self.state == "ReplayGap" then
			self.gapAt, self.request, self.remaining, self.state = nil, nil, {}, "Ready"
		end
		notify(self)
		return true
	end
	if
		self.state == "Active"
		or self.state == "Draining"
		or self.state == "Preparing"
		or self.state == "ReplayGap"
	then
		notify(self)
		return true
	end
	if not scope or not self:emit(scope) then
		self.replay = false
		return false
	end
	return true
end
function Session._drop(self: Session, member: Member, generation: number)
	if self.closed or self.generation ~= generation or member.retired then
		return
	end
	self.remaining[member.source] = nil
	local player = self.player
	if player then
		local run = player.current[member.playback]
		if run and run.handle == member.handle then
			-- Internal owner retirement does not mean public Kill or source Clear.
			player:_finish(run)
			player:_settle()
		end
	end
	retire(self, member)
	notify(self)
end
function Session.releaseSources(self: Session, removed: { [ParticleEmitter]: boolean })
	for source in removed do
		self.remaining[source] = nil
		local retained = self.retained[source]
		if retained then
			self.retained[source] = nil
			releaseTarget(self, retained.release)
		end
	end
	self.forever = false
	for _, member in self.members do
		if removed[member.source] then
			self:_drop(member, self.generation)
		elseif self.remaining[member.source] and member.forever then
			self.forever = true
		end
	end
end
function Session._prepare(self: Session)
	local work, player = self.preparation, self.player
	if not work or not player then
		return
	end
	local generation, began, processed = self.generation, os.clock(), 0
	local preflight = self.ports.preflight
	if preflight and work.first and work.cursor == 1 then
		local allowed, reason = preflight(work.members)
		if self.generation ~= generation or self.closed then
			return
		end
		if not allowed then
			self:_fail(reason or "Preview recovery is unavailable.")
			return
		end
	end
	local limit = math.clamp(self.ports.chunk or 16, 1, 128)
	while work.cursor <= #work.members and processed < limit do
		if processed > 0 and os.clock() - began >= 0.002 then
			break
		end
		local source = work.members[work.cursor]
		work.cursor += 1
		processed += 1
		if not current(work.scope) then
			self:stop()
			return
		end
		local info = if valid(work.scope, source)
			then Config.inspect(
				source,
				self.ports.reader,
				self.ports.features,
				self.ports.allowed,
				nil,
				self.replay and work.scope.continuing ~= nil and work.scope.continuing[source] == true,
				work.scope.native ~= nil and work.scope.native(source)
			)
			else nil
		if self.generation ~= generation or self.closed then
			return
		end
		if not info or not info.config then
			table.insert(self.skipped, {
				name = source.Name,
				reason = if info
					then info.reason or "Preview is unavailable."
					else "Emitter left the original preview scope.",
			})
			self.remaining[source] = nil
			continue
		end
		local config = info.config
		local blocked: string? = nil
		local prepared, target = pcall(function(): Target
			local retained = self.retained[source]
			if retained then
				self.retained[source] = nil
				if retained.reuse then
					local ok, reusable = pcall(retained.reuse, config)
					if ok and reusable then
						return retained
					end
				end
				releaseTarget(self, retained.release)
			end
			local guard = self.ports.guard
			if guard then
				local allowed, reason = guard(source, config)
				if self.generation ~= generation or self.closed or not current(work.scope) then
					error("Preview context changed during preparation.", 0)
				end
				if not allowed then
					blocked = reason or "Preview recovery changed during preparation."
					error(blocked, 0)
				end
			end
			return if self.ports.prepare then self.ports.prepare(source, config) else { emitter = source }
		end)
		local usable = prepared
			and type(target) == "table"
			and typeof(target.emitter) == "Instance"
			and target.emitter:IsA("ParticleEmitter")
			and target.emitter:IsDescendantOf(workspace)
			and (target.release == nil or type(target.release) == "function")
		if self.closed or self.generation ~= generation then
			if usable then
				releaseTarget(self, target.release)
			end
			return
		end
		if blocked then
			self:_fail(blocked)
			return
		end
		if not usable then
			table.insert(self.skipped, {
				name = source.Name,
				reason = "Preview resources could not be prepared: " .. ErrorText.clean(target),
			})
			self.remaining[source] = nil
			continue
		end
		if not current(work.scope) or not valid(work.scope, source) then
			releaseTarget(self, target.release)
			if not current(work.scope) then
				self:stop()
				return
			end
			self.remaining[source] = nil
			table.insert(
				self.skipped,
				{ name = source.Name, reason = "Emitter left the original preview scope." }
			)
			continue
		end
		local started, handle = pcall(player.play, player, target.emitter, config)
		if not started then
			local run = player.current[target.emitter]
			if run then
				player:_finish(run)
				player:_settle()
			end
			releaseTarget(self, target.release)
			table.insert(
				self.skipped,
				{ name = source.Name, reason = "Preview could not start: " .. ErrorText.clean(handle) }
			)
			self.remaining[source] = nil
			continue
		end
		if self.closed or self.generation ~= generation then
			releaseTarget(self, target.release)
			return
		end
		local member: Member = {
			source = source,
			playback = target.emitter,
			config = config,
			handle = handle,
			release = target.release,
			reuse = target.reuse,
			links = {},
			finished = nil,
			retired = false,
			forever = info.forever,
			native = info.native and info.canEmit,
		}
		table.insert(self.members, member)
		self.remaining[source] = true
		self.forever = self.forever or info.forever
		member.finished = handle.finished:Once(function()
			if self.generation == generation then
				retire(self, member, self.replay and not self.forever and valid(work.scope, source))
			end
		end)
		table.insert(
			member.links,
			source.AncestryChanged:Connect(function()
				if not valid(work.scope, source) then
					self:_drop(member, generation)
				end
			end)
		)
		self.accepted += 1
	end
	if self.generation ~= generation or self.closed or work.cursor <= #work.members then
		return
	end
	releaseRetained(self)
	-- Revalidate prepared ownership before the first shared advance.
	for _, member in self.members do
		if
			not valid(work.scope, member.source)
			or (self.ports.allowed and not self.ports.allowed(member.source))
		then
			table.insert(self.skipped, {
				name = member.source.Name,
				reason = "Emitter is no longer available in this preview scope.",
			})
			self:_drop(member, generation)
			self.accepted -= 1
		end
	end
	if self.generation ~= generation or self.closed then
		return
	end
	if self.accepted == 0 then
		self:_fail("No emitters can be previewed.")
		return
	end
	local time = now(self)
	if not time then
		self:_fail("The preview clock is unavailable.")
		return
	end
	local handles, sources = {}, {}
	for _, member in self.members do
		if not member.retired then
			table.insert(handles, member.handle)
			table.insert(sources, member.source)
		end
	end
	if #handles == 0 then
		self:_fail("No emitters can be previewed.")
		return
	end
	self.preparation, self.t0, self.elapsed, self.started, self.gapAt = nil, time, 0, true, nil
	self.cycle += 1
	self.state, self.lastNotice = "Active", -1
	local handle = Player.group(handles)
	self.handle = handle
	local activated = self.ports.activated
	if activated then
		local ok, problem = pcall(function()
			activated(player, sources, handle, work.scope)
			return true
		end)
		if not ok then
			self:_fail("Preview observation could not start: " .. ErrorText.clean(problem))
			return
		end
	end
	if self.generation ~= generation or self.closed or not current(work.scope) then
		if self.generation == generation then
			self:stop()
		end
		return
	end
	-- Every run was prepared at schedule0; one call activates all participants.
	local advanced, problem = pcall(function()
		player:step(0)
		return true
	end)
	if not advanced then
		self:_fail("Preview activation failed: " .. ErrorText.clean(problem))
		return
	end
	if self.generation == generation and self.emissionFailure then
		self:_fail("Preview emission failed: " .. self.emissionFailure)
		return
	end
	if self.generation == generation then
		notify(self)
	end
end
function Session._completed(self: Session)
	if not elapsed(self) then
		self:_fail("The preview clock is unavailable.")
		return
	end
	local request, canReplay, remaining = self.request, self.replay and not self.forever, self.remaining
	local continuing = canReplay and request ~= nil and current(request)
	local generation = self:_release(continuing)
	if self.closed or self.generation ~= generation then
		return
	end
	if continuing and request and current(request) then
		local time = now(self)
		if not time then
			self:_fail("The preview clock is unavailable.")
			return
		end
		self.request, self.remaining, self.state, self.gapAt = request, remaining, "ReplayGap", time + 0.5
	else
		releaseRetained(self)
		self.request, self.remaining, self.state, self.replay = nil, {}, "Ready", false
	end
	notify(self)
end
function Session._advance(self: Session, dt: number)
	if self.closed then
		return
	end
	if type(dt) ~= "number" or dt ~= dt or dt < 0 or dt == math.huge then
		self:_fail("The preview update interval is invalid.")
		return
	end
	local request = self.request
	if request and not current(request) then
		self:stop()
		return
	end
	if self.state == "Preparing" then
		self:_prepare()
		return
	end
	if self.state == "ReplayGap" then
		local time = now(self)
		if not time then
			self:_fail("The preview clock is unavailable.")
			return
		end
		if self.replay and self.gapAt and time >= self.gapAt and request then
			local members = {}
			for _, source in request.members do
				if self.remaining[source] and valid(request, source) then
					table.insert(members, source)
				end
			end
			if #members == 0 then
				self:_fail("No emitters can be previewed.")
				return
			end
			self:_begin(request, members, false)
		end
		return
	end
	local player, handle = self.player, self.handle
	if not player or not handle then
		return
	end
	local generation = self.generation
	-- Deferred AncestryChanged may arrive after this engine update. Membership
	-- must be valid before any further event, independently of signal delivery.
	if request then
		for _, member in self.members do
			-- Roblox emission replaces an in-memory native stream at once.
			if
				not member.retired
				and (not valid(request, member.source) or (member.native and member.source.Enabled))
			then
				self:_drop(member, generation)
			end
			if self.closed or self.generation ~= generation then
				return
			end
		end
	end
	if not elapsed(self) then
		self:_fail("The preview clock is unavailable.")
		return
	end
	if player.lastFailure ~= "" then
		self.message, self.replay = player.lastFailure, false
	end
	if handle.finished.fired then
		self:_completed()
		return
	end
	local ok, problem = pcall(function()
		player:step(dt)
		return true
	end)
	if not ok then
		self:_fail("Preview update failed: " .. ErrorText.clean(problem))
		return
	end
	if self.closed or self.generation ~= generation then
		return
	end
	if self.emissionFailure then
		self:_fail("Preview emission failed: " .. self.emissionFailure)
		return
	end
	if player.lastFailure ~= "" then
		self.message, self.replay = player.lastFailure, false
	end
	if handle.finished.fired then
		self:_completed()
		return
	end
	self.state = if handle.emissionFinished.fired then "Draining" else "Active"
	local notice = math.floor(self.elapsed * 10)
	if notice ~= self.lastNotice then
		self.lastNotice = notice
		notify(self)
	end
end
function Session.update(self: Session, dt: number)
	if self.closed or self.updating then
		return
	end
	self.updating = true
	local generation = self.generation
	local ok, problem = pcall(function()
		self:_advance(dt)
		return true
	end)
	self.updating = false
	if not ok and not self.closed and self.generation == generation then
		self:_fail("Preview update could not complete: " .. ErrorText.clean(problem))
	end
end
function Session.stats(self: Session): {
	active: number,
	connections: number,
	nativeConnections: number,
	signalSubscriptions: number,
	handles: number,
	preparing: boolean,
	cleanupFailures: number,
	notifyFailures: number,
}
	local stats = if self.player then self.player:stats() else { active = 0, connections = 0 }
	local connections, handles = stats.connections, 0
	local subscriptions = 0
	local function count(signal: Signal.Signal)
		for _, listener in signal.listeners do
			if listener.connection.Connected then
				subscriptions += 1
			end
		end
	end
	for _, member in self.members do
		if not member.retired then
			if member.handle.isPlaying() then
				handles += 1
			end
			for _, link in member.links do
				if link.Connected then
					connections += 1
				end
			end
		end
		count(member.handle.finished)
		count(member.handle.emissionFinished)
	end
	if self.handle then
		count(self.handle.finished)
		count(self.handle.emissionFinished)
	end
	return {
		active = stats.active,
		connections = connections + subscriptions,
		nativeConnections = connections,
		signalSubscriptions = subscriptions,
		handles = handles,
		preparing = self.preparation ~= nil,
		cleanupFailures = self.cleanupFailures,
		notifyFailures = self.notifyFailures,
	}
end
function Session.close(self: Session)
	if self.closed then
		return
	end
	elapsed(self)
	self.closed, self.replay, self.request, self.remaining = true, false, nil, {}
	self:_release()
	self.state = "Closed"
end
return Session
