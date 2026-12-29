--!strict
-- Tells the panel what is playing.
local Snapshot = require(script.Parent.Parent.PreviewSnapshot)
local Controller = require(script.Parent.Parent.PreviewController)
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local RateLease = require(script.Parent.Parent.Parent.Runtime.RateLease)
local LifetimeLease = require(script.Parent.Parent.Parent.Runtime.LifetimeLease)
local Contract = require(script.Parent.Contract)

local Reporting = {}

function Reporting.copyFor(self: Contract.Preview, source: ParticleEmitter): ParticleEmitter?
	local copy = self.copies[source]
	return if copy then copy.emitter else nil
end

function Reporting.setLabelVisible(self: Contract.Preview, visible: boolean)
	if self.closed then
		return
	end

	self.labelVisible = visible
	for _, copy in self.copies do
		copy.setLabelVisible(visible)
	end
end

function Reporting.stats(self: Contract.Preview): { active: number, connections: number, transitions: number }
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

function Reporting.snapshot(self: Contract.Preview): Snapshot.Info
	return self.observation:read()
end

local function liveRun(control: Controller.Controller, emitter: ParticleEmitter)
	local player = control.session.player
	local run = if player then player.current[emitter] else nil
	return if run and not run.done then run else nil
end

function Reporting.authoredProperty(
	self: Contract.Preview,
	emitter: ParticleEmitter,
	property: string
): (any, string?)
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

function Reporting.timer(self: Contract.Preview, target: ParticleEmitter?): string
	return if self.observation.target ~= target
		then "Not started"
		else Snapshot.format(self.observation:read())
end

function Reporting.close(self: Contract.Preview)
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

return Reporting
