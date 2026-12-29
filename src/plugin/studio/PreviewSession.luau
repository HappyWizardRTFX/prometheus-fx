--!strict
-- One preview of an effect. Its parts are in the folder previewsession.
local Signal = require(script.Parent.Parent.Runtime.Signal)
local Contract = require(script.Parent.previewsession.Contract)
local Helpers = require(script.Parent.previewsession.Helpers)
local Starting = require(script.Parent.previewsession.Starting)
local Advancing = require(script.Parent.previewsession.Advancing)
local Releasing = require(script.Parent.previewsession.Releasing)

local Session = {}

Session.__index = Session

export type Scope = Contract.Scope
export type Target = Contract.Target
export type Ports = Contract.Ports
export type Skipped = Contract.Skipped
export type Member = Contract.Member
export type Session = Contract.Session

function Session.new(ports: Contract.Ports?): Contract.Session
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
	}, Session) :: any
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

function Session.emit(self: Contract.Session, scope: Contract.Scope): boolean
	if self.closed or self.state == "Preparing" or not Helpers.current(scope) then
		return false
	end

	local members = unique(scope.members)
	local snapshot: Contract.Scope = {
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

function Session.setReplay(self: Contract.Session, value: boolean, scope: Contract.Scope?): boolean
	if self.closed then
		return false
	end

	self.replay = value

	if not value then
		Helpers.releaseRetained(self)

		if self.state == "ReplayGap" then
			self.gapAt, self.request, self.remaining, self.state = nil, nil, {}, "Ready"
		end

		Helpers.notify(self)
		return true
	end

	if
		self.state == "Active"
		or self.state == "Draining"
		or self.state == "Preparing"
		or self.state == "ReplayGap"
	then
		Helpers.notify(self)
		return true
	end

	if not scope or not self:emit(scope) then
		self.replay = false
		return false
	end

	return true
end

function Session.stats(self: Contract.Session): {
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

-- Stops the preview and lets emitters go.
Session._release = Releasing._release
Session.stop = Releasing.stop
Session._fail = Releasing._fail
Session._drop = Releasing._drop
Session.releaseSources = Releasing.releaseSources
Session.suspend = Releasing.suspend
Session.close = Releasing.close

-- Checks the emitters and starts them together.
Session._begin = Starting._begin
Session._prepare = Starting._prepare

-- Does the work of one frame.
Session._completed = Advancing._completed
Session._advance = Advancing._advance
Session.update = Advancing.update

return Session
