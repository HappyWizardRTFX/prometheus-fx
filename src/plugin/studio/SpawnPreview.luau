--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Player = require(script.Parent.Parent.Runtime.Player)
local Snapshot = require(script.Parent.PreviewSnapshot)
local Controller = require(script.Parent.PreviewController)
local Session = require(script.Parent.PreviewSession)
local Config = require(script.Parent.PreviewConfig)
local Resolver = require(script.Parent.SelectionEmitters)
local Temporary = require(script.Parent.TemporaryPreview)
local TemporaryEmitter = require(script.Parent.TemporaryEmitter)
local Overrides = require(script.Parent.TextureOverrides)
local SourceEnabled = require(script.Parent.SourceEnabled)
local Platform = require(script.Parent.TexturePlatform)
local RateLease = require(script.Parent.Parent.Runtime.RateLease)
local LifetimeLease = require(script.Parent.Parent.Runtime.LifetimeLease)
local Preview = {}
local backgroundFrame = 0.1
export type ConfigReader = Config.Reader
export type Ports = {
	features: Config.Features?,
	isolated: (() -> (boolean, string?))?,
	changed: ((string) -> ())?,
	muted: ((ParticleEmitter) -> boolean)?,
	selection: (() -> { Instance })?,
	previewWritable: ((boolean?) -> (boolean, string?))?,
	now: (() -> number)?,
	limitEditHitches: boolean?,
	resolver: Resolver.Ports?,
}
Preview.__index = Preview
type Explicit = {
	roots: { Instance },
	owner: string,
	kind: string,
	replay: boolean,
	excluded: { [ParticleEmitter]: boolean }?,
}
type Paused = {
	result: Resolver.Result,
	owner: string,
	kind: string,
	continuing: { [ParticleEmitter]: boolean }?,
}
export type Preview = typeof(setmetatable(
	{} :: {
		options: Player.Options,
		readConfig: ConfigReader,
		ports: Ports,
		features: Config.Features,
		controller: Controller.Controller,
		companions: { Controller.Controller },
		requests: { Explicit },
		request: Explicit?,
		resolveExplicit: Resolver.Resolver,
		explicitMessage: string,
		pendingReplay: boolean,
		pausedScope: Paused?,
		copyOwners: { [ParticleEmitter]: Controller.Controller },
		copies: { [ParticleEmitter]: TemporaryEmitter.Copy },
		copySources: { [ParticleEmitter]: ParticleEmitter },
		pendingCleanup: { [TemporaryEmitter.Copy]: boolean },
		labelVisible: boolean,
		message: string,
		player: Player.Player?,
		handle: Player.Handle?,
		targets: { ParticleEmitter },
		resolved: Resolver.Result?,
		target: ParticleEmitter?,
		visible: boolean,
		live: boolean,
		running: boolean,
		suspended: boolean,
		editFocused: boolean,
		focusReceived: boolean,
		blurReceived: boolean,
		resumeFrame: boolean,
		pausedReplay: boolean?,
		group: boolean,
		controlled: boolean,
		playableStream: boolean,
		closed: boolean,
		clock: number,
		repeatAt: number?,
		revision: number,
		observation: Snapshot.Snapshot,
	},
	Preview
))
function Preview._sync(self: Preview, force: boolean?)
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
function Preview.new(options: Player.Options?, readConfig: ConfigReader?, ports: Ports?): Preview
	local configured: Ports = ports or {}
	local reader: ConfigReader = readConfig
		or function(emitter: ParticleEmitter)
			local value = Schema.readRuntime(emitter)
			return value
		end
	local self: Preview = setmetatable({
		options = options or {},
		readConfig = reader,
		ports = configured,
		features = configured.features or Schema.features,
		controller = nil :: any,
		companions = {},
		requests = {},
		request = nil,
		resolveExplicit = Resolver.new(configured.resolver),
		explicitMessage = "",
		pendingReplay = false,
		pausedScope = nil,
		copyOwners = {},
		copies = {},
		copySources = {},
		pendingCleanup = {},
		labelVisible = false,
		message = "",
		player = nil,
		handle = nil,
		targets = {},
		resolved = nil,
		target = nil,
		visible = false,
		live = false,
		running = false,
		suspended = false,
		editFocused = true,
		focusReceived = false,
		blurReceived = false,
		resumeFrame = false,
		group = false,
		controlled = false,
		playableStream = false,
		closed = false,
		clock = 0,
		repeatAt = nil,
		revision = -1,
		observation = Snapshot.new(),
	}, Preview)
	self.controller = self:_newController()
	return self
