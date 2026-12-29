--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Resolver = require(script.Parent.SelectionEmitters)
local Session = require(script.Parent.PreviewSession)

local Controller = {}
Controller.__index = Controller

export type Ports = Session.Ports & {
	selection: (() -> { Instance })?,
	resolver: Resolver.Ports?,
	native: ((ParticleEmitter, string) -> boolean)?,
}

export type Controller = typeof(setmetatable(
	{} :: {
		ports: Ports,
		session: Session.Session,
		resolver: Resolver.Resolver,
		generation: number,
		resolving: boolean,
		closed: boolean,
		visible: boolean,
		running: boolean,
		owner: string,
		kind: string,
		message: string,
		snapshot: Resolver.Result?,
		roots: { Instance },
		control: Resolver.Control?,
		scopeId: string | number,
		ignoredRoots: { Resolver.Exclusion },
		replayIntent: boolean,
		fixed: boolean,
		notifyFailures: number,
	},
	Controller
))

local function notify(self: Controller)
	if not self.closed and self.ports.changed then
		if not pcall(self.ports.changed) then
			self.notifyFailures += 1
		end
	end
end

function Controller.new(ports: Ports?): Controller
	local configured: Ports = ports or {}
	local sessionPorts: Session.Ports = {
		reader = configured.reader,
		features = configured.features,
		allowed = configured.allowed,
		player = configured.player,
		now = configured.now,
		prepare = configured.prepare,
		preflight = configured.preflight,
		guard = configured.guard,
		activated = configured.activated,
		chunk = configured.chunk,
	}

	local self: Controller = setmetatable({
		ports = configured,
		session = Session.new(sessionPorts),
		resolver = Resolver.new(configured.resolver),
		generation = 0,
		resolving = false,
		closed = false,
		visible = false,
		running = false,
		owner = "",
		kind = "",
		message = "",
		snapshot = nil,
		roots = {},
		control = nil,
		scopeId = 0,
		ignoredRoots = {},
		replayIntent = false,
		fixed = false,
		notifyFailures = 0,
	}, Controller)

	self.session.ports.changed = function()
		if not self.closed then
			self.message = self.session.message
			if not self.resolving then
				self.replayIntent = self.session.replay
			end

			notify(self)
		end
	end

	return self
end

local function selection(self: Controller): { Instance }?
	local read = self.ports.selection
	if not read then
		return {}
	end

	local ok, result = pcall(read)
	return if ok then result else nil
end

function Controller.current(self: Controller, generation: number): boolean
	if
		self.closed
		or self.generation ~= generation
		or self.running
		or (self.owner == "Panel" and not self.fixed and not self.visible)
	then
		return false
	end

	local control = self.control
	if not control or self.fixed then
		return true
	end

	local selected = selection(self)

	return not self.closed
		and self.generation == generation
		and not self.running
		and (self.owner ~= "Panel" or self.visible)
		and selected ~= nil
		and Resolver.compatible(control, selected)
end

function Controller.stop(self: Controller)
	self.generation += 1
	local generation = self.generation
	self.resolving, self.snapshot, self.control = false, nil, nil
	self.roots = {}
	self.replayIntent, self.fixed = false, false
	self.resolver:cancel()

	if self.generation ~= generation then
		return
	end

	self.resolver.message = ""
	self.session:stop()

	if self.generation ~= generation then
		return
	end

	self.message = ""
	notify(self)
end

