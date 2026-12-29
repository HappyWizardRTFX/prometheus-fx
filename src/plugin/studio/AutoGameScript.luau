--!strict
local Run = game:GetService("RunService")
local History = game:GetService("ChangeHistoryService")
local Editors = game:GetService("ScriptEditorService")
local Collection = game:GetService("CollectionService")
local Identity = require(script.Parent.Parent.Shared.ProductIdentity).runtime
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Need = require(script.Parent.GameScriptNeed)
local Temporary = require(script.Parent.TemporaryPreview)
local Installer = require(script.Parent.RuntimeInstaller)

local Auto = {}

local function runtimeName(name: string): boolean
	return name == Identity.name or name == Identity.legacyName
end

-- Keep direct paths and common aliases. Comments and quoted example code
-- do not contribute a require token.
function Auto.uses(source: string): boolean
	local hasRequire, hasRuntime = false, false
	local i, length = 1, #source

	local function letter(n: number?): boolean
		return n ~= nil and (n == 95 or (n >= 65 and n <= 90) or (n >= 97 and n <= 122))
	end

	local function longBounds(at: number): (number?, number?, number?)
		if source:byte(at) ~= 91 then
			return nil, nil, nil
		end

		local opening = at + 1
		while source:byte(opening) == 61 do
			opening += 1
		end

		if source:byte(opening) ~= 91 then
			return nil, nil, nil
		end

		local delimiter = "]" .. source:sub(at + 1, opening - 1) .. "]"
		local first = opening + 1
		local close = source:find(delimiter, first, true)

		if source:byte(first) == 10 then
			first += 1
		elseif source:byte(first) == 13 then
			first += if source:byte(first + 1) == 10 then 2 else 1
		end

		return if close then close + #delimiter else length + 1, first, (close or (length + 1)) - 1
	end

	local function runtimeLiteral(first: number, last: number): boolean
		local path = source:sub(first, last)
		if runtimeName(path) then
			return true
		end

		local prefix = path:sub(1, 6)
		if prefix ~= "@game/" and prefix ~= "@self/" and not prefix:match("^%.%.?/") then
			return false
		end

		for segment in path:gmatch("/([^/]+)") do
			if runtimeName(segment) then
				return true
			end
		end

		return false
	end

	while i <= length do
		local ch = source:sub(i, i)

		if source:sub(i, i + 1) == "--" then
			local ending = longBounds(i + 2)
			i = ending or ((source:find("\n", i + 2, true) or length) + 1)
		elseif ch == "'" or ch == '"' then
			local first = i + 1
			i += 1
			while i <= length and source:sub(i, i) ~= ch do
				if source:sub(i, i) == "\\" then
					i += 1
				end

				i += 1
			end

			hasRuntime = hasRuntime or runtimeLiteral(first, i - 1)
			i += 1
		elseif ch == "[" then
			local ending, first, last = longBounds(i)
			if ending and first and last then
				hasRuntime = hasRuntime or runtimeLiteral(first, last)
				i = ending
			else
				i += 1
			end
		elseif letter(source:byte(i)) then
			local first = i

			repeat
				i += 1
				local n = source:byte(i)
			until not (letter(n) or (n and n >= 48 and n <= 57))

			local word = source:sub(first, i - 1)
			hasRuntime = hasRuntime or runtimeName(word)
			hasRequire = hasRequire or word == "require"
		else
			i += 1
		end

		if hasRequire and hasRuntime then
			return true
		end
	end

	return false
end