end
function Preview._newController(self: Preview): Controller.Controller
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
function Preview.copyFor(self: Preview, source: ParticleEmitter): ParticleEmitter?
	local copy = self.copies[source]
	return if copy then copy.emitter else nil
end
function Preview.setLabelVisible(self: Preview, visible: boolean)
	if self.closed then
		return
	end
	self.labelVisible = visible
	for _, copy in self.copies do
		copy.setLabelVisible(visible)
	end
end
function Preview._isolated(self: Preview): (boolean, string?)
	if self.ports.isolated then
		return self.ports.isolated()
	end
	return Platform.isolated()
end
function Preview._preflight(self: Preview, sources: { ParticleEmitter }): (boolean, string?)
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
function Preview._prepare(
	self: Preview,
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
			copy.close()
			self.pendingCleanup[copy] = nil
		end,
	}
end
function Preview._observe(self: Preview, player: Player.Player, session: Session.Session)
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
function Preview._roots(self: Preview, group: boolean): { Instance }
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
local function ownedBy(control: Controller.Controller, source: ParticleEmitter): boolean
	local result = control.snapshot
	return control:canStop()
		and (
			(result ~= nil and Resolver.contains(result, source))
			or (control.resolving and Resolver.covers(control.roots, source))
		)
end

function Preview._owner(self: Preview, source: ParticleEmitter): Controller.Controller?
	if ownedBy(self.controller, source) then
		return self.controller
	end
	for _, candidate in self.companions do
		if ownedBy(candidate, source) then
			return candidate
		end
	end
	return nil
end

-- The run that owns a group's members, so its clock is the one on screen.
function Preview.groupController(self: Preview, members: { ParticleEmitter }?): Controller.Controller
	if members then
		local fallback: Controller.Controller? = nil
		for _, source in members do
			local owner = self:_owner(source)
			if owner then
				local handle = owner.session.handle
				if handle and handle.isPlaying() then
					return owner
				end
				fallback = fallback or owner
			end
		end
		if fallback then
			return fallback
		end
	end
	return self.controller
end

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

local function commandCovers(command: Explicit, source: ParticleEmitter): boolean
	return not (command.excluded and command.excluded[source]) and Resolver.covers(command.roots, source)
end

function Preview.ownsExplicit(self: Preview, source: ParticleEmitter?): boolean
	if source then
		local owner = self:_owner(source)
		if
			owner and owner.fixed
			or self.pausedScope and Resolver.contains(self.pausedScope.result, source)
		then
			return true
		end
		if self.request and commandCovers(self.request, source) then
			return true
		end
		for _, queued in self.requests do
			if commandCovers(queued, source) then
				return true
			end
		end
		return false
	end
	return self.pausedScope ~= nil
		or self.request ~= nil
		or (self.controller.fixed and self.controller:canStop())
		or #self.companions > 0
end

local function memberOf(control: Controller.Controller, source: ParticleEmitter): Session.Member?
	for _, member in control.session.members do
		if member.source == source and not member.retired then
			return member
		end
	end
	return nil
end

local function sameValue(a: any, b: any): boolean
	if type(a) ~= "table" or type(b) ~= "table" then
		return a == b
	end
	for key, value in a do
		if not sameValue(value, b[key]) then
			return false
		end
	end
	for key in b do
		if a[key] == nil then
			return false
		end
	end
	return true
end

function Preview.inspect(self: Preview, source: ParticleEmitter): Config.Info
	return Config.inspect(source, self.readConfig, self.features, self.options.allowed, nil, nil, true)
end

