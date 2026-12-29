--!strict
-- UI selection context is independent of a running batch's fixed roster.
local Collection = game:GetService("CollectionService")
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Resolver = require(script.Parent.SelectionEmitters)
local Config = require(script.Parent.PreviewConfig)
local Temporary = require(script.Parent.TemporaryPreview)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)

local Model = {}
Model.__index = Model

export type Skipped = { name: string, reason: string }

type MemberWatch = {
	links: { RBXScriptConnection },
	count: number,
	leaves: Resolver.PreparedLeaves?,
	result: Resolver.Result?,
}

export type Ports = {
	reader: Config.Reader?,
	allowed: ((ParticleEmitter) -> boolean)?,
	features: Config.Features?,
	changed: (() -> ())?,
	resolver: Resolver.Ports?,
}

export type Model = typeof(setmetatable(
	{} :: {
		ports: Ports,
		resolver: Resolver.Resolver,
		roots: { Instance },
		result: Resolver.Result?,
		links: { RBXScriptConnection },
		memberLinks: { RBXScriptConnection },
		preparedMembers: MemberWatch?,
		enabled: boolean,
		closed: boolean,
		pending: boolean,
		queued: thread?,
		rewatch: boolean,
		revision: number,
		epoch: number,
		previewable: number,
		skipped: { Skipped },
		message: string,
	},
	Model
))

local function notify(self: Model)
	if not self.closed and self.ports.changed then
		self.ports.changed()
	end
end

