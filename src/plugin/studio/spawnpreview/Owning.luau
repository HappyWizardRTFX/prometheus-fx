--!strict
-- Finds which preview an emitter belongs to.
local Player = require(script.Parent.Parent.Parent.Runtime.Player)
local Controller = require(script.Parent.Parent.PreviewController)
local Config = require(script.Parent.Parent.PreviewConfig)
local Resolver = require(script.Parent.Parent.SelectionEmitters)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Owning = {}

function Owning._owner(self: Contract.Preview, source: ParticleEmitter): Controller.Controller?
	if Helpers.ownedBy(self.controller, source) then
		return self.controller
	end

	for _, candidate in self.companions do
		if Helpers.ownedBy(candidate, source) then
			return candidate
		end
	end

	return nil
end

-- The run that owns a group's members, so its clock is the one on screen.
function Owning.groupController(self: Contract.Preview, members: { ParticleEmitter }?): Controller.Controller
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

function Owning.ownsExplicit(self: Contract.Preview, source: ParticleEmitter?): boolean
	if source then
		local owner = self:_owner(source)
		if
			owner and owner.fixed
			or self.pausedScope and Resolver.contains(self.pausedScope.result, source)
		then
			return true
		end

		if self.request and Helpers.commandCovers(self.request, source) then
			return true
		end

		for _, queued in self.requests do
			if Helpers.commandCovers(queued, source) then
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

function Owning.inspect(self: Contract.Preview, source: ParticleEmitter): Config.Info
	return Config.inspect(source, self.readConfig, self.features, self.options.allowed, nil, nil, true)
end

-- The run of one emitter, whichever controller owns it. A group view follows
-- the whole run that contains its leader.
function Owning.handleFor(self: Contract.Preview, source: ParticleEmitter?, whole: boolean?): Player.Handle?
	local owner = if source then self:_owner(source) else nil
	if not owner or not source then
		return nil
	end

	if whole then
		return owner.session.handle
	end

	local member = Helpers.memberOf(owner, source)
	return if member and owner.session.handle then member.handle else nil
end

function Owning._dropIdleCompanions(self: Contract.Preview)
	for i = #self.companions, 1, -1 do
		local companion = self.companions[i]
		if not companion:canStop() then
			companion:close()
			table.remove(self.companions, i)
		end
	end
end

-- Take emitters out of earlier runs without touching their neighbors.
function Owning._releaseMembers(self: Contract.Preview, members: { ParticleEmitter })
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
function Owning._split(
	self: Contract.Preview,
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

return Owning