-- The run of one emitter, whichever controller owns it. A group view follows
-- the whole run that contains its leader.
function Preview.handleFor(self: Preview, source: ParticleEmitter?, whole: boolean?): Player.Handle?
	local owner = if source then self:_owner(source) else nil
	if not owner or not source then
		return nil
	end
	if whole then
		return owner.session.handle
	end
	local member = memberOf(owner, source)
	return if member and owner.session.handle then member.handle else nil
end

function Preview._dropIdleCompanions(self: Preview)
	for i = #self.companions, 1, -1 do
		local companion = self.companions[i]
		if not companion:canStop() then
			companion:close()
			table.remove(self.companions, i)
		end
	end
end

-- Take emitters out of earlier runs without touching their neighbors.
function Preview._releaseMembers(self: Preview, members: { ParticleEmitter })
	local released: { [Controller.Controller]: { [ParticleEmitter]: boolean } } = {}
	for _, source in members do
		local owner = self:_owner(source)
		if owner and (owner.fixed or owner ~= self.controller) then
			local sources = released[owner] or {}
			sources[source] = true
			released[owner] = sources
		end
	end
	for owner, sources in released do
		owner:releaseSources(sources)
	end
	self:_dropIdleCompanions()
end

-- Restart part of a run in its own player. The rest keeps its clock.
function Preview._split(
	self: Preview,
	owner: Controller.Controller,
	sources: { [ParticleEmitter]: boolean },
	kind: string,
	replay: boolean
)
	local snapshot = assert(owner.snapshot, "The preview roster is unavailable.")
	local skipped, partial = {}, false
	for _, member in snapshot.members do
		if not sources[member] then
			skipped[member], partial = true, true
		end
	end
	local player, command = owner, owner.owner
	if partial then
		owner:releaseSources(sources)
		player = self:_newController()
		if owner == self.controller and replay and self.target and sources[self.target] then
			-- The panel follows the Loop of the emitter it shows.
			self.controller = player
			table.insert(self.companions, owner)
		else
			table.insert(self.companions, player)
		end
	end
	player:startResolved(Resolver.without(snapshot, skipped), command, kind, replay, sources)
end

function Preview._restartLoop(
	self: Preview,
	owner: Controller.Controller,
	sources: { [ParticleEmitter]: boolean },
	kind: string
)
	self:_split(owner, sources, kind, true)
end

-- A live edit updates playing members in place: the run, its clock and the
-- seconds on screen continue. Returns the members that still need a restart.
function Preview._hotSwap(
	self: Preview,
	owner: Controller.Controller,
	edited: { [ParticleEmitter]: boolean }
): { [ParticleEmitter]: boolean }
	local rest: { [ParticleEmitter]: boolean } = {}
	local player = owner.session.player
	if not owner.snapshot or owner.session.state == "Preparing" or not player then
		return table.clone(edited)
	end
	for source in edited do
		local member = memberOf(owner, source)
		if not member then
			rest[source] = true
			continue
		end
		local info = self:inspect(source)
		if not info.config or not info.canEmit then
			rest[source] = true
			continue
		end
		if sameValue(info.config, member.config) then
			continue
		end
		if info.forever ~= member.forever or (member.reuse ~= nil and not member.reuse(info.config)) then
			rest[source] = true
			continue
		end
		local ok, swapped = pcall(player.reconfigure, player, member.playback, info.config)
		if ok and swapped then
			member.config = info.config
			if self.observation.target == source then
				self.observation:reconfigure(info.config)
			end
		else
			rest[source] = true
		end
	end
	return rest
end

-- A drag in progress updates the playing run of its emitter in place. The
-- committed edit later takes the normal refresh path for anything left.
function Preview.liveEdit(self: Preview, source: ParticleEmitter?)
	if self.closed or self.running or not self.visible or not source then
		return
	end
	local owner = self:_owner(source)
	if owner then
		self:_hotSwap(owner, { [source] = true })
	end
end

local hasPlayableStream: (Preview, ParticleEmitter) -> boolean

