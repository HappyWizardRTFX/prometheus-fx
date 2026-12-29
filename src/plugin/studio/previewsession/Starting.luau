--!strict
-- Checks the emitters and starts them together.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Player = require(script.Parent.Parent.Parent.Runtime.Player)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Config = require(script.Parent.Parent.PreviewConfig)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Starting = {}

function Starting._begin(
	self: Contract.Session,
	scope: Contract.Scope,
	members: { ParticleEmitter },
	first: boolean
): boolean
	local generation = self:_release(not first)
	if self.closed or self.generation ~= generation then
		return false
	end

	if not Helpers.current(scope) then
		Helpers.releaseRetained(self)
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
	Helpers.notify(self)

	return self.generation == generation
end

-- Prepares what will play for one emitter: the emitter itself or its copy.
-- The second result is false when the whole preview must stop.
local function makeTarget(
	self: Contract.Session,
	work: Contract.Preparation,
	source: ParticleEmitter,
	config: Schema.PlaybackConfig,
	generation: number
): (Contract.Target?, boolean)
	local blocked: string? = nil
	local prepared, target = pcall(function(): Contract.Target
		local retained = self.retained[source]
		if retained then
			self.retained[source] = nil

			if retained.reuse then
				local ok, reusable = pcall(retained.reuse, config)
				if ok and reusable then
					return retained
				end
			end

			Helpers.releaseTarget(self, retained.release)
		end

		local guard = self.ports.guard
		if guard then
			local allowed, reason = guard(source, config)

			if self.generation ~= generation or self.closed or not Helpers.current(work.scope) then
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
			Helpers.releaseTarget(self, target.release)
		end

		return nil, false
	end

	if blocked then
		self:_fail(blocked)
		return nil, false
	end

	if not usable then
		table.insert(self.skipped, {
			name = source.Name,
			reason = "Preview resources could not be prepared: " .. ErrorText.clean(target),
		})

		self.remaining[source] = nil
		return nil, true
	end

	if not Helpers.current(work.scope) or not Helpers.valid(work.scope, source) then
		Helpers.releaseTarget(self, target.release)

		if not Helpers.current(work.scope) then
			self:stop()
			return nil, false
		end

		self.remaining[source] = nil
		table.insert(
			self.skipped,
			{ name = source.Name, reason = "Emitter left the original preview scope." }
		)

		return nil, true
	end

	return target, true
end

-- Starts one emitter at time 0 without showing it yet.
local function startMember(
	self: Contract.Session,
	work: Contract.Preparation,
	player: Player.Player,
	source: ParticleEmitter,
	info: Config.Info,
	config: Schema.PlaybackConfig,
	target: Contract.Target,
	generation: number
): boolean
	local started, handle = pcall(player.play, player, target.emitter, config)
	if not started then
		local run = player.current[target.emitter]
		if run then
			player:_finish(run)
			player:_settle()
		end

		Helpers.releaseTarget(self, target.release)
		table.insert(
			self.skipped,
			{ name = source.Name, reason = "Preview could not start: " .. ErrorText.clean(handle) }
		)

		self.remaining[source] = nil
		return true
	end

	if self.closed or self.generation ~= generation then
		Helpers.releaseTarget(self, target.release)
		return false
	end

	local member: Contract.Member = {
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
			Helpers.retire(
				self,
				member,
				self.replay and not self.forever and Helpers.valid(work.scope, source)
			)
		end
	end)

	table.insert(
		member.links,
		source.AncestryChanged:Connect(function()
			if not Helpers.valid(work.scope, source) then
				self:_drop(member, generation)
			end
		end)
	)

	self.accepted += 1

	return true
end

-- Prepares one emitter. Returns false when the whole preview must stop.
local function prepareMember(
	self: Contract.Session,
	work: Contract.Preparation,
	player: Player.Player,
	source: ParticleEmitter,
	generation: number
): boolean
	if not Helpers.current(work.scope) then
		self:stop()
		return false
	end

	local info = if Helpers.valid(work.scope, source)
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
		return false
	end

	if not info or not info.config then
		table.insert(self.skipped, {
			name = source.Name,
			reason = if info
				then info.reason or "Preview is unavailable."
				else "Emitter left the original preview scope.",
		})

		if Helpers.waitsForSolo(self, work.scope, source) then
			self.remaining[source] = true
		else
			self.remaining[source] = nil
		end

		return true
	end

	local config = info.config
	local target, goesOn = makeTarget(self, work, source, config, generation)
	if not target then
		return goesOn
	end

	return startMember(self, work, player, source, info, config, target, generation)
end

-- Time has passed since the first emitters were prepared, so some may be gone.
local function dropMissing(self: Contract.Session, work: Contract.Preparation, generation: number)
	for _, member in self.members do
		if
			not Helpers.valid(work.scope, member.source)
			or (self.ports.allowed and not self.ports.allowed(member.source))
		then
			table.insert(self.skipped, {
				name = member.source.Name,
				reason = "Emitter is no longer available in this preview scope.",
			})

			local waits = Helpers.waitsForSolo(self, work.scope, member.source)
			self:_drop(member, generation)
			self.accepted -= 1

			if waits and self.generation == generation then
				self.remaining[member.source] = true
			end
		end
	end
end

-- Starts all prepared emitters in the same frame.
local function activate(
	self: Contract.Session,
	work: Contract.Preparation,
	player: Player.Player,
	generation: number,
	mutedCycle: boolean
)
	local time = Helpers.now(self)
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
		if mutedCycle then
			self:_completed()
		else
			self:_fail("No emitters can be previewed.")
		end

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

	if self.generation ~= generation or self.closed or not Helpers.current(work.scope) then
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
		Helpers.notify(self)
	end
end

function Starting._prepare(self: Contract.Session)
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

		if not prepareMember(self, work, player, source, generation) then
			return
		end
	end

	if self.generation ~= generation or self.closed or work.cursor <= #work.members then
		return
	end

	Helpers.releaseRetained(self)

	-- Revalidate prepared ownership before the first shared advance.
	dropMissing(self, work, generation)

	if self.generation ~= generation or self.closed then
		return
	end

	-- A cycle whose last playable member was muted waits like the gap before it.
	local mutedCycle = not work.first and next(self.remaining) ~= nil

	if self.accepted == 0 then
		if mutedCycle then
			self:_completed()
		else
			self:_fail("No emitters can be previewed.")
		end

		return
	end

	activate(self, work, player, generation, mutedCycle)
end

return Starting
