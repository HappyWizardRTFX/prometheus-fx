--!strict
-- What several modules of this folder use.
local Contract = require(script.Parent.Contract)

local Helpers = {}

function Helpers.notify(self: Contract.Session)
	if self.ports.changed and not self.closed then
		local ok = pcall(self.ports.changed)
		if not ok then
			self.notifyFailures += 1
		end
	end
end

function Helpers.now(self: Contract.Session): number?
	local ok, value = pcall(self.ports.now or os.clock)

	return if ok
			and type(value) == "number"
			and value == value
			and math.abs(value) < math.huge
		then value
		else nil
end

function Helpers.elapsed(self: Contract.Session): boolean
	if not self.t0 then
		return true
	end

	local time = Helpers.now(self)
	if not time then
		return false
	end

	self.elapsed = math.max(self.elapsed, time - self.t0, 0)
	return true
end

function Helpers.current(scope: Contract.Scope): boolean
	if not scope.current then
		return true
	end

	local ok, value = pcall(scope.current)
	return ok and value == true
end

function Helpers.valid(scope: Contract.Scope, source: ParticleEmitter): boolean
	if not source:IsDescendantOf(workspace) then
		return false
	end

	local ok, value = pcall(scope.valid, source)
	return ok and value == true
end

-- Solo mutes a member only for a while. A repeating member keeps its place and
-- joins the first cycle that starts after Solo lets it play again.
function Helpers.waitsForSolo(self: Contract.Session, scope: Contract.Scope, source: ParticleEmitter): boolean
	local allowed = self.ports.allowed

	return self.replay and allowed ~= nil and Helpers.valid(scope, source) and not allowed(source)
end

function Helpers.releaseTarget(self: Contract.Session, release: (() -> ())?)
	if release and not pcall(release) then
		self.cleanupFailures += 1
	end
end

function Helpers.releaseRetained(self: Contract.Session)
	local retained = self.retained
	self.retained = {}

	for _, target in retained do
		Helpers.releaseTarget(self, target.release)
	end
end

function Helpers.retire(self: Contract.Session, member: Contract.Member, reuse: boolean?)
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
		Helpers.releaseTarget(self, release)
	end
end

return Helpers
