--!strict
local Scope = {}
Scope.__index = Scope

export type Scope = typeof(setmetatable(
	{} :: {
		connections: { RBXScriptConnection },
		instances: { Instance },
		cleanups: { () -> () },
		destroyed: boolean,
	},
	Scope
))

function Scope.new(): Scope
	return setmetatable({ connections = {}, instances = {}, cleanups = {}, destroyed = false }, Scope)
end

function Scope.track(self: Scope, connection: RBXScriptConnection): RBXScriptConnection
	if self.destroyed then
		connection:Disconnect()
	else
		table.insert(self.connections, connection)
	end

	return connection
end

function Scope.own(self: Scope, instance: Instance)
	if self.destroyed then
		instance:Destroy()
	else
		table.insert(self.instances, instance)
	end
end

function Scope.addCleanup(self: Scope, work: () -> ())
	if self.destroyed then
		work()
	else
		table.insert(self.cleanups, work)
	end
end

function Scope.destroy(self: Scope)
	if self.destroyed then
		return
	end

	self.destroyed = true
	local failed, firstError = false, nil :: any

	for _, work in self.cleanups do
		local ok, problem = pcall(function()
			work()
			return true
		end)
		if not ok and not failed then
			failed, firstError = true, problem
		end
	end

	table.clear(self.cleanups)

	for _, c in self.connections do
		c:Disconnect()
	end

	for _, instance in self.instances do
		instance:Destroy()
	end

	table.clear(self.instances)

	if failed then
		-- Release every owner before preserving the first callback's error.
		error(firstError, 0)
	end
end

function Scope.connectedCount(self: Scope): number
	local count = 0

	for _, c in self.connections do
		if c.Connected then
			count += 1
		end
	end

	return count
end

return Scope