-- An endless Emit has no later cycle for an edit. Finite runs always finish.
function Preview._followEndless(
	self: Preview,
	owner: Controller.Controller,
	edited: { [ParticleEmitter]: boolean }
)
	if not owner.fixed or owner.replayIntent or not owner.snapshot or owner.session.state == "Preparing" then
		return
	end
	local gone: { [ParticleEmitter]: boolean }, fresh: { [ParticleEmitter]: boolean } = {}, {}
	for _, member in owner.session.members do
		if edited[member.source] and not member.retired then
			local info = self:inspect(member.source)
			if member.forever then
				if not info.config or not info.canEmit then
					gone[member.source] = true
				elseif not sameValue(info.config, member.config) then
					fresh[member.source] = true
				end
			elseif info.forever and info.config and hasPlayableStream(self, member.source) then
				-- Switched from a draining finite run (e.g. Burst) back to an endless Stream.
				fresh[member.source] = true
			end
		end
	end
	if next(gone) then
		self:releaseSources(gone)
	end
	if next(fresh) then
		self:_split(owner, fresh, owner.kind, false)
	end
end

function Preview._admit(self: Preview, command: Explicit, result: Resolver.Result)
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

function Preview._resolveNext(self: Preview)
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

function Preview.emitExplicit(
	self: Preview,
	roots: { Instance },
	owner: string,
	kind: string,
	replay: boolean?
): boolean
	if self.closed or self.running or #roots == 0 or (owner == "Panel" and not self.visible) then
		return false
	end
	self.explicitMessage, self.suspended = "", false
	local command: Explicit =
		{ roots = table.clone(roots), owner = owner, kind = kind, replay = replay == true }
	table.insert(self.requests, command)
	self:_resolveNext()
	self:_sync()
	return true
end

function Preview.playExplicit(self: Preview, group: boolean?): boolean
	local grouped = group == true
	local started = self:emitExplicit(self:_roots(grouped), "Panel", if grouped then "Parent" else "Single")
	if started then
		self.group = grouped
	end
	return started
end

local function matchesRequest(command: Explicit, source: ParticleEmitter?, replayOnly: boolean): boolean
	return (not replayOnly or command.replay) and (source == nil or commandCovers(command, source))
end

local function cancelRequests(self: Preview, source: ParticleEmitter?, replayOnly: boolean)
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

local function pausedFor(self: Preview, source: ParticleEmitter): boolean
	return self.pausedReplay ~= nil
		and (
			if self.pausedScope
				then Resolver.contains(self.pausedScope.result, source)
				else self.target == source
		)
end

function Preview.replayingFor(self: Preview, source: ParticleEmitter?): boolean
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

function Preview.loopingMember(self: Preview, source: ParticleEmitter): boolean
	local owner = self:_owner(source)
	return owner ~= nil and owner.replayIntent and owner.session.remaining[source] == true
end

-- A group edit can change a Forever schedule, which has no next cycle to
-- pick up the change. Only members already playing can follow an edit.
function Preview.refreshGroup(self: Preview, changedRows: { [ParticleEmitter]: boolean })
	local function refresh(owner: Controller.Controller)
		local edited = self:_hotSwap(owner, changedRows)
		if not next(edited) then
			return
		end
		if not owner.replayIntent then
			self:_followEndless(owner, edited)
			return
		end
		local snapshot, active = owner.snapshot, owner.session.remaining
		if not snapshot or not owner.fixed or not next(active) or owner.session.state == "Preparing" then
			return
		end
		local continuing, partial = {}, false
		for member in active do
			if edited[member] then
				continuing[member] = true
			else
				partial = true
			end
		end
		if not next(continuing) then
			return
		end
		local skipped = {}
		for _, member in snapshot.members do
			if not continuing[member] then
				skipped[member] = true
			end
		end
		local player = owner
		if partial then
			-- A row edit must not reset its neighbors' clocks or replay gap.
			owner:releaseSources(continuing)
			player = self:_newController()
			table.insert(self.companions, player)
		end
		player:startResolved(Resolver.without(snapshot, skipped), owner.owner, owner.kind, true, continuing)
	end
	local owners = table.clone(self.companions)
	table.insert(owners, self.controller)
	for _, owner in owners do
		refresh(owner)
	end
	self:_sync()
end

function Preview.setLayerReplay(self: Preview, source: ParticleEmitter, value: boolean): boolean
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
		and memberOf(owner, source) == nil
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

