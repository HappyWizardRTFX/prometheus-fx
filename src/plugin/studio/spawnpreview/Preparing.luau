--!strict
-- Creates the players of the selected emitters.
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Player = require(script.Parent.Parent.Parent.Runtime.Player)
local Controller = require(script.Parent.Parent.PreviewController)
local Session = require(script.Parent.Parent.PreviewSession)
local Config = require(script.Parent.Parent.PreviewConfig)
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local TemporaryEmitter = require(script.Parent.Parent.TemporaryEmitter)
local Overrides = require(script.Parent.Parent.TextureOverrides)
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local Platform = require(script.Parent.Parent.TexturePlatform)
local Contract = require(script.Parent.Contract)

local Preparing = {}

function Preparing._sync(self: Contract.Preview, force: boolean?)
	local core = self.controller.session
	local result = self.controller.snapshot

	local message = if next(self.pendingCleanup)
		then "Preview cleanup is incomplete. Press Stop to retry."
		elseif core.player and core.player.lastFailure ~= "" then core.player.lastFailure
		elseif self.explicitMessage ~= "" then self.explicitMessage
		else self.controller.message

	self.pendingReplay = self.request ~= nil and self.request.replay
	if not self.pendingReplay then
		for _, queued in self.requests do
			if queued.replay then
				self.pendingReplay = true
				break
			end
		end
	end

	local live = self.pendingReplay
		or (if self.pausedReplay ~= nil then self.pausedReplay else self.controller.replayIntent)

	local changed = self.player ~= core.player
		or self.handle ~= core.handle
		or self.repeatAt ~= core.gapAt
		or self.live ~= live
		or self.message ~= message
		or self.resolved ~= result

	self.player, self.handle, self.repeatAt = core.player, core.handle, core.gapAt
	self.live, self.message = live, message
	if self.resolved ~= result then
		self.resolved = result
		self.targets = if result then table.clone(result.members) else {}
	end

	if (changed or force) and self.ports.changed and not self.closed then
		self.ports.changed(self.message)
	end
end

function Preparing._newController(self: Contract.Preview): Controller.Controller
	local playerOptions = table.clone(self.options)
	playerOptions.allowed = function(emitter)
		local source = self.copySources[emitter] or emitter
		return not self.options.allowed or self.options.allowed(source)
	end

	local emit: (ParticleEmitter, number) -> () = playerOptions.emit
		or function(e: ParticleEmitter, count: number): ()
			e:Emit(count)
		end

	local clear: (ParticleEmitter) -> () = playerOptions.clear
		or function(e: ParticleEmitter): ()
			e:Clear()
		end

	playerOptions.emit = function(e, count)
		emit(e, count)
		local copy = Overrides.copy(e)
		if copy then
			emit(copy, count)
		end
	end

	playerOptions.clear = function(e)
		clear(e)
		local copy = Overrides.copy(e)
		if copy then
			clear(copy)
		end
	end

	local control: Controller.Controller
	control = Controller.new({
		reader = self.readConfig,
		features = self.features,
		allowed = self.options.allowed,
		player = playerOptions,
		selection = self.ports.selection,
		resolver = self.ports.resolver,
		now = self.ports.now or (if self.options.manual or self.ports.limitEditHitches
			then function()
				return self.clock
			end
			else os.clock),
		preflight = if self.ports.previewWritable
			then function(sources)
				return self:_preflight(sources)
			end
			else nil,
		guard = if self.ports.previewWritable
			then function(source, config)
				if config.version == Schema.version and (config :: Schema.ConfigV2).lifeEither then
					local permit = assert(self.ports.previewWritable, "Preview recovery guard is missing.")
					local allowed, reason = permit()
					if not allowed then
						return false, reason
					end

					return SourceEnabled.available(source)
				end

				return true, nil
			end
			else nil,
		native = function(source, kind)
			-- Emit all and a parent Emit may play disabled plain streams. Enabled
			-- streams stay native because Roblox already emits them.
			return kind == "Selection" or (kind == "Parent" and source == self.target)
		end,

		prepare = function(source, config)
			return self:_prepare(control, source, config)
		end,

		activated = function(player)
			self:_observe(player, control.session)
		end,

		changed = function()
			if control and control ~= self.controller and control.message ~= "" then
				self.explicitMessage = control.message
			end

			self:_sync(true)
		end,
	})

	control:context(self.visible, self.running)
	return control