local function watchMembers(self: Model, emitters: { ParticleEmitter }, result: Resolver.Result?): MemberWatch
	local leaves: Resolver.PreparedLeaves? = if result
		then nil
		else { members = table.freeze(emitters), membership = {} }

	local watch: MemberWatch =
		{ links = table.create(#emitters), count = #emitters, leaves = leaves, result = result }

	local function changed(name: string)
		if
			watch.result ~= nil
			and self.result == watch.result
			and (
				Schema.isScheduleAttribute(name)
				or name == Identity.temporary.attribute
				or name == Identity.temporary.legacy
			)
		then
			self:_queue()
		end
	end

	for index, emitter in emitters do
		watch.links[index] = emitter.AttributeChanged:Connect(changed)

		if leaves then
			leaves.membership[emitter] = true
		end
	end

	if leaves then
		table.freeze(leaves.membership)
	end

	return watch
end

local function disconnectMembers(links: { RBXScriptConnection })
	for _, link in links do
		link:Disconnect()
	end

	table.clear(links)
end

local function discardPrepared(self: Model)
	local watch = self.preparedMembers
	self.preparedMembers = nil

	if watch then
		disconnectMembers(watch.links)
	end
end

local function disconnect(self: Model)
	for _, link in self.links do
		link:Disconnect()
	end

	table.clear(self.links)
	disconnectMembers(self.memberLinks)

	if self.queued then
		pcall(task.cancel, self.queued)
		self.queued = nil
	end

	self.rewatch = false
end

function Model.prepareMembers(self: Model, requested: { ParticleEmitter }): (() -> ())?
	if self.closed or self.preparedMembers then
		return nil
	end

	local emitters: { ParticleEmitter } = {}

	for _, emitter in requested do
		if emitter:IsDescendantOf(workspace) then
			table.insert(emitters, emitter)
		end
	end

	local watch = watchMembers(self, emitters)
	self.preparedMembers = watch

	return function()
		if self.preparedMembers == watch then
			discardPrepared(self)
		end
	end
end

function Model.new(ports: Ports?): Model
	local configured: Ports = ports or {}

	return setmetatable({
		ports = configured,
		resolver = Resolver.new(configured.resolver),
		roots = {},
		result = nil,
		links = {},
		memberLinks = {},
		enabled = false,
		closed = false,
		pending = false,
		queued = nil,
		rewatch = false,
		revision = 0,
		epoch = 0,
		previewable = 0,
		skipped = {},
		message = "",
	}, Model)
end

function Model._watch(self: Model)
	for _, link in self.links do
		link:Disconnect()
	end

	table.clear(self.links)
	self.rewatch = false
	local epoch = self.epoch
	local function queued()
		if self.epoch == epoch then
			self:_queue()
		end
	end

	local function scheduleTagChanged(object: Instance)
		local current = self.result
		if
			self.epoch == epoch
			and current
			and object:IsA("ParticleEmitter")
			and current.membership[object]
		then
			self:_queue()
		end
	end

	for _, tag in { Schema.burstTag, Schema.durationTag } do
		table.insert(self.links, Collection:GetInstanceAddedSignal(tag):Connect(scheduleTagChanged))
		table.insert(self.links, Collection:GetInstanceRemovedSignal(tag):Connect(scheduleTagChanged))
	end

	local leaves = #self.roots > 1
	local selected: { [Instance]: boolean } = {}
	local prepared = if leaves and self.preparedMembers then self.preparedMembers.leaves else nil
	if prepared and #prepared.members == #self.roots then
		local matches = true

		for index, root in self.roots do
			if root ~= prepared.members[index] then
				matches = false
				break
			end
		end

		if matches then
			-- These child-move callbacks only check identity. The resolver
			-- still validates current ancestry and preview ownership.
			selected = prepared.membership :: any
		end
	end

	if not next(selected) then
		for _, root in self.roots do
			selected[root] = true
			leaves = leaves and root:IsA("ParticleEmitter")
		end
	end

	local watchedRoots = selected
	local parents: { [Instance]: boolean } = {}

	for _, root in self.roots do
		local emitter = leaves or root:IsA("ParticleEmitter")
		if not emitter then
			if root == workspace or root:IsA("Terrain") then
				continue
			end

			if
				not (
					root:IsA("BasePart")
					or root:IsA("Attachment")
					or root:IsA("Model")
					or root:IsA("Folder")
				)
			then
				continue
			end
		end

		if #self.roots == 1 then
			table.insert(
				self.links,
				root:GetPropertyChangedSignal("Name"):Connect(function()
					if self.epoch == epoch then
						notify(self)
					end
				end)
			)
		end

		local parent = root.Parent
		if leaves and parent and parents[parent] then
			continue
		end

		if leaves and parent and parent ~= workspace and not parent:IsA("Terrain") then
			parents[parent] = true

			local function childMoved(child: Instance)
				if self.epoch == epoch and watchedRoots[child] then
					self.rewatch = true
					self:_queue()
				end
			end

			table.insert(self.links, parent.ChildAdded:Connect(childMoved))
			table.insert(self.links, parent.ChildRemoved:Connect(childMoved))
			table.insert(self.links, parent.AncestryChanged:Connect(queued))
		else
			table.insert(self.links, root.AncestryChanged:Connect(queued))

			if not emitter then
				local function descendant(object: Instance)
					if object:IsA("ParticleEmitter") then
						queued()
					end
				end

				table.insert(self.links, root.DescendantAdded:Connect(descendant))
				table.insert(self.links, root.DescendantRemoving:Connect(descendant))
			end
		end
	end
end

function Model._queue(self: Model)
	if self.closed or not self.enabled or self.queued then
		return
	end

	local revision = self.revision
	self.queued = task.defer(function()
		self.queued = nil
		if not self.closed and self.enabled and self.revision == revision then
			if self.rewatch then
				self:_watch()
			end

			self:refresh()
		end
	end)
end

function Model.refresh(self: Model)
	if self.closed or not self.enabled then
		return
	end

	self.revision += 1
	local revision = self.revision
	self.pending, self.previewable, self.skipped, self.message = true, 0, {}, ""
	local ok, problem = pcall(function()
		local leaves = if self.preparedMembers then self.preparedMembers.leaves else nil
		self.resolver:resolve(self.roots, function(result)
			if self.closed or not self.enabled or self.revision ~= revision then
				return
			end

			local accepted, skipped = 0, {}

			for _, exclusion in result.exclusions do
				table.insert(skipped, { name = exclusion.root.Name, reason = exclusion.reason })
			end

			local bulk = #result.members > 2000
			local plain = if bulk
					and leaves
					and result.members == leaves.members
				then Config.inspectPlainRoster(self.ports.allowed)
				else nil
			local temporary = if bulk and not plain then Temporary.readScope(workspace) else nil

			for _, emitter in result.members do
				local plainInfo = if plain then plain(emitter) else nil
				if not plainInfo and bulk and not temporary then
					temporary = Temporary.readScope(workspace)

					-- A full inspection may use the caller's reader. Do not retain
					-- earlier roster facts after that callback.
					plain = nil
				end

				local info = plainInfo
					or Config.inspect(
						emitter,
						self.ports.reader,
						self.ports.features,
						self.ports.allowed,
						temporary
					)

				if self.closed or self.revision ~= revision then
					return
				end

				if info.config then
					accepted += 1
				elseif not info.native then
					-- Plain Roblox emitters already have a row badge. Only failures
					-- that can appear in the card need a name and a warning record.
					table.insert(
						skipped,
						{ name = emitter.Name, reason = info.reason or "Preview unavailable." }
					)
				end
			end

			self.result, self.previewable, self.skipped, self.pending = result, accepted, skipped, false
			disconnectMembers(self.memberLinks)
			local prepared = self.preparedMembers
			if prepared and prepared.count ~= #result.members then
				prepared = nil
			end

			if prepared and prepared.leaves and prepared.leaves.membership ~= result.membership then
				for _, emitter in result.members do
					if not prepared.leaves.membership[emitter] then
						prepared = nil
						break
					end
				end
			end

			if prepared then
				self.preparedMembers = nil
				prepared.result = result
				prepared.leaves = nil
				self.memberLinks = prepared.links
			else
				local observed = result.members

				-- An explicitly selected emitter can be temporarily filtered.
				-- Keep hearing its marker changes while Explorer stays unchanged.
				for _, root in self.roots do
					if root:IsA("ParticleEmitter") and not result.membership[root] then
						if observed == result.members then
							observed = table.clone(observed)
						end

						table.insert(observed, root)
					end
				end

				self.memberLinks = watchMembers(self, observed, result).links
			end

			notify(self)
		end, leaves)
	end)

	if not ok and self.revision == revision and not self.closed then
		self.resolver:cancel()
		self.result, self.pending, self.message =
			nil, false, "Selection is unavailable: " .. ErrorText.clean(problem)
		notify(self)
	elseif self.pending and self.revision == revision then
		-- Publish Preparing only when the resolver actually yielded. Direct
		-- selections already sent their completed notification.
		notify(self)
	end
end

function Model.set(self: Model, roots: { Instance }, enabled: boolean): boolean
	if self.closed or (self.enabled == enabled and Resolver.same(self.roots, roots)) then
		return false
	end

	disconnect(self)
	self.resolver:cancel()
	self.epoch += 1
	self.revision += 1
	self.roots, self.enabled, self.result, self.pending = table.clone(roots), enabled, nil, false
	self.previewable, self.skipped, self.message = 0, {}, ""

	if enabled then
		self:_watch()
		self:refresh()
	end

	return enabled
end

function Model.title(self: Model): string
	return if #self.roots == 1 then self.roots[1].Name else "Selection"
end

function Model.tick(self: Model)
	if not self.closed and self.pending and self.resolver.message ~= "" then
		self.revision += 1
		local problem = self.resolver.message
		self.resolver:cancel()
		self.result, self.pending, self.message = nil, false, problem
		notify(self)
	end
end

function Model.close(self: Model)
	if self.closed then
		return
	end

	self.closed, self.enabled, self.pending = true, false, false
	self.epoch += 1
	discardPrepared(self)
	disconnect(self)
	self.resolver:close()
	self.roots, self.result, self.skipped = {}, nil, {}
end

return Model
