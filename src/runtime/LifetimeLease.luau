--!strict
-- A run may temporarily override Lifetime, but only while it still owns the
-- value it wrote. This is separate from native Rate/Enabled ownership.
local Lifetime = {}

export type Lease = {
	emitter: ParticleEmitter,
	original: NumberRange,
	last: NumberRange,
	previous: NumberRange?,
	owned: boolean,
	released: boolean,
	connection: RBXScriptConnection?,
	foreign: () -> (),
}

local owners: { [ParticleEmitter]: Lease } = setmetatable({}, { __mode = "k" }) :: any
local writers: { [ParticleEmitter]: number } = setmetatable({}, { __mode = "k" }) :: any
local function writing(emitter: ParticleEmitter): boolean
	return (writers[emitter] or 0) > 0
end

local function write(emitter: ParticleEmitter, value: NumberRange): boolean
	writers[emitter] = (writers[emitter] or 0) + 1

	local ok = pcall(function()
		emitter.Lifetime = value
	end)

	local left = (writers[emitter] or 1) - 1
	if left > 0 then
		writers[emitter] = left
	else
		writers[emitter] = nil
	end

	return ok
end

function Lifetime.snapshot(emitter: ParticleEmitter, prior: Lease?): NumberRange
	if
		prior
		and (not prior.released or writing(emitter))
		and (writing(emitter) or emitter.Lifetime == prior.last or emitter.Lifetime == prior.previous)
	then
		return prior.original
	end

	return emitter.Lifetime
end

function Lifetime.new(emitter: ParticleEmitter, original: NumberRange, foreign: () -> ()): Lease
	local prior = owners[emitter]
	local lease: Lease = {
		emitter = emitter,
		original = original,
		last = emitter.Lifetime,
		owned = prior ~= nil
			and not prior.released
			and prior.owned
			and (emitter.Lifetime == prior.last or emitter.Lifetime == prior.previous),
		released = false,
		foreign = foreign,
	}
	owners[emitter] = lease

	lease.connection = emitter:GetPropertyChangedSignal("Lifetime"):Connect(function()
		if not lease.released and not writing(emitter) and emitter.Lifetime ~= lease.last then
			foreign()
		end
	end)

	return lease
end

function Lifetime.update(lease: Lease, value: NumberRange): boolean
	if lease.released or owners[lease.emitter] ~= lease then
		return false
	end

	local emitter = lease.emitter
	if emitter.Lifetime ~= lease.last then
		lease.foreign()
		return false
	end

	if lease.last == value then
		return true
	end

	lease.owned, lease.previous, lease.last = true, lease.last, value
	assert(write(emitter, value), "PFX could not set temporary Lifetime.")

	if lease.released or owners[emitter] ~= lease then
		return false
	end

	if emitter.Lifetime ~= value then
		lease.foreign()
		return false
	end

	lease.previous = nil
	return true
end

function Lifetime.restore(lease: Lease): boolean
	return Lifetime.update(lease, lease.original)
end

function Lifetime.owns(lease: Lease): boolean
	return not lease.released and owners[lease.emitter] == lease and lease.emitter.Lifetime == lease.last
end

function Lifetime.release(lease: Lease, restoreValue: boolean?): boolean
	if lease.released then
		return true
	end

	lease.released = true
	if lease.connection then
		lease.connection:Disconnect()
		lease.connection = nil
	end

	local emitter = lease.emitter
	if owners[emitter] == lease then
		owners[emitter] = nil
	end

	if
		restoreValue ~= false
		and not owners[emitter]
		and lease.owned
		and (emitter.Lifetime == lease.last or emitter.Lifetime == lease.previous)
	then
		return write(emitter, lease.original)
	end

	return true
end

return Lifetime
