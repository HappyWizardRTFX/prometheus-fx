--!strict
-- Game-only cleanup of portable editor overrides. Never runs on an Edit model.
local Run = game:GetService("RunService")
local State = require(script.Parent.EditorState)

local Recovery = {}
local controllers, emitterCount, connectionCount = 0, 0, 0
local busy: { [ParticleEmitter]: boolean } = setmetatable({}, { __mode = "k" }) :: any
function Recovery.one(emitter: ParticleEmitter)
	if not Run:IsStudio() then
		return
	end

	assert(Run:IsRunning() and Run:IsClient(), "Editor recovery requires a running client.")

	if busy[emitter] then
		return
	end

	busy[emitter] = true

	local ok, problem = pcall(function()
		local solo, soloProblem = State.solo(emitter)
		local previewRaw, previewHolder, wireProblem = State.previewWire(emitter)
		local preview, previewProblem = State.decodePreview(previewRaw)
		if soloProblem or wireProblem or previewProblem then
			return true
		end

		local holder = previewHolder
		local stamp = if holder then holder:GetAttribute(State.previewMuteOwner) else nil
		local muted = State.previewMuteStamp(stamp) ~= nil
		if not solo and not preview and not muted then
			return true
		end

		local soloRaw = State.rawSolo(emitter)
		local enabled, name = State.authoredEnabled(emitter), State.authoredName(emitter)
		if emitter.Enabled ~= enabled then
			emitter.Enabled = enabled
		end

		-- A callback's foreign name write must survive the Enabled restoration.
		if
			solo
			and State.rawSolo(emitter) == soloRaw
			and emitter.Name == solo.expectedName
			and emitter.Name ~= name
		then
			emitter.Name = name
		end

		if solo and State.rawSolo(emitter) == soloRaw then
			emitter:SetAttribute(State.soloAttribute, nil)
			emitter:SetAttribute(State.legacySoloAttribute, nil)
		end

		if preview then
			local actual, owner = State.previewWire(emitter)
			if actual == previewRaw and owner == previewHolder then
				if previewHolder then
					previewHolder:SetAttribute(State.previewRecovery, nil)
				else
					emitter:SetAttribute(State.previewAttribute, nil)
				end
			end
		end

		if
			muted
			and holder
			and emitter:GetAttribute(State.previewAttribute) == State.previewLabel
			and State.previewHolder(emitter) == holder
			and holder:GetAttribute(State.previewMuteOwner) == stamp
		then
			-- Keep the private stamp until its visible label has replicated.
			emitter:SetAttribute(State.previewAttribute, nil)

			if
				State.previewHolder(emitter) == holder
				and holder:GetAttribute(State.previewMuteOwner) == stamp
			then
				holder:SetAttribute(State.previewMuteOwner, nil)
			end
		end

		return true
	end)

	busy[emitter] = nil

	if not ok then
		error(problem, 0)
	end
end

function Recovery.tree(root: Instance, allowed: ((ParticleEmitter) -> boolean)?)
	if not Run:IsStudio() then
		return
	end

	local function one(object: Instance)
		if object:IsA("ParticleEmitter") and (not allowed or allowed(object)) then
			Recovery.one(object)
		end
	end

	one(root)

	for _, object in root:QueryDescendants("ParticleEmitter") do
		one(object)
	end
end

