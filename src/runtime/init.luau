--!strict
local RunService = game:GetService("RunService")
local CollectionService = game:GetService("CollectionService")
local Schema = require(script.Schema)
local Player = require(script.Player)
local EditorRecovery = require(script.EditorRecovery)
local Spawn = require(script.Spawn)

-- The public v4 API also runs examples generated before schedule strings were introduced.
local PFX = { version = 4, scheduleVersion = 1 }

export type Handle = Player.Handle
export type Options = { seed: number? }

local player: Player.Player? = nil
local spawner: Spawn.Spawner? = nil
local owned: { [ParticleEmitter]: boolean } = {}
setmetatable(owned, { __mode = "k" })

type Auto = {
	handle: Handle?,
	config: Schema.PlaybackConfig?,
	refresh: (() -> ())?,
	rateLink: RBXScriptConnection?,
	connections: { RBXScriptConnection },
}

local auto: { [ParticleEmitter]: Auto } = {}
local subscriptions: { RBXScriptConnection } = {}
local started = false
local shuttingDown = false
local closeEditorRecovery: (() -> ())? = nil
local warned: { [ParticleEmitter]: boolean } = {}
setmetatable(warned, { __mode = "k" })

local serverMessage =
	"PFX plays effects on clients. Call it from a LocalScript or forward the request with a RemoteEvent."

local function tagged(instance: Instance): boolean
	return CollectionService:HasTag(instance, Schema.tag)
		or CollectionService:HasTag(instance, Schema.legacyTag)
end

local function sameValue(a: any, b: any): boolean
	if a == b then
		return true
	end

	if type(a) ~= "table" or type(b) ~= "table" then
		return false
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

local function client(): Player.Player
	assert(RunService:IsClient() and RunService:IsRunning(), serverMessage)
	assert(not shuttingDown, "PFX is shutting down. Start a new effect after shutdown returns.")

	if not player or player.closed then
		local created = Player.new({ nativeRate = true })
		player = created

		spawner = Spawn.new(created, function(emitter, value)
			if value then
				owned[emitter] = true
			else
				owned[emitter] = nil
			end
		end)
	end

	return player :: Player.Player
end

local function remove(emitter: ParticleEmitter)
	local record = auto[emitter]
	if not record then
		return
	end

	auto[emitter] = nil

	for _, connection in record.connections do
		connection:Disconnect()
	end

	if record.rateLink then
		record.rateLink:Disconnect()
	end

	if record.handle then
		record.handle.stop("Complete")
	end
end

local function watch(item: Instance)
	if
		not started
		or not item:IsDescendantOf(game)
		or not tagged(item)
		or not item:IsA("ParticleEmitter")
		or auto[item]
		or owned[item]
	then
		return
	end

	local emitter = item
	local record: Auto = { handle = nil, config = nil, connections = {} }
	auto[emitter] = record

	-- Tags and schedule attributes can replicate in separate steps.
	local refresh: () -> ()
	local refreshQueued = false
	local function queueRefresh()
		if refreshQueued then
			return
		end

		refreshQueued = true
		task.defer(function()
			refreshQueued = false
			refresh()
		end)
	end

	refresh = function()
		if not started or auto[emitter] ~= record then
			return
		end

		if not tagged(emitter) or not emitter:IsDescendantOf(game) then
			remove(emitter)
			return
		end

		local timed = emitter:HasTag(Schema.durationTag)
		if timed and not record.rateLink then
			record.rateLink = emitter:GetPropertyChangedSignal("Rate"):Connect(function()
				if not (player and player:ownsNativeRate(emitter)) then
					queueRefresh()
				end
			end)
		elseif not timed and record.rateLink then
			record.rateLink:Disconnect()
			record.rateLink = nil
		end

		local config, issues =
			Schema.readRuntime(emitter, if player and timed then player:authoredRate(emitter) else nil)

		local eligible = config ~= nil
			and (timed or (if player then player:authoredEnabled(emitter) else emitter.Enabled))
			and emitter:IsDescendantOf(workspace)

		if not config and #issues > 0 and not warned[emitter] then
			warned[emitter] = true
			warn(issues[1].message)
		end

		if eligible and config then
			if sameValue(record.config, config) then
				return
			end

			record.config = config
			local handle = client():play(emitter, config)

			if auto[emitter] == record and record.config == config then
				record.handle = handle
			else
				handle.stop("Complete")
			end
		else
			local handle = record.handle
			record.config, record.handle = nil, nil

			if handle then
				handle.stop("Complete")
			end
		end
	end

	record.refresh = refresh
	table.insert(record.connections, emitter.AncestryChanged:Connect(refresh))

	table.insert(
		record.connections,
		emitter:GetPropertyChangedSignal("Enabled"):Connect(function()
			if player and player:ownsNativeEnabled(emitter) then
				return
			end

			refresh()
		end)
	)

	table.insert(
		record.connections,
		emitter.AttributeChanged:Connect(function(key)
			if Schema.isScheduleAttribute(key) then
				queueRefresh()
			end
		end)
	)

	refresh()