end

function Preparing._isolated(self: Contract.Preview): (boolean, string?)
	if self.ports.isolated then
		return self.ports.isolated()
	end

	return Platform.isolated()
end

function Preparing._preflight(self: Contract.Preview, sources: { ParticleEmitter }): (boolean, string?)
	local permit = assert(self.ports.previewWritable, "Preview recovery guard is missing.")
	local affected: { ParticleEmitter } = {}

	for _, source in sources do
		local schedule = source:GetAttribute(Schema.scheduleKey)
		if
			source:GetAttribute("PFXLifeEither") ~= nil
			or (type(schedule) == "string" and string.find(schedule, "life", 1, true))
		then
			local info = Config.inspect(source, self.readConfig, self.features, self.options.allowed)
			local config = info.config
			if config and config.version == Schema.version and (config :: Schema.ConfigV2).lifeEither then
				table.insert(affected, source)
			end
		end
	end

	if #affected == 0 then
		return true, nil
	end

	local allowed, reason = permit(true)
	if not allowed then
		return false, reason
	end

	for _, source in affected do
		local available, why = SourceEnabled.available(source)
		if not available then
			return false, source.Name .. ": " .. (why or "Preview recovery is unavailable.")
		end
	end

	return true, nil
end

function Preparing._prepare(
	self: Contract.Preview,
	owner: Controller.Controller,
	source: ParticleEmitter,
	config: Schema.PlaybackConfig
): Session.Target
	if config.version ~= Schema.version or not (config :: Schema.ConfigV2).lifeEither then
		return { emitter = source }
	end

	local isolated, explanation = self:_isolated()
	assert(isolated, explanation or "Temporary Lifetime preview is unavailable here.")
	local copy = TemporaryEmitter.new(source)
	copy.setLabelVisible(self.labelVisible)

	if not copy.sync() then
		copy.close()
		error("Temporary Lifetime preview source is unavailable.")
	end

	-- Release belongs to this prepared member, never to its replacement.
	self.copies[source], self.copySources[copy.emitter], self.copyOwners[source] = copy, source, owner

	return {
		emitter = copy.emitter,

		reuse = function(nextConfig)
			return nextConfig.version == Schema.version and (nextConfig :: Schema.ConfigV2).lifeEither ~= nil
		end,

		release = function()
			if self.copies[source] == copy then
				self.copies[source], self.copyOwners[source] = nil, nil
			end

			self.copySources[copy.emitter] = nil
			self.pendingCleanup[copy] = true

			if self:_muted(source) then
				self:_suspend(owner, source)
			end

			copy.close()
			self.pendingCleanup[copy] = nil
		end,
	}
end

function Preparing._observe(self: Contract.Preview, player: Player.Player, session: Session.Session)
	local source = self.target
	if not source then
		return
	end

	local playback = self:copyFor(source) or source
	local run = player.current[playback]
	if not run then
		return
	end

	local config: Schema.PlaybackConfig? = nil

	for _, member in session.members do
		if member.source == source then
			config = member.config
			break
		end
	end

	if not config then
		return
	end

	self.observation:reset(source)
	local previous, tail, elapsed = run.schedule.time, run.tail, run.schedule.time

	local function clock(): number
		local time, remaining = run.schedule.time, run.tail
		if time > previous then
			elapsed = math.max(elapsed, time)
		elseif run.stopped then
			elapsed += math.max(0, tail - remaining)
		end

		previous, tail = time, remaining
		return elapsed
	end

	self.observation:start(
		source,
		config,
		run.handle,
		clock,
		if config.version == Schema.legacyVersion then run.schedule.start else nil
	)
end

function Preparing._roots(self: Contract.Preview, group: boolean): { Instance }
	local target = self.target
	if not target then
		return {}
	end

	-- Explicit sibling scope keeps its meaning; Explorer groups use emitRoots.
	if group and target.Parent then
		local roots: { Instance } = {}

		for _, child in target.Parent:GetChildren() do
			if child:IsA("ParticleEmitter") and not Temporary.marked(child) then
				table.insert(roots, child)
			end
		end

		return roots
	end

	return { target }
end

return Preparing