function Auto.new(
	root: Instance,
	installer: any,
	busy: () -> boolean,
	notify: (string, boolean) -> (),
	initial: boolean,
	changed: (() -> ())?,
	ports: {
		readSource: ((LuaSourceContainer) -> string)?,
		running: (() -> boolean)?,
		shared: (() -> boolean)?,
	}?
)
	local function sharedScene(): boolean
		if ports and ports.shared then
			return ports.shared()
		end

		return game:FindService("NetworkClient") ~= nil
	end

	local function running()
		return Run:IsRunning() or (ports and ports.running and ports.running()) == true
	end

	local function readSource(obj: LuaSourceContainer): string
		if ports and ports.readSource then
			return ports.readSource(obj)
		end

		return Editors:GetEditorSource(obj)
	end

	local function redraw()
		if changed then
			changed()
		end
	end

	local enabled, paused, closed, working = false, false, false, false
	local linked: { [ParticleEmitter]: RBXScriptConnection } = {}
	local connections: { RBXScriptConnection } = {}
	local required: { [ParticleEmitter]: boolean? } = {}
	local toastWaypoint: string? = nil
	local baseline = false
	local generation = 0
	local reason = ""
	local added = false
	local scanMs = 0

	local timer: thread? = nil
	local authoredServices = {
		Workspace = true,
		ReplicatedStorage = true,
		ReplicatedFirst = true,
		ServerScriptService = true,
		ServerStorage = true,
		StarterGui = true,
		StarterPack = true,
		StarterPlayer = true,
		Lighting = true,
		SoundService = true,
		MaterialService = true,
		Teams = true,
		TextChatService = true,
	}

	local function branches(): { Instance }
		if root ~= game then
			return { root }
		end

		local items = {}

		for name in authoredServices do
			local service = game:FindService(name)
			if service then
				table.insert(items, service)
			end
		end

		return items
	end

	local function listen(
		onAdded: (Instance) -> (),
		removing: ((Instance) -> ())?,
		query: string
	): { RBXScriptConnection }
		local links: { RBXScriptConnection } = {}
		local function connect(branch: Instance)
			table.insert(links, branch.DescendantAdded:Connect(onAdded))

			if removing then
				table.insert(links, branch.DescendantRemoving:Connect(removing))
			end
		end

		for _, branch in branches() do
			connect(branch)
		end

		if root == game then
			table.insert(
				links,
				game.ChildAdded:Connect(function(branch)
					if not authoredServices[branch.ClassName] then
						return
					end

					connect(branch)

					for _, item in branch:QueryDescendants(query) do
						onAdded(item)
					end
				end)
			)
		end

		return links
	end

	local function domain(e: Instance)
		local a: Instance? = e
		while a and a ~= root do
			if a:IsA("CoreGui") or Temporary.marked(a) then
				return false
			end

			if root == game and a.Parent == root then
				return authoredServices[a.ClassName] == true
			end

			a = a.Parent
		end

		return a == root
	end

	local function update(e: ParticleEmitter)
		required[e] = if domain(e) and Need.read(e) then true else nil
	end

	local function add(e: Instance)
		if not e:IsA("ParticleEmitter") or linked[e] or not domain(e) then
			return
		end

		linked[e] = e.AttributeChanged:Connect(function(attribute)
			if Schema.isScheduleAttribute(attribute) then
				update(e)
			end
		end)

		update(e)
	end

	local function clear()
		for _, link in linked do
			link:Disconnect()
		end

		table.clear(linked)
		table.clear(required)
	end

	local function scan()
		clear()
		local start = os.clock()

		for _, branch in branches() do
			for _, item in branch:QueryDescendants("ParticleEmitter") do
				add(item)
			end
		end

		scanMs = (os.clock() - start) * 1000
	end

	local function inUse(stamp: number): (boolean, string)
		local now = os.clock()
		local n = 0

		local destination = game:GetService("ReplicatedStorage")

		local package = destination:FindFirstChild(Identity.name)
		local legacyAlias = destination:FindFirstChild(Identity.legacyName)

		local starter = game:GetService("StarterPlayer"):FindFirstChild("StarterPlayerScripts")

		local boot = if starter then starter:FindFirstChild(Identity.bootstrap) else nil
		local legacyBoot = if starter then starter:FindFirstChild(Identity.legacyBootstrap) else nil

		-- Reading an editor draft or yielding after fifty scripts can let a new
		-- dependency enter the place. Finish with a snapshot that has no unread
		-- source containers or changed drafts; unchanged sources are read once.
		local checked: { [Instance]: boolean } = {}
		local watches: { [Instance]: RBXScriptConnection } = {}
		local candidates: { [LuaSourceContainer]: boolean } = {}
		local function addScript(object: Instance)
			if object:IsA("LuaSourceContainer") and domain(object) then
				candidates[object] = true
				checked[object] = nil
			end
		end

		local scripts = listen(addScript, nil, "LuaSourceContainer")

		for _, branch in branches() do
			for _, object in branch:QueryDescendants("LuaSourceContainer") do
				addScript(object)
			end
		end

		local drafts = Editors.TextDocumentDidChange:Connect(function(document: ScriptDocument)
			local ok, source = pcall(function(): LuaSourceContainer?
				return document:GetScript()
			end)
			if ok and source then
				checked[source] = nil
			end
		end)

		local function finish(keep: boolean, why: string): (boolean, string)
			drafts:Disconnect()

			for _, link in scripts do
				link:Disconnect()
			end

			for _, connection in watches do
				connection:Disconnect()
			end

			return keep, why
		end

		repeat
			if closed or not enabled or stamp ~= generation or os.clock() - now > 2 then
				return finish(true, "Kept: too many scripts to check")
			end

			local readAny = false

			for obj in candidates do
				if
					not checked[obj]
					and obj:IsDescendantOf(root)
					and domain(obj)
					and obj ~= package
					and obj ~= boot
					and not (package and obj:IsDescendantOf(package))
					and not (obj == legacyBoot and Installer.isLegacyBootstrap(obj))
					and not (
						legacyAlias
						and (obj == legacyAlias or obj:IsDescendantOf(legacyAlias))
						and Installer.isCompatibilityAlias(legacyAlias)
					)
				then
					if not watches[obj] then
						watches[obj] = obj.Changed:Connect(function(property)
							if property == "Source" then
								checked[obj] = nil
							end
						end)
					end

					checked[obj] = true
					readAny = true
					n += 1
					if n % 50 == 0 then
						task.wait()
					end

					if closed or not enabled or stamp ~= generation or os.clock() - now > 2 then
						return finish(true, "Kept: too many scripts to check")
					end

					local ok, src = pcall(readSource, obj)
					if not ok or Auto.uses(src) then
						return finish(true, "Kept: used by your script " .. obj.Name)
					end
				end
			end

			-- Flush deferred Source/document changes before accepting a clean snapshot.
			if readAny then
				task.wait()
			end
		until not readAny

		return finish(os.clock() - now > 2, "Kept: too many scripts to check")
	end

	local function decide(trigger: string): boolean
		if not enabled or closed or paused then
			return true
		end

		if sharedScene() then
			reason = "Use Add Game Script in Team Create."
			redraw()
			return true
		end

		if working or busy() or running() or History:IsRecordingInProgress() then
			return false
		end

		local stamp = generation
		local sample = next(required)
		baseline = baseline or sample ~= nil

		local state = installer:displayStatus()
		if sample and state == "Missing" then
			working = true
			local ok, applied = pcall(installer.install, installer, true)
			working = false

			if ok and applied then
				added = true
				reason = ""
				toastWaypoint = "PrometheusFX.AutoAddGameScript"
				notify("Added the PFX game script so bursts play in game.", true)
			elseif installer:displayStatus() == "Permission" then
				reason = "Script Injection permission required — open In game."
			end
		elseif sample and state == "Permission" then
			reason = "Script Injection permission required — open In game."
		elseif not sample and trigger ~= "open" and (trigger == "toggle" or baseline) then
			if state ~= "Current" then
				if state == "Missing" then
					baseline = false
				end

				reason = if state == "Modified"
					then "Kept: edited in this place"
					elseif state == "Newer" then "Kept: newer than this plugin"
					else ""

				redraw()
				return true
			end

			working = true
			local keep, why = inUse(stamp)
			if
				not keep
				and not closed
				and enabled
				and not paused
				and stamp == generation
				and not next(required)
				and not busy()
				and not running()
				and not History:IsRecordingInProgress()
				and installer:status() == "Current"
			then
				local ok, removed = pcall(installer.remove, installer, true)
				if ok and removed then
					baseline = false
					added = false
					reason = ""
					toastWaypoint = "PrometheusFX.AutoRemoveGameScript"
					notify("PFX game script removed — nothing needs it now.", true)
				end
			elseif keep and stamp == generation then
				reason = why
			end

			working = false
		end

		redraw()
		return true
	end

	local function invalidate()
		generation += 1

		if timer then
			task.cancel(timer)
			timer = nil
		end
	end

	local function scheduleEdit(delay: number)
		timer = task.delay(delay, function()
			timer = nil
			if not decide("edit") and not timer then
				scheduleEdit(1)
			end
		end)
	end

	local function pause()
		if enabled and not sharedScene() then
			invalidate()
			paused = true
			reason = "Paused after Undo — edit an effect to resume"
			redraw()
		end
	end

	local function toggle(on: boolean, opening: boolean?)
		invalidate()
		enabled = on
		paused = false
		reason = ""

		if on then
			scan()
			baseline = next(required) ~= nil

			-- A deferred opening can follow an Undo that arrived while automation was disabled.
			if opening and not sharedScene() and History:GetCanRedo() then
				pause()
				return
			end

			decide(if opening then "open" else "toggle")
		else
			clear()
		end

		redraw()
	end

	local authoredLinks = listen(function(item)
		if enabled then
			add(item)
		end
	end, function(item)
		if item:IsA("ParticleEmitter") and linked[item] then
			linked[item]:Disconnect()
			linked[item], required[item] = nil, nil
		end
	end, "ParticleEmitter")

	-- Game is a common ancestor when an existing emitter moves between
	-- Workspace and storage. Only the Workspace boundary sees that move.
	if root == game then
		local changedWorld: { [ParticleEmitter]: boolean } = {}
		local queuedWorld = false
		local function flushWorld()
			queuedWorld = false

			for emitter in changedWorld do
				if enabled and linked[emitter] then
					update(emitter)
				end
			end

			table.clear(changedWorld)
		end

		local function boundary(item: Instance)
			if not enabled or not item:IsA("ParticleEmitter") or not linked[item] then
				return
			end

			changedWorld[item] = true

			if not queuedWorld then
				queuedWorld = true

				-- Immediate removal fires before Parent changes. Resample only
				-- the index after the move, never start an install from here.
				task.defer(flushWorld)
			end
		end

		table.insert(connections, workspace.DescendantAdded:Connect(boundary))
		table.insert(connections, workspace.DescendantRemoving:Connect(boundary))
	end

	for _, tag in { Schema.burstTag, Schema.durationTag, Schema.tag, Schema.legacyTag } do
		for _, sig in { Collection:GetInstanceAddedSignal(tag), Collection:GetInstanceRemovedSignal(tag) } do
			table.insert(
				connections,
				sig:Connect(function(obj)
					if enabled and obj:IsA("ParticleEmitter") and linked[obj] then
						update(obj)
					end
				end)
			)
		end
	end

	local function own(name: string)
		return name == "PrometheusFX.AutoAddGameScript" or name == "PrometheusFX.AutoRemoveGameScript"
	end

	table.insert(
		connections,
		History.OnRecordingStarted:Connect(function(name)
			if enabled and not own(name) then
				invalidate()
			end
		end)
	)

	table.insert(
		connections,
		History.OnRecordingFinished:Connect(function(name, _, _, op)
			if
				enabled
				and not sharedScene()
				and not own(name)
				and (op == Enum.FinishRecordingOperation.Commit or op == Enum.FinishRecordingOperation.Append)
			then
				invalidate()
				paused = false
				reason = ""
				redraw()

				-- Under Deferred signals, CollectionService/AttributeChanged may not have
				-- fired yet when OnRecordingFinished runs. Refresh tagged emitters directly
				-- so fast Play immediately after enabling Either never misses the package.
				if next(required) == nil then
					for _, tag in { Schema.tag, Schema.legacyTag } do
						for _, obj in Collection:GetTagged(tag) do
							if obj:IsA("ParticleEmitter") and domain(obj) then
								if not linked[obj] then
									add(obj)
								else
									update(obj)
								end
							end
						end
					end
				end

				local urgentMissing = next(required) ~= nil and installer:displayStatus() == "Missing"
				if urgentMissing then
					if not decide("edit") and not timer then
						local deferredStamp = generation
						task.defer(function()
							if closed or not enabled or paused or deferredStamp ~= generation or timer then
								return
							end

							if not decide("edit") and not timer then
								scheduleEdit(0.05)
							end
						end)
					end
				else
					scheduleEdit(1)
				end
			end
		end)
	)

	table.insert(connections, History.OnUndo:Connect(pause))
	table.insert(connections, History.OnRedo:Connect(pause))

	if initial then
		toggle(true, true)
	end

	return {
		set = toggle,

		reason = function()
			return reason
		end,

		added = function()
			return added
		end,

		scanMs = function()
			return scanMs
		end,

		undo = function()
			local can, head = History:GetCanUndo()
			if can and toastWaypoint ~= nil and head == toastWaypoint then
				toastWaypoint = nil
				pause()
				History:Undo()
			end
		end,

		close = function()
			closed = true
			invalidate()
			clear()

			for _, link in authoredLinks do
				link:Disconnect()
			end

			for _, link in connections do
				link:Disconnect()
			end
		end,
	}
end

return Auto