end

function PFX.start()
	client()

	if started then
		return
	end

	started = true

	if RunService:IsStudio() then
		local ok, recovery = pcall(EditorRecovery.start, game, function(emitter)
			return not owned[emitter] and not (player and player:ownsNativeEnabled(emitter))
		end)
		if ok then
			closeEditorRecovery = recovery
		else
			warn("PFX Studio recovery could not start: " .. tostring(recovery))
		end
	end

	local function portableChanged(item: Instance)
		local record = if item:IsA("ParticleEmitter") then auto[item] else nil
		if record and record.refresh then
			record.refresh()
		end
	end

	for _, signal in
		{
			CollectionService:GetInstanceAddedSignal(Schema.durationTag),
			CollectionService:GetInstanceRemovedSignal(Schema.durationTag),
			CollectionService:GetInstanceAddedSignal(Schema.burstTag),
			CollectionService:GetInstanceRemovedSignal(Schema.burstTag),
		}
	do
		table.insert(subscriptions, signal:Connect(portableChanged))
	end

	-- Connect before enumeration so streaming/tag arrivals cannot fall in a gap.
	for _, tag in { Schema.tag, Schema.legacyTag } do
		table.insert(subscriptions, CollectionService:GetInstanceAddedSignal(tag):Connect(watch))
		table.insert(
			subscriptions,
			CollectionService:GetInstanceRemovedSignal(tag):Connect(function(item: Instance)
				if item:IsA("ParticleEmitter") and (not item:IsDescendantOf(game) or not tagged(item)) then
					remove(item)
				end
			end)
		)

		for _, item in CollectionService:GetTagged(tag) do
			watch(item)
		end
	end
end

function PFX.play(target: Instance, options: Options?): Handle
	local p = client()
	local seed = if options then options.seed else nil
	assert(seed == nil or (seed == seed and math.abs(seed) < math.huge), "PFX seed must be finite.")

	local emitters: { ParticleEmitter } = {}

	if target:IsA("ParticleEmitter") then
		table.insert(emitters, target)
	end

	for _, item in target:GetDescendants() do
		if item:IsA("ParticleEmitter") then
			table.insert(emitters, item)
		end
	end

	local handles: { Handle } = {}
	local seeds = if seed and #emitters > 1 then Random.new(seed) else nil

	for _, emitter in emitters do
		if RunService:IsStudio() and not p:ownsNativeEnabled(emitter) then
			local ok, problem = pcall(EditorRecovery.one :: (ParticleEmitter) -> any, emitter)
			if not ok then
				warn("PFX Studio emitter recovery failed: " .. tostring(problem))
			end
		end

		local config, issues = Schema.readRuntime(
			emitter,
			if player and emitter:HasTag(Schema.durationTag) then player:authoredRate(emitter) else nil
		)
		if config then
			table.insert(
				handles,
				p:play(emitter, config, if seeds then seeds:NextInteger(0, 2147483647) else seed)
			)
		elseif #issues > 0 and not warned[emitter] then
			warned[emitter] = true
			warn(issues[1].message)
		end
	end

	return Player.group(handles)
end

function PFX.stop(target: Instance | Handle, mode: string?)
	local p = client()

	if typeof(target) == "Instance" then
		assert(mode == nil or mode == "Complete" or mode == "Kill", "PFX stop mode must be Complete or Kill.")
		local targets = p:stopTargets(target)

		if spawner then
			spawner.stop(target, mode)
		end

		for _, handle in targets do
			handle.stop(mode)
		end
	else
		(target :: Handle).stop(mode)
	end
end

function PFX.spawn(template: Instance, at: CFrame | Instance, options: Options?): Handle
	client()
	assert(spawner, "PFX spawn context is unavailable.")
	return (spawner :: Spawn.Spawner).spawn(template, at, if options then options.seed else nil)
end

function PFX.shutdown()
	local p = player
	if shuttingDown or not p or not RunService:IsClient() then
		return
	end

	shuttingDown = true
	started = false

	if closeEditorRecovery then
		local ok, problem = pcall(closeEditorRecovery :: () -> any)
		if not ok then
			warn("PFX Studio recovery could not close: " .. tostring(problem))
		end

		closeEditorRecovery = nil
	end

	for _, connection in subscriptions do
		connection:Disconnect()
	end

	table.clear(subscriptions)

	for emitter in auto do
		remove(emitter)
	end

	p:close()
	player = nil
	spawner = nil
	shuttingDown = false
end

return PFX
