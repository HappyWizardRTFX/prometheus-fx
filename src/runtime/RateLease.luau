--!strict
--!optimize 2
-- Client-local, temporary native emission. No attributes or server state are written.
local RunService = game:GetService("RunService")

local Rate = {}

export type Snapshot = { rate: number, enabled: boolean }

export type Lease = {
	emitter: ParticleEmitter,
	original: Snapshot,
	lastRate: number,
	lastEnabled: boolean,
	ownedRate: boolean,
	ownedEnabled: boolean,
	previousEnabled: boolean?,
	released: boolean,
	active: boolean,
	portableTimedStream: boolean,
	lifetime: number,
	requested: number?,
	connections: { RBXScriptConnection },
	foreign: () -> (),
	capture: (number) -> (),
}

local owners: { [ParticleEmitter]: Lease } = setmetatable({}, { __mode = "k" }) :: any
local writers: { [ParticleEmitter]: number } = setmetatable({}, { __mode = "k" }) :: any
local rateTargets: { [ParticleEmitter]: number } = setmetatable({}, { __mode = "k" }) :: any
local scratch = buffer.create(4)
local function canonical(value: number): number
	buffer.writef32(scratch, 0, value)
	return buffer.readf32(scratch, 0)
end

function Rate.isWriting(emitter: ParticleEmitter): boolean
	return (writers[emitter] or 0) > 0
end

local function write(emitter: ParticleEmitter, property: string, value: any): boolean
	writers[emitter] = (writers[emitter] or 0) + 1
	local isRate = property == "Rate"
	local priorTarget = rateTargets[emitter]

	if isRate then
		rateTargets[emitter] = canonical(value)
	end

	local ok = pcall(function()
		(emitter :: any)[property] = value
	end)

	if isRate then
		rateTargets[emitter] = priorTarget
	end

	local remaining = (writers[emitter] or 1) - 1
	if remaining > 0 then
		writers[emitter] = remaining
	else
		writers[emitter] = nil
	end

	return ok
end

function Rate.ownsRate(emitter: ParticleEmitter): boolean
	local target = rateTargets[emitter]
	if target ~= nil then
		return emitter.Rate == target
	end

	local lease = owners[emitter]
	return lease ~= nil and not lease.released and emitter.Rate == lease.lastRate
end

function Rate.snapshot(emitter: ParticleEmitter, prior: Lease?, inherited: Snapshot?): Snapshot
	local currentRate, currentEnabled = emitter.Rate, emitter.Enabled
	local target = rateTargets[emitter]

	if prior and (not prior.released or Rate.isWriting(emitter)) then
		return {
			rate = if prior.ownedRate and currentRate == (target or prior.lastRate)
				then prior.original.rate
				else currentRate,
			enabled = if currentEnabled == prior.lastEnabled then prior.original.enabled else currentEnabled,
		}
	end

	if inherited and not prior and Rate.isWriting(emitter) then
		return {
			rate = if target == nil or currentRate == target then inherited.rate else currentRate,
			enabled = inherited.enabled,
		}
	end

	return { rate = currentRate, enabled = currentEnabled }
end

function Rate.new(
	emitter: ParticleEmitter,
	original: Snapshot,
	foreign: () -> (),
	capture: (number) -> (),
	portableTimedStream: boolean?
): Lease
	assert(
		RunService:IsClient() and RunService:IsRunning(),
		"Native emission leases require a running client."
	)

	local previous = owners[emitter]
	local lease: Lease = {
		emitter = emitter,
		original = original,
		lastRate = emitter.Rate,
		lastEnabled = emitter.Enabled,
		ownedRate = previous ~= nil and not previous.released and previous.ownedRate and Rate.ownsRate(
			emitter
		),
		ownedEnabled = previous ~= nil
			and not previous.released
			and previous.ownedEnabled
			and emitter.Enabled == previous.lastEnabled,
		released = false,
		active = false,
		portableTimedStream = portableTimedStream == true,
		lifetime = math.clamp(emitter.Lifetime.Max, 0, 20),
		connections = {},
		foreign = foreign,
		capture = capture,
	}

	owners[emitter] = lease

	local function changed()
		if lease.released or Rate.isWriting(emitter) then
			return
		end

		if emitter.Rate ~= lease.lastRate or emitter.Enabled ~= lease.lastEnabled then
			foreign()
		end
	end

	lease.connections[1] = emitter:GetPropertyChangedSignal("Rate"):Connect(changed)
	lease.connections[2] = emitter:GetPropertyChangedSignal("Enabled"):Connect(changed)

	lease.connections[3] = emitter:GetPropertyChangedSignal("Lifetime"):Connect(function()
		if lease.released then
			return
		end

		lease.lifetime = math.clamp(emitter.Lifetime.Max, 0, 20)
		if lease.active and emitter.TimeScale > 0 then
			capture(lease.lifetime)
		end
	end)

	return lease
