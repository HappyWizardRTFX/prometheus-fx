--!strict
-- Applies an edit while the effect plays.
local Controller = require(script.Parent.Parent.PreviewController)
local Config = require(script.Parent.Parent.PreviewConfig)
local Resolver = require(script.Parent.Parent.SelectionEmitters)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Following = {}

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

function Following._restartLoop(
	self: Contract.Preview,
	owner: Controller.Controller,
	sources: { [ParticleEmitter]: boolean },
	kind: string
)
	self:_split(owner, sources, kind, true)
end

-- A live edit updates playing members in place: the run, its clock and the
-- seconds on screen continue. Returns the members that still need a restart.
function Following._hotSwap(
	self: Contract.Preview,
	owner: Controller.Controller,
	edited: { [ParticleEmitter]: boolean }
): { [ParticleEmitter]: boolean }
	local rest: { [ParticleEmitter]: boolean } = {}
	local player = owner.session.player
	if not owner.snapshot or owner.session.state == "Preparing" or not player then
		return table.clone(edited)
	end

	for source in edited do
		local member = Helpers.memberOf(owner, source)
		if not member then
			rest[source] = true
			continue
		end

		-- A muted run keeps its clock, so it follows edits like its neighbors.
		local info = Config.inspect(source, self.readConfig, self.features, nil, nil, nil, true)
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
function Following.liveEdit(self: Contract.Preview, source: ParticleEmitter?)
	if self.closed or self.running or not self.visible or not source then
		return
	end

	local owner = self:_owner(source)
	if owner then
		self:_hotSwap(owner, { [source] = true })
	end
end

-- An endless Emit has no later cycle for an edit. Finite runs always finish.
function Following._followEndless(
	self: Contract.Preview,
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
			elseif info.forever and info.config and Helpers.hasPlayableStream(self, member.source) then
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

-- Whether an edit has to bring an idle neighbor back into the running group.
function Following._needsRestart(
	self: Contract.Preview,
	owner: Controller.Controller,
	source: ParticleEmitter
): boolean
	if self:_joinsNextCycle(owner, source) then
		return false
	end

	local info = Config.inspect(source, self.readConfig, self.features, self.options.allowed)
	if not info.config or not info.canEmit then
		return false
	end

	for _, member in owner.session.members do
		if member.source == source then
			return not sameValue(info.config, member.config)
		end
	end

	return true
end

-- A group edit can change a Forever schedule, which has no next cycle to
-- pick up the change. Only members already playing can follow an edit.
function Following.refreshGroup(self: Contract.Preview, changedRows: { [ParticleEmitter]: boolean })
	local function refresh(owner: Controller.Controller)
		local edited = self:_hotSwap(owner, changedRows)

		for source in table.clone(edited) do
			if owner.snapshot and Resolver.contains(owner.snapshot, source) and self:_muted(source) then
				self:_suspend(owner, source)
				edited[source] = nil
			elseif self:_joinsNextCycle(owner, source) then
				edited[source] = nil
			end
		end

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

return Following