function Controller._beginResolved(
	self: Controller,
	result: Resolver.Result,
	generation: number,
	continuing: { [ParticleEmitter]: boolean }?
): boolean
	self.snapshot, self.resolving, self.ignoredRoots = result, false, result.exclusions
	self.session.replay = self.replayIntent
	local started = self.session:emit({
		id = self.scopeId,
		kind = self.kind,
		owner = self.owner,
		members = result.members,
		continuing = continuing,

		-- Plain streams play only when the command names that one emitter.
		native = function(emitter)
			if not self.fixed then
				return false
			end

			return self.kind == "Single"
				or (#result.roots == 1 and result.roots[1] == emitter)
				or (continuing ~= nil and continuing[emitter] == true)
				or (self.ports.native ~= nil and self.ports.native(emitter, self.kind))
		end,

		valid = function(emitter)
			local current = self.snapshot
			return current ~= nil and Resolver.contains(current, emitter)
		end,

		current = function()
			return self:current(generation)
		end,
	})

	if not started and self.generation == generation then
		self.message = "Preview context changed before preparation."
		notify(self)
	end

	return started
end

function Controller.releaseSources(self: Controller, removed: { [ParticleEmitter]: boolean })
	if not self.snapshot then
		if self.resolving then
			for source in removed do
				if Resolver.covers(self.roots, source) then
					self:stop()
					break
				end
			end
		end

		return
	end

	local nextRoster = Resolver.without(self.snapshot, removed)
	if nextRoster == self.snapshot then
		return
	end

	if #nextRoster.members == 0 then
		self:stop()
	else
		self.snapshot = nextRoster
		self.session:releaseSources(removed)
	end
end

-- The explicit transport resolves and reserves the roster before giving it to a Player.
function Controller.startResolved(
	self: Controller,
	result: Resolver.Result,
	owner: string,
	kind: string,
	replay: boolean,
	continuing: { [ParticleEmitter]: boolean }?
): boolean
	-- An accepted transport command owns its captured roster while admission is pending.
	if self.closed or self.running then
		return false
	end

	local generation = self.generation + 1
	self:stop()

	if self.closed or self.generation ~= generation then
		return false
	end

	self.owner, self.kind, self.scopeId = owner, kind, generation
	self.roots, self.fixed, self.replayIntent = result.roots, true, replay
	return self:_beginResolved(result, generation, continuing)
end

function Controller.emit(
	self: Controller,
	roots: { Instance },
	owner: string,
	kind: string,
	id: (string | number)?
): boolean
	if self.closed or self.running or (owner == "Panel" and not self.visible) then
		return false
	end

	if self.resolving or self.session.state == "Preparing" then
		return false
	end

	local entered, rootsSnapshot = self.generation, table.clone(roots)
	local selected = selection(self)

	if
		self.closed
		or self.generation ~= entered
		or self.running
		or (owner == "Panel" and not self.visible)
		or self.resolving
		or self.session.state == "Preparing"
	then
		return false
	end

	if not selected then
		self.message = "Explorer selection is unavailable."
		notify(self)
		return false
	end

	local replay = self.session.replay and owner ~= "StudioAction"
	local generation = self.generation + 1
	self:stop()

	if self.closed or self.generation ~= generation then
		return false
	end

	self.owner, self.kind, self.scopeId = owner, kind, id or generation
	self.roots = table.freeze(rootsSnapshot)
	self.control = if self.ports.selection then Resolver.control(selected) else nil
	self.resolving, self.message, self.ignoredRoots = true, "", {}
	self.replayIntent = replay
	notify(self)

	if not self:current(generation) then
		if self.generation == generation then
			self:stop()
		end

		return false
	end

	local resolved, problem = pcall(function()
		self.resolver:resolve(rootsSnapshot, function(result)
			if not self:current(generation) then
				if self.generation == generation and not self.closed then
					self:stop()
				end

				return
			end

			self:_beginResolved(result, generation)
		end)

		return true
	end)

	if not resolved and self.generation == generation then
		self:stop()

		if self.generation == generation + 1 then
			self.message = "Preview selection could not be prepared: " .. ErrorText.clean(problem)
			notify(self)
		end

		return false
	end

	return self.generation == generation
end

function Controller.setReplay(
	self: Controller,
	value: boolean,
	roots: { Instance }?,
	kind: string?,
	id: (string | number)?
): boolean
	if self.closed then
		return false
	end

	-- Off before the first frame cancels a pending Loop. Let an already
	-- emitted cycle finish, without starting a new one on the next update.
	if not value and self.replayIntent and (self.resolving or self.session.state == "Preparing") then
		self:stop()
		return true
	end

	if value and self.owner == "StudioAction" then
		if not self.visible then
			return false
		end

		-- Explicit Replay in an open panel becomes panel-owned playback.
		self.owner, self.session.owner = "Panel", "Panel"
		if self.session.request then
			self.session.request.owner = "Panel"
		end
	end

	self.replayIntent = value
	if self.resolving then
		notify(self)
		return true
	end

	if not value then
		return self.session:setReplay(false)
	end

	if
		self.resolving
		or self.session.state == "Preparing"
		or self.session.state == "Active"
		or self.session.state == "Draining"
		or self.session.state == "ReplayGap"
	then
		return self.session:setReplay(true)
	end

	if not roots then
		return false
	end

	self.session.replay = true
	local started = self:emit(roots, "Panel", kind or "Selection", id)
	if not started then
		self.session.replay = false
	end

	return started
end

function Controller.selectionChanged(self: Controller)
	if self.control and not self:current(self.generation) then
		self:stop()
	end
end

function Controller.context(self: Controller, visible: boolean, running: boolean)
	local closedPanel = self.visible and not visible
	local changedMode = self.running ~= running
	self.visible, self.running = visible, running
	if self.closed then
		return
	end

	if changedMode or (closedPanel and self.owner == "Panel" and not self.fixed) then
		self:stop()
	end
end

function Controller.update(self: Controller, dt: number)
	if self.closed then
		return
	end

	if (self.resolving or self.session.request ~= nil) and not self:current(self.generation) then
		self:stop()
		return
	end

	if self.resolver.message ~= "" then
		local problem, generation = self.resolver.message, self.generation
		self:stop()

		if self.generation == generation + 1 then
			self.message = problem
			notify(self)
		end

		return
	end

	self.session:update(dt)
end

function Controller.canStop(self: Controller): boolean
	local state = self.session.state

	return self.resolving
		or state == "Preparing"
		or state == "Active"
		or state == "Draining"
		or state == "ReplayGap"
end

function Controller.close(self: Controller)
	if self.closed then
		return
	end

	self.closed, self.generation, self.resolving, self.control, self.snapshot =
		true, self.generation + 1, false, nil, nil
	self.resolver:close()
	self.session:close()
	self.ignoredRoots = {}
	self.roots = {}
end

return Controller
