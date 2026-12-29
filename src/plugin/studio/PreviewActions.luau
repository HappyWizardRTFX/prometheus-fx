--!strict
-- Both keyboard routes submit here. The application advances this queue once
-- per existing engine update; this component owns no update connection/task.
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Resolver = require(script.Parent.SelectionEmitters)

local Actions = {}
Actions.__index = Actions

export type Ports = {
	selection: () -> { Instance },
	guard: (string) -> (boolean, string?),
	settle: () -> boolean,
	emit: ({ Instance }) -> boolean,
	stop: () -> (),
}

type Request = {
	roots: { Instance },
	control: Resolver.Control,
	generation: number,
	frame: number,
	sources: { [string]: boolean },
}

export type Actions = typeof(setmetatable(
	{} :: {
		ports: Ports,
		closed: boolean,
		generation: number,
		frame: number,
		pending: Request?,
		last: Request?,
		message: string,
		submitted: number,
		stopped: number,
		coalesced: number,
		rejected: number,
		flushing: Request?,
	},
	Actions
))

function Actions.new(ports: Ports): Actions
	return setmetatable({
		ports = ports,
		closed = false,
		generation = 0,
		frame = 0,
		pending = nil,
		last = nil,
		message = "",
		submitted = 0,
		stopped = 0,
		coalesced = 0,
		rejected = 0,
		flushing = nil,
	}, Actions)
end

local function allowed(self: Actions, action: string): (boolean, string)
	if self.closed then
		return false, "The editor is closed."
	end

	local ok, value, reason = pcall(self.ports.guard, action)
	return ok and value == true,
		if ok and type(reason) == "string" then reason else "Preview input context is unavailable."
end

local function selection(self: Actions): { Instance }?
	local ok, value = pcall(self.ports.selection)
	if not ok or type(value) ~= "table" then
		return nil
	end

	for _, object in value do
		if typeof(object) ~= "Instance" then
			return nil
		end
	end

	return table.clone(value)
end

local function reject(self: Actions, message: string): boolean
	if not self.closed then
		self.message = message
		self.rejected += 1
	end

	return false
end

function Actions.cancel(self: Actions, preserveDelivery: boolean?)
	local previous = self.pending or self.flushing or self.last
	self.generation += 1
	self.pending, self.flushing = nil, nil
	self.last = if preserveDelivery then previous else nil
	if self.last then
		self.last.frame = self.frame
	end
end

function Actions.trigger(self: Actions, action: string, source: string): boolean
	if self.closed then
		return false
	end

	if
		(action ~= "EmitSelection" and action ~= "StopPreview") or (source ~= "Studio" and source ~= "Local")
	then
		return reject(self, "Unknown preview action.")
	end

	local entered = self.generation
	local canRun, reason = allowed(self, action)

	if self.closed or self.generation ~= entered then
		return false
	end

	if not canRun then
		return reject(self, reason)
	end

	if action == "StopPreview" then
		self:cancel(true)
		local generation = self.generation

		local ok, problem = pcall(function()
			self.ports.stop()
			return true
		end)

		if self.closed or self.generation ~= generation then
			return false
		end

		if not ok then
			return reject(self, "Preview could not stop: " .. ErrorText.clean(problem))
		end

		self.stopped += 1
		self.message = ""
		return true
	end

	local roots = selection(self)

	if self.closed or self.generation ~= entered then
		return false
	end

	if not roots then
		return reject(self, "Explorer selection is unavailable.")
	end

	if #roots == 0 then
		return reject(self, "Select an emitter, Part, Attachment, Model or Folder.")
	end

	local pending = self.pending
	if pending and Resolver.same(pending.control.roots, roots) then
		pending.sources[source] = true
		self.coalesced += 1
		return true
	end

	local last = self.last
	if
		last
		and last.frame == self.frame
		and not last.sources[source]
		and Resolver.compatible(last.control, roots)
	then
		last.sources[source] = true
		self.coalesced += 1
		return true
	end

	self:cancel()
	self.pending = {
		roots = table.freeze(roots),
		control = Resolver.control(roots),
		generation = self.generation,
		frame = self.frame,
		sources = { [source] = true },
	}
	self.message = ""

	return true
end

function Actions._current(self: Actions, request: Request): boolean
	if self.closed or self.generation ~= request.generation then
		return false
	end

	local canRun = allowed(self, "EmitSelection")
	if not canRun or self.closed or self.generation ~= request.generation then
		return false
	end

	local roots = selection(self)

	return not self.closed
		and self.generation == request.generation
		and roots ~= nil
		and Resolver.compatible(request.control, roots)
end

function Actions.tick(self: Actions)
	if self.closed or self.flushing then
		return
	end

	self.frame += 1
	if self.last and self.last.frame < self.frame then
		self.last = nil
	end

	local request = self.pending
	if not request then
		return
	end

	self.pending = nil
	self.flushing = request
	request.frame = self.frame
	self.last = request
	if not self:_current(request) then
		if self.flushing == request then
			self.flushing = nil
		end

		return
	end

	local settled, ready = pcall(self.ports.settle)

	if self.closed or self.generation ~= request.generation then
		if self.flushing == request then
			self.flushing = nil
		end

		return
	end

	if not settled or not ready then
		if self.flushing == request then
			self.flushing = nil
		end

		reject(self, "Finish or cancel the current edit before previewing.")
		return
	end

	if not self:_current(request) then
		if self.flushing == request then
			self.flushing = nil
		end

		return
	end

	local submitted, started = pcall(self.ports.emit, table.clone(request.roots))

	if self.flushing == request then
		self.flushing = nil
	end

	if self.closed or self.generation ~= request.generation then
		return
	end

	if not submitted then
		reject(self, "Preview selection could not start: " .. ErrorText.clean(started))
		return
	end

	if not started then
		reject(self, "Preview is preparing or its context changed; try again.")
		return
	end

	self.submitted += 1
	request.frame = self.frame
	self.last = request
	self.message = ""
end

function Actions.selectionChanged(self: Actions)
	if self.closed then
		return
	end

	local request = self.pending or self.flushing or self.last
	if not request then
		return
	end

	local generation = self.generation
	local roots = selection(self)
	if
		not self.closed
		and self.generation == generation
		and (not roots or not Resolver.compatible(request.control, roots))
	then
		self:cancel(true)
	end
end

function Actions.cancelForTarget(self: Actions, target: ParticleEmitter): boolean
	if self.closed then
		return false
	end

	local request = self.pending or self.flushing
	if request and Resolver.covers(request.roots, target) then
		self:cancel(true)
		return true
	end

	return false
end

function Actions.close(self: Actions)
	if self.closed then
		return
	end

	self.closed = true
	self:cancel()
end

return Actions
