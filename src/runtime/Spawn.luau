--!strict
local RunService = game:GetService("RunService")
local Schema = require(script.Parent.Schema)
local Recovery = require(script.Parent.EditorRecovery)
local EditorState = require(script.Parent.EditorState)
local Player = require(script.Parent.Player)
local Signal = require(script.Parent.Signal)

local Spawn = {}

export type Spawner = {
	spawn: (Instance, CFrame | Instance, number?) -> Player.Handle,
	stop: (Instance, string?) -> (),
}

local function emitters(root: Instance): { ParticleEmitter }
	local result: { ParticleEmitter } = {}

	if root:IsA("ParticleEmitter") then
		table.insert(result, root)
	end

	for _, item in root:GetDescendants() do
		if item:IsA("ParticleEmitter") then
			table.insert(result, item)
		end
	end

	return result
end

local function shell(): Part
	local part = Instance.new("Part")
	part.Name = "RTFXEffect"
	part.Size = Vector3.one
	part.Anchored, part.Transparency, part.CastShadow = true, 1, false
	part.CanCollide, part.CanTouch, part.CanQuery = false, false, false
	part.AudioCanCollide, part.EnableFluidForces, part.Massless = false, false, true

	return part
end

local function pose(at: CFrame | Instance): CFrame
	if typeof(at) == "CFrame" then
		return at
	end

	if at:IsA("Bone") then
		return at.TransformedWorldCFrame
	end

	if at:IsA("Attachment") then
		return at.WorldCFrame
	end

	assert(
		Schema.isPartContainer(at),
		"PFX destination must be a CFrame, Attachment or BasePart other than Terrain."
	)

	return (at :: BasePart).CFrame
end