function Recovery.start(root: Instance, allowed: (ParticleEmitter) -> boolean): () -> ()
	if not Run:IsStudio() then
		return function() end
	end

	assert(Run:IsRunning() and Run:IsClient(), "Editor recovery requires a running client.")
	local closed = false
	local watching: { [ParticleEmitter]: RBXScriptConnection } = {}

	type Member = {
		structure: RBXScriptConnection?,
		attributes: RBXScriptConnection?,
		parent: ParticleEmitter?,
	}

	local members: { [Instance]: Member } = {}
	local removing: { [Instance]: boolean } = {}
	local queued: thread? = nil

	local function guarded(callback: (...any) -> ()): (...any) -> ()
		return function(...)
			local ok, problem = pcall(callback :: (...any) -> any, ...)
			if not ok then
				warn("PFX Studio recovery callback failed: " .. tostring(problem))
			end
		end
	end

	local function unwatch(emitter: ParticleEmitter)
		local link = watching[emitter]
		if link then
			link:Disconnect()
			watching[emitter] = nil
			emitterCount -= 1
			connectionCount -= 1
		end
	end

	local function restore(emitter: ParticleEmitter)
		if not closed and allowed(emitter) and emitter:IsDescendantOf(root) then
			Recovery.one(emitter)
		end
	end

	local function forgetMember(object: Instance)
		local member = members[object]
		if not member then
			return
		end

		members[object] = nil

		if member.structure then
			member.structure:Disconnect()
			connectionCount -= 1
		end

		if member.attributes then
			member.attributes:Disconnect()
			connectionCount -= 1
		end

		if member.parent then
			restore(member.parent)
		end
	end

	local function watchMember(object: Instance)
		if members[object] then
			return
		end

		local member: Member = { structure = nil, attributes = nil, parent = nil }
		members[object] = member

		local function recoverParent(parent: ParticleEmitter)
			-- A foreign child of the same name can become the last blocker to leave.
			for _, child in parent:GetChildren() do
				if child.Name == State.previewAuthoring and not child:IsA("Configuration") then
					watchMember(child)
				end
			end

			restore(parent)
		end

		local function moved()
			local candidate = object.Parent
			local parent = if candidate
					and candidate:IsA("ParticleEmitter")
					and object.Name == State.previewAuthoring
					and candidate:IsDescendantOf(root)
				then candidate
				else nil
			local previous = member.parent

			if parent == previous then
				return
			end

			member.parent = parent
			if member.attributes then
				member.attributes:Disconnect()
				member.attributes = nil
				connectionCount -= 1
			end

			if parent and object:IsA("Configuration") then
				member.attributes = object.AttributeChanged:Connect(guarded(function(key)
					if
						member.parent == parent
						and (key == "Format" or key == State.previewRecovery or key == State.previewMuteOwner)
					then
						recoverParent(parent)
					end
				end))

				connectionCount += 1
			end

			if previous then
				restore(previous)
			end

			if parent then
				recoverParent(parent)
			end
		end

		-- A Configuration can change parent inside the same DataModel without
		-- re-entering it. A plain emitter needs no extra connections.
		member.structure = object.Changed:Connect(guarded(function(property)
			if not closed and members[object] == member and (property == "Parent" or property == "Name") then
				moved()
			end
		end))

		connectionCount += 1
		moved()
	end

	local function watch(object: Instance)
		if closed then
			return
		end

		if not object:IsA("ParticleEmitter") then
			if object:IsA("Configuration") then
				watchMember(object)
			end

			return
		end

		if watching[object] then
			return
		end

		watching[object] = object.AttributeChanged:Connect(guarded(function(attribute)
			if
				attribute == State.soloAttribute
				or attribute == State.legacySoloAttribute
				or attribute == State.previewAttribute
			then
				restore(object)
			end
		end))

		emitterCount += 1
		connectionCount += 1
		restore(object)
	end

	local added = root.DescendantAdded:Connect(guarded(watch))
	local removed = root.DescendantRemoving:Connect(guarded(function(object)
		if not members[object] and not (object:IsA("ParticleEmitter") and watching[object]) then
			return
		end

		removing[object] = true

		if queued then
			return
		end

		queued = task.defer(guarded(function()
			queued = nil

			if closed then
				return
			end

			local batch = table.clone(removing)
			table.clear(removing)

			for item in batch do
				if closed then
					break
				end

				if not item:IsDescendantOf(root) then
					if members[item] then
						forgetMember(item)
					elseif item:IsA("ParticleEmitter") then
						unwatch(item)
					end
				end
			end
		end))
	end))

	controllers += 1
	connectionCount += 2

	local function close()
		if closed then
			return
		end

		closed = true
		added:Disconnect()
		removed:Disconnect()
		connectionCount -= 2
		controllers -= 1

		if queued then
			pcall(task.cancel, queued)
			queued = nil
		end

		table.clear(removing)

		for emitter in watching do
			unwatch(emitter)
		end

		for object in members do
			forgetMember(object)
		end
	end

	local ok, problem = pcall(function()
		for _, object in root:QueryDescendants("ParticleEmitter") do
			watch(object)
		end

		for _, configuration in root:QueryDescendants("Configuration") do
			watchMember(configuration)
		end

		return true
	end)

	if not ok then
		close()
		error(problem, 0)
	end

	return close
end

function Recovery.stats(): { controllers: number, emitters: number, connections: number }
	return { controllers = controllers, emitters = emitterCount, connections = connectionCount }
end

return Recovery