function Preview.replayExplicit(self: Preview, value: boolean, roots: { Instance }?, kind: string?): boolean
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

function Preview.emitRoots(self: Preview, roots: { Instance }, owner: string?, kind: string?): boolean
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
function Preview.play(self: Preview, group: boolean?): boolean
	local grouped = group == true
	local started = self:emitRoots(self:_roots(grouped), "Panel", if grouped then "Parent" else "Single")
	if started then
		self.group = grouped
	end
	return started
end
function Preview.setReplay(self: Preview, value: boolean, roots: { Instance }?, kind: string?): boolean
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
function Preview.canStop(self: Preview): boolean
	return self.pausedReplay ~= nil
		or self.request ~= nil
		or #self.requests > 0
		or #self.companions > 0
		or next(self.pendingCleanup) ~= nil
		or self.controller:canStop()
end
function Preview._retryCleanup(self: Preview)
	for copy in self.pendingCleanup do
		if pcall(copy.close) then
			self.pendingCleanup[copy] = nil
		end
	end
end
function Preview.stop(self: Preview, _clear: boolean?)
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
	self.controller:stop()
	self:_sync()
end
local function excludePending(command: Explicit, removed: { [ParticleEmitter]: boolean }): boolean
	local excluded = command.excluded or {}
	for source in removed do
		excluded[source] = true
	end
	command.excluded = excluded
	for _, root in command.roots do
		if not root:IsA("ParticleEmitter") or not excluded[root] then
			return false
		end
	end
	return true
end
function Preview.releaseSources(self: Preview, removed: { [ParticleEmitter]: boolean })
	if self.request and excludePending(self.request, removed) then
		self.request = nil
		self.resolveExplicit:cancel()
	end
	for i = #self.requests, 1, -1 do
		if excludePending(self.requests[i], removed) then
			table.remove(self.requests, i)
		end
	end
	local paused = self.pausedScope
	if paused then
		paused.result = Resolver.without(paused.result, removed)
		if #paused.result.members == 0 then
			self.pausedScope, self.pausedReplay = nil, nil
		end
	elseif self.target and removed[self.target] then
		self.pausedReplay = nil
	end
	if self.target and removed[self.target] then
		self.observation:stop()
	end
	self.controller:releaseSources(removed)
	for _, companion in table.clone(self.companions) do
		companion:releaseSources(removed)
	end
	self:_dropIdleCompanions()
	self:_sync()
end
function Preview.releaseForApply(self: Preview, target: ParticleEmitter): (boolean, string?)
	if self.closed then
		return false, "The preview controller is closed."
	end
	self:releaseSources({ [target] = true })
	return true, nil
end
function Preview.selectionChanged(self: Preview)
	if self.pausedReplay ~= nil and not self.pausedScope then
		self:stop()
	end
	self.controller:selectionChanged()
	self:_sync()
end
function Preview.setEditFocused(self: Preview, focused: boolean)
	if focused then
		self.focusReceived = true
	else
		self.blurReceived = true
	end
end

local function streamReachesPositiveRate(stream: Schema.Stream, cutoff: number?): boolean
	if cutoff ~= nil and stream.start >= cutoff then
		return false
	end
	if stream.mode == "Once" and stream.forTime <= 0 then
		return false
	end
	if stream.mode == "Repeat" and (stream.on <= 0 or (stream.endless ~= true and stream.times <= 0)) then
		return false
	end
	local rate = stream.rate
	if rate.kind == "Fixed" then
		return rate.a > 0
	elseif rate.kind == "Between" then
		return math.max(rate.min, rate.max) > 0
	end
	return (rate.a > 0 and rate.pick > 0) or (rate.b > 0 and rate.pick < 100)
end
hasPlayableStream = function(self: Preview, source: ParticleEmitter): boolean
	if self.ports.muted and self.ports.muted(source) then
		return false
	end
	local raw = self.readConfig(source)
	if not raw or raw.version ~= Schema.version then
		return false
	end
	local config = raw :: Schema.ConfigV2
	local cutoff = if config.onFinish == "Kill" then config.vanishAt else nil
	if config.stream and streamReachesPositiveRate(config.stream, cutoff) then
		return true
	end
	if config.moreStreams then
		for _, extra in config.moreStreams do
			if streamReachesPositiveRate(extra, cutoff) then
				return true
			end
		end
	end
	return false
