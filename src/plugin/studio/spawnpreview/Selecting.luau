--!strict
-- Follows the selection and lets emitters go.
local Resolver = require(script.Parent.Parent.SelectionEmitters)
local Contract = require(script.Parent.Contract)

local Selecting = {}

local function excludePending(command: Contract.Explicit, removed: { [ParticleEmitter]: boolean }): boolean
	local excluded = command.excluded or {}

	for source in removed do
		excluded[source] = true
	end

	command.excluded = excluded
	for _, root in command.roots do
		if not root:IsA("ParticleEmitter") or not excluded[root] then
			return false
		end
	end

	return true
end

function Selecting.releaseSources(self: Contract.Preview, removed: { [ParticleEmitter]: boolean })
	if self.request and excludePending(self.request, removed) then
		self.request = nil
		self.resolveExplicit:cancel()
	end

	for i = #self.requests, 1, -1 do
		if excludePending(self.requests[i], removed) then
			table.remove(self.requests, i)
		end
	end

	local paused = self.pausedScope
	if paused then
		paused.result = Resolver.without(paused.result, removed)
		if #paused.result.members == 0 then
			self.pausedScope, self.pausedReplay = nil, nil
		end
	elseif self.target and removed[self.target] then
		self.pausedReplay = nil
	end

	if self.target and removed[self.target] then
		self.observation:stop()
	end

	self.controller:releaseSources(removed)

	for _, companion in table.clone(self.companions) do
		companion:releaseSources(removed)
	end

	self:_dropIdleCompanions()
	self:_sync()
end

function Selecting.releaseForApply(self: Contract.Preview, target: ParticleEmitter): (boolean, string?)
	if self.closed then
		return false, "The preview controller is closed."
	end

	self:releaseSources({ [target] = true })
	return true, nil
end

function Selecting.selectionChanged(self: Contract.Preview)
	if self.pausedReplay ~= nil and not self.pausedScope then
		self:stop()
	end

	self.controller:selectionChanged()
	self:_sync()
end

function Selecting.setEditFocused(self: Contract.Preview, focused: boolean)
	if focused then
		self.focusReceived = true
	else
		self.blurReceived = true
	end
end

return Selecting