end

function Rate.authoredEnabled(lease: Lease): boolean
	if
		not lease.released and (Rate.isWriting(lease.emitter) or lease.emitter.Enabled == lease.lastEnabled)
	then
		return lease.original.enabled
	end

	return lease.emitter.Enabled
end

function Rate.ownsEnabled(lease: Lease): boolean
	return not lease.released
		and (Rate.isWriting(lease.emitter) or lease.emitter.Enabled == lease.lastEnabled)
end

function Rate.update(lease: Lease, requested: number, active: boolean): boolean
	if lease.released then
		return false
	end

	active = active and requested > 0
	local desired = if active then requested else 0
	if lease.requested == desired and lease.active == active then
		return true
	end

	local emitter = lease.emitter

	-- Validate before every write; a queued Deferred callback may not have run yet.
	if emitter.Rate ~= lease.lastRate or emitter.Enabled ~= lease.lastEnabled then
		lease.foreign()
		return false
	end

	-- Portable timed streams store their authoring in Rate. A same-frame Clone must retain it.
	local targetRate = if lease.portableTimedStream and not active
		then lease.original.rate
		else canonical(desired)

	local targetEnabled = if lease.portableTimedStream then active else active or lease.original.enabled

	if lease.active and not active and emitter.TimeScale > 0 then
		lease.capture(math.max(lease.lifetime, math.clamp(emitter.Lifetime.Max, 0, 20)))
	end

	if targetRate ~= lease.lastRate then
		lease.ownedRate = true
		assert(write(emitter, "Rate", targetRate), "PFX could not set client native Rate.")

		if lease.released then
			return false
		end

		if emitter.Rate ~= targetRate then
			-- A reentrant writer can deliberately restore the prior numeric value.
			lease.ownedRate = false
			lease.foreign()
			return false
		end

		lease.lastRate = targetRate
		if emitter.Enabled ~= lease.lastEnabled then
			lease.foreign()
			return false
		end
	end

	if targetEnabled ~= lease.lastEnabled then
		lease.ownedEnabled = true
		lease.previousEnabled = lease.lastEnabled
		lease.lastEnabled = targetEnabled
		assert(write(emitter, "Enabled", targetEnabled), "PFX could not set client native Enabled.")

		if lease.released then
			return false
		end

		if emitter.Enabled ~= targetEnabled or emitter.Rate ~= lease.lastRate then
			lease.foreign()
			return false
		end

		lease.previousEnabled = nil
	end

	if active and not lease.active then
		lease.lifetime = math.clamp(emitter.Lifetime.Max, 0, 20)
	end

	lease.requested, lease.active = desired, active
	return true
end

function Rate.release(lease: Lease, restoreValue: boolean?): boolean
	if lease.released then
		return true
	end

	lease.released, lease.active = true, false
	for _, connection in lease.connections do
		connection:Disconnect()
	end

	table.clear(lease.connections)
	local emitter, ok = lease.emitter, true
	if owners[emitter] == lease then
		owners[emitter] = nil
	end

	if restoreValue == false then
		return true
	end

	-- A synchronous foreign listener can create a newer owner during restoration.
	if not owners[emitter] and lease.ownedRate then
		if emitter.Rate == (rateTargets[emitter] or lease.lastRate) then
			ok = write(emitter, "Rate", lease.original.rate) and ok
		end
	end

	if
		not owners[emitter]
		and lease.ownedEnabled
		and (emitter.Enabled == lease.lastEnabled or emitter.Enabled == lease.previousEnabled)
	then
		ok = write(emitter, "Enabled", lease.original.enabled) and ok
	end

	return ok
end

return Rate