end
function Preview.update(
	self: Preview,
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
		for i, companion in self.companions do
			if companion.replayIntent and ownedBy(companion, target) then
				-- The transport controls and edits follow the selected active layer without restarting either player.
				self.companions[i], self.controller = self.controller, companion
				break
			end
		end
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
	self.revision = revision
	local wasControlled = self.controlled
	local wasPlayableStream = self.playableStream
	if changed or edited then
		self.controlled = target ~= nil and self.readConfig(target) ~= nil
		self.playableStream = target ~= nil and hasPlayableStream(self, target)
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
				and (becameControlled or hasPlayableStream(self, source))
			then
				self:emitExplicit({ source }, "Panel", "Single")
			end
		end)
	end
	local hotSwapped = false
	if edited and not changed and target and not running then
		local owner = self:_owner(target)
		local member = if owner then memberOf(owner, target) else nil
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
						sources[source] = true
					end
				end
			end
			local rest = self:_hotSwap(owner, sources)
			hotSwapped = owner == self.controller and next(rest) == nil
			if next(rest) then
				self:_followEndless(owner, rest)
			end
		end
	end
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
			if owner then
				owner:stop()
			end
			self.explicitMessage =
				"Temporary Lifetime preview was removed because its source or isolation changed."
		end
	end
	if paused then
		self.resumeFrame = true
	else
		if
			not running
			and dt < math.huge
			and (
				(self.resumeFrame and dt > 1 / 30) or (self.ports.limitEditHitches and dt >= backgroundFrame)
			)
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
function Preview.stats(self: Preview): { active: number, connections: number, transitions: number }
	local core = self.controller.session
	local state = core:stats()
	local active = state.active
	local connections = state.connections
		+ self.controller.resolver:stats().scheduled
		+ (if self.request then self.resolveExplicit:stats().scheduled else 0)
	local transitions = if core.player then core.player.transitions else 0
	for _, companion in self.companions do
		local stats = companion.session:stats()
		active += stats.active
		connections += stats.connections
		if companion.session.player then
			transitions += companion.session.player.transitions
		end
	end
	return { active = active, connections = connections, transitions = transitions }
end
function Preview.snapshot(self: Preview): Snapshot.Info
	return self.observation:read()
end
local function liveRun(control: Controller.Controller, emitter: ParticleEmitter)
	local player = control.session.player
	local run = if player then player.current[emitter] else nil
	return if run and not run.done then run else nil
end

function Preview.authoredProperty(self: Preview, emitter: ParticleEmitter, property: string): (any, string?)
	if Temporary.is(emitter) then
		return nil, "A temporary preview cannot be saved as an effect preset"
	end
	-- The live run owns these writes. A candidate roster alone cannot establish a lease.
	local run = liveRun(self.controller, emitter)
	if not run then
		for _, companion in self.companions do
			run = liveRun(companion, emitter)
			if run then
				break
			end
		end
	end
	if run then
		if property == "Rate" and run.native then
			return RateLease.snapshot(emitter, run.native, run.original).rate, nil
		elseif property == "Enabled" and run.native then
			return RateLease.snapshot(emitter, run.native, run.original).enabled, nil
		elseif property == "Lifetime" and run.life then
			return LifetimeLease.snapshot(emitter, run.life), nil
		end
	end
	local ok, result = pcall(function()
		return (emitter :: any)[property]
	end)
	return if ok then result else nil, if ok then nil else "Authored " .. property .. " is unavailable"
end
function Preview.timer(self: Preview, target: ParticleEmitter?): string
	return if self.observation.target ~= target
		then "Not started"
		else Snapshot.format(self.observation:read())
end
function Preview.close(self: Preview)
	if self.closed then
		return
	end
	self:stop()
	self.closed = true
	self.resolveExplicit:close()
	self.controller:close()
	self:_retryCleanup()
	self.player, self.handle, self.target, self.targets = nil, nil, nil, {}
	self.observation:reset(nil)
end
return Preview
