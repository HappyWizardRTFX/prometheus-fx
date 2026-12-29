--!strict
local storage = game:GetService("ReplicatedStorage")

-- The installed package is outside the bundled project's static sourcemap.
local loadRuntime: any = require

-- The package root can replicate before its modules. The build checks this list.
local requiredModules = {
	"EditorRecovery",
	"EditorState",
	"FrameClock",
	"LifetimeLease",
	"Player",
	"RateLease",
	"Schedule",
	"ScheduleText",
	"Schema",
	"Signal",
	"Spawn",
}

local connections: { RBXScriptConnection } = {}
local children: RBXScriptConnection? = nil
local candidate: ModuleScript? = nil
local closed = false
local function close()
	closed = true

	for _, connection in connections do
		connection:Disconnect()
	end

	table.clear(connections)

	if children then
		children:Disconnect()
		children = nil
	end
end

local function watchRuntime()
	if closed then
		return
	end

	if not script:IsDescendantOf(game) then
		close()
		return
	end

	local found = storage:FindFirstChild("PFX")
	local runtime = if found and found:IsA("ModuleScript") then found else nil
	if runtime == candidate then
		return
	end

	if children then
		children:Disconnect()
		children = nil
	end

	candidate = runtime

	if not runtime then
		return
	end

	local attempted = false
	local function startIfReady()
		if closed or attempted or candidate ~= runtime or runtime.Parent ~= storage then
			return
		end

		if not script:IsDescendantOf(game) then
			close()
			return
		end

		for _, name in requiredModules do
			local dependency = runtime:FindFirstChild(name)
			if not dependency or not dependency:IsA("ModuleScript") then
				return
			end
		end

		attempted = true
		local observation = children
		local api = loadRuntime(runtime)

		if
			not closed
			and children == observation
			and script:IsDescendantOf(game)
			and storage:FindFirstChild("PFX") == runtime
		then
			close()
			api.start()
		end
	end

	children = runtime.ChildAdded:Connect(startIfReady)
	startIfReady()
end

table.insert(connections, script.Destroying:Connect(close))
table.insert(connections, storage.ChildAdded:Connect(watchRuntime))
table.insert(connections, storage.ChildRemoved:Connect(watchRuntime))
watchRuntime()