function Spawn.new(player: Player.Player, register: (ParticleEmitter, boolean) -> ()): Spawner
	local roots: { [Instance]: { handle: Player.Handle, target: Instance? } } = {}
	local function spawn(template: Instance, at: CFrame | Instance, seed: number?): Player.Handle
		assert(seed == nil or (seed == seed and math.abs(seed) < math.huge), "PFX seed must be finite.")
		assert(
			template:IsA("ParticleEmitter")
				or template:IsA("Attachment")
				or Schema.isPartContainer(template)
				or template:IsA("Model"),
			"PFX templates must be an emitter, Attachment, Part or Model."
		)

		local controlled = 0

		for _, e in emitters(template) do
			local config, issues = Schema.readRuntime(e)
			if config then
				controlled += 1
			elseif e:GetAttribute("RTFXSpawn") ~= nil or Schema.hasV2(e) then
				error(if #issues > 0 then issues[1].message else "Unsupported spawn settings.")
			end
		end

		assert(controlled > 0, "Template has no PFX spawn settings.")

		if typeof(at) == "Instance" then
			assert(at:IsDescendantOf(workspace), "PFX spawn destination must be in Workspace.")
		end

		local initial = pose(at)
		for _, component in { initial:GetComponents() } do
			assert(
				component == component and math.abs(component) < math.huge,
				"PFX spawn transform must be finite."
			)
		end

		local clone = assert(template:Clone(), "PFX template is not Archivable.")
		local root: Instance = clone
		local destination: Instance = workspace
		local following: Instance? = nil
		local attachmentOffset = CFrame.identity
		local registered: { [ParticleEmitter]: boolean } = {}
		local native: { { emitter: ParticleEmitter, tail: number, frozenFor: number } } = {}

		type Controlled = { emitter: ParticleEmitter, config: Schema.PlaybackConfig, handle: Player.Handle? }

		local configs: { Controlled } = {}
		local finished, emitted = Signal.new(), Signal.new()
		local done, nativeStopped, allKill = false, false, true
		local disconnect: (() -> ())? = nil

		local function notify(signal: Signal.Signal)
			if player.stepping then
				table.insert(player.pending, signal)
			else
				signal:Fire()
			end
		end

		local function release(emitter: ParticleEmitter)
			if registered[emitter] then
				registered[emitter] = nil
				register(emitter, false)
			end
		end

		local function releaseTransferred(item: Controlled): boolean
			if item.emitter:IsDescendantOf(root) then
				return false
			end

			release(item.emitter)

			if item.handle then
				player:detach(item.emitter, item.handle)
			end

			return true
		end

		local function destroy()
			if done then
				return
			end

			done = true
			roots[root] = nil

			for _, item in configs do
				releaseTransferred(item)
			end

			for e in registered do
				register(e, false)
			end

			table.clear(registered)
			root:Destroy()
			notify(emitted)
			notify(finished)
		end

		local function stopNative(kill: boolean)
			nativeStopped = true

			for _, item in native do
				local emitter = item.emitter
				if emitter:IsDescendantOf(root) then
					emitter.Enabled = false

					if kill then
						pcall(player.clear, emitter)
						item.tail = 0
					end
				else
					release(emitter)
					item.tail = 0
				end
			end
		end

		local handle: Player.Handle = {
			instance = root,

			stop = function(mode)
				assert(
					mode == nil or mode == "Complete" or mode == "Kill",
					"PFX stop mode must be Complete or Kill."
				)

				if done then
					return
				end

				local kill = mode == "Kill" or (mode == nil and allKill)

				for _, item in configs do
					if item.handle and not releaseTransferred(item) then
						item.handle.stop(mode)
					end
				end

				stopNative(kill)
				notify(emitted)

				if kill then
					destroy()

					if disconnect then
						disconnect()
					end
				end
			end,

			isPlaying = function()
				return not done
			end,

			finished = finished,
			emissionFinished = emitted,
		}

		local ok, message = pcall(function()
			if RunService:IsStudio() and RunService:IsRunning() and RunService:IsClient() then
				local restored, problem = pcall(Recovery.tree :: (Instance) -> any, clone)
				if not restored then
					warn("PFX Studio clone recovery failed: " .. tostring(problem))
				end
			end

			EditorState.stripAuthoring(clone)

			if clone:IsA("ParticleEmitter") then
				local candidate = template:FindFirstAncestorWhichIsA("BasePart")
				local original = if candidate and Schema.isPartContainer(candidate)
					then candidate :: BasePart
					else nil

				local parent: Instance

				if template.Parent and template.Parent:IsA("Attachment") then
					local attachment = Instance.new("Attachment")
					local offset = if original
						then original.CFrame:ToObjectSpace(pose(template.Parent))
						else CFrame.identity
					attachment.Name, attachment.CFrame = template.Parent.Name, offset
					attachmentOffset = offset

					root = attachment
					parent = attachment
				else
					local carrier = shell()

					if original then
						carrier.Size = original.Size
					end

					root, parent = carrier, carrier
				end

				clone.Parent = parent
			end

			if root:IsA("Attachment") then
				if typeof(at) == "Instance" and Schema.isPartContainer(at) then
					destination = at
				else
					destination = workspace.Terrain
					root.CFrame = initial * attachmentOffset

					if typeof(at) == "Instance" then
						following = at
					end
				end
			elseif root:IsA("PVInstance") then
				root:PivotTo(initial)

				if typeof(at) == "Instance" then
					following = at
				end
			end

			local all = emitters(root)
			for _, e in all do
				local config = Schema.readRuntime(e)
				if config then
					-- This copy is owned by the schedule, including its silent interval and particle tail.
					e.Enabled = false
					table.insert(configs, { emitter = e, config = config })

					if config.onFinish ~= "Kill" then
						allKill = false
					end
				else
					table.insert(native, {
						emitter = e,
						tail = if e.Enabled and e.Rate > 0 then math.min(20, e.Lifetime.Max) else 0,
						frozenFor = 0,
					})
				end
			end

			assert(#configs > 0, "PFX controlled emitters are not Archivable.")

			-- AutoPlay ownership exists before parenting can deliver tag/ancestry events.
			for _, e in all do
				registered[e] = true
				register(e, true)
			end

			handle.instance = root
			roots[root] = { handle = handle, target = if typeof(at) == "Instance" then at else nil }
			root.Parent = destination

			local seeds = if seed and #configs > 1 then Random.new(seed) else nil

			for _, item in configs do
				if releaseTransferred(item) then
					continue
				end

				local run = player:play(
					item.emitter,
					item.config,
					if seeds then seeds:NextInteger(0, 2147483647) else seed
				)
				item.handle = run

				if done then
					if not releaseTransferred(item) then
						run.stop("Kill")
					end

					break
				end
			end

			disconnect = player:addWork(function(dt)
				if done or not root:IsDescendantOf(workspace) then
					return false
				end

				if following then
					if not following:IsDescendantOf(workspace) then
						return false
					end

					local world = pose(following)

					if root:IsA("Attachment") then
						root.CFrame = world * attachmentOffset
					else
						(root :: PVInstance):PivotTo(world)
					end
				end

				for index = #configs, 1, -1 do
					if releaseTransferred(configs[index]) then
						table.remove(configs, index)
					end
				end

				for index = #native, 1, -1 do
					local item = native[index]
					local e = item.emitter
					if not e:IsDescendantOf(root) then
						release(e)
						table.remove(native, index)
						continue
					end

					if nativeStopped and item.tail > 0 and e.TimeScale <= 0 then
						item.frozenFor += dt
						if item.frozenFor >= 2 then
							pcall(player.clear, e)
							item.tail = 0
						end
					else
						item.frozenFor = 0
						item.tail = math.max(0, item.tail - dt * math.clamp(e.TimeScale, 0, 1))
					end

					if not nativeStopped and e.Enabled and e.Rate > 0 then
						item.tail = math.max(item.tail, math.min(20, e.Lifetime.Max))
					end
				end

				return true
			end, function()
				if done then
					return false
				end

				local active, emitting = false, false

				for _, item in configs do
					local run = player.current[item.emitter]
					if run and not run.done then
						active = true

						if not run.stopped then
							emitting = true
						end
					end
				end

				if not emitting then
					if not nativeStopped then
						stopNative(allKill)
					end

					notify(emitted)
				end

				for _, item in native do
					if item.tail > 0 then
						active = true
					end
				end

				return active
			end, destroy)
		end)

		if not ok then
			destroy()

			if clone ~= root and not clone.Parent then
				clone:Destroy()
			end

			error(message)
		end

		return handle
	end

	local function stop(target: Instance, mode: string?)
		local handles: { Player.Handle } = {}

		for root, record in roots do
			local anchor = record.target
			if
				root == target
				or root:IsDescendantOf(target)
				or (anchor and (anchor == target or anchor:IsDescendantOf(target)))
			then
				table.insert(handles, record.handle)
			end
		end

		for _, handle in handles do
			handle.stop(mode)
		end
	end

	return { spawn = spawn, stop = stop }
end

return Spawn
