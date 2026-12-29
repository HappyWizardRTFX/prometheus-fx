--!strict
-- What several modules of this folder use.
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Controller = require(script.Parent.Parent.PreviewController)
local Session = require(script.Parent.Parent.PreviewSession)
local Resolver = require(script.Parent.Parent.SelectionEmitters)
local Contract = require(script.Parent.Contract)

local Helpers = {}

function Helpers.ownedBy(control: Controller.Controller, source: ParticleEmitter): boolean
	local result = control.snapshot

	return control:canStop()
		and (
			(result ~= nil and Resolver.contains(result, source))
			or (control.resolving and Resolver.covers(control.roots, source))
		)
end

function Helpers.commandCovers(command: Contract.Explicit, source: ParticleEmitter): boolean
	return not (command.excluded and command.excluded[source]) and Resolver.covers(command.roots, source)
end

function Helpers.memberOf(control: Controller.Controller, source: ParticleEmitter): Session.Member?
	for _, member in control.session.members do
		if member.source == source and not member.retired then
			return member
		end
	end

	return nil
end

function Helpers.streamReachesPositiveRate(stream: Schema.Stream, cutoff: number?): boolean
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

function Helpers.hasPlayableStream(self: Contract.Preview, source: ParticleEmitter): boolean
	if self.ports.muted and self.ports.muted(source) then
		return false
	end

	local raw = self.readConfig(source)
	if not raw or raw.version ~= Schema.version then
		return false
	end

	local config = raw :: Schema.ConfigV2
	local cutoff = if config.onFinish == "Kill" then config.vanishAt else nil
	if config.stream and Helpers.streamReachesPositiveRate(config.stream, cutoff) then
		return true
	end

	if config.moreStreams then
		for _, extra in config.moreStreams do
			if Helpers.streamReachesPositiveRate(extra, cutoff) then
				return true
			end
		end
	end

	return false
end

return Helpers
