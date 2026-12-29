--!strict
-- Stops the preview and lets emitters go.
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Releasing = {}

function Releasing._release(self: Contract.Session, continuing: boolean?): number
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
		Helpers.retire(self, member)
	end

	if not continuing then
		Helpers.releaseRetained(self)
	end

	return generation
end

function Releasing.stop(self: Contract.Session)
	Helpers.elapsed(self)
	self.replay, self.request, self.remaining = false, nil, {}
	local generation = self:_release()
	if self.generation ~= generation or self.closed then
		return
	end

	self.state, self.message = "Stopped", ""
	Helpers.notify(self)
end

function Releasing._fail(self: Contract.Session, message: string)
	self.replay, self.request, self.remaining = false, nil, {}
	local generation = self:_release()
	if self.generation ~= generation or self.closed then
		return
	end

	self.state, self.message = "Failed", message
	Helpers.notify(self)
end

function Releasing._drop(self: Contract.Session, member: Contract.Member, generation: number)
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

	Helpers.retire(self, member)
	Helpers.notify(self)
end

function Releasing.releaseSources(self: Contract.Session, removed: { [ParticleEmitter]: boolean })
	for source in removed do
		self.remaining[source] = nil
		local retained = self.retained[source]
		if retained then
			self.retained[source] = nil
			Helpers.releaseTarget(self, retained.release)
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

-- Solo closed the working copies of these members. Their neighbors play on, and
-- in a Loop the muted members keep their place.
function Releasing.suspend(self: Contract.Session, muted: { [ParticleEmitter]: boolean })
	local request = self.request

	self:releaseSources(muted)

	if not request or self.request ~= request or not self.replay then
		return
	end

	for source in muted do
		if Helpers.valid(request, source) then
			self.remaining[source] = true
		end
	end
end

function Releasing.close(self: Contract.Session)
	if self.closed then
		return
	end

	Helpers.elapsed(self)
	self.closed, self.replay, self.request, self.remaining = true, false, nil, {}
	self:_release()
	self.state = "Closed"
end

return Releasing
