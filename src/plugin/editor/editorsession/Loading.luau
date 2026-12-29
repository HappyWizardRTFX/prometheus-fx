--!strict
-- Reads the curve from the emitter.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Sources = require(script.Parent.Parent.Parent.Shared.curves.ValueSource)
local Store = require(script.Parent.Parent.Parent.studio.DocumentStore)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Loading = {}

function Loading.reload(self: Contract.Session)
	if self.closed then
		return
	end

	if self.operation then
		self:cancel()

		if self.operation then
			return
		end
	end

	self.epoch += 1
	self.constraintWork, self.constraintError, self.constraintResult = nil, nil, nil
	self.revision += 1
	self.compiled = nil
	self.compileThread = nil
	self.appliedArtifact = nil
	local previous, selection, active = self.document, self.selection, self.activeId

	self.expected = self.binding.read()
	self.dirty = false
	self.deleted = not self.binding.alive()
	self.readonly = self.expected.invalidMetadata == true
	self.message = if self.readonly then "Invalid authoring storage; original preserved" else ""
	self.document = self.binding.importNative(self.expected.native)

	local nativeImport = true
	local text = self.expected.metadata
	if text then
		local judge = self.binding.keepAuthored
		local saved, problem = Store.effectiveAuthoring(
			text,
			self.definition,
			self.expected.native,
			if judge
				then function()
					return judge(self.expected)
				end
				else nil
		)

		if saved then
			nativeImport = false
			self.document = Sources.copyDocument(saved)
			self.dirty = saved.pendingNative == true
		elseif problem then
			self.readonly = true
			self.message = problem
		else
			self.message = "Native curve updated."
		end
	end

	-- Native edits have no author GUIDs. Reuse unique matching native times so
	-- the active endpoint remains editable, without merging neighboring keys.
	if nativeImport then
		local color = self.document.source.kind == "ColorGradient"
		local channel = if color then "r" else "value"
		local old = previous.source.channels[channel]
		local current = self.document.source.channels[channel]
		if old and current then
			for i, key in current.keys do
				local candidate: Types.Key? = nil
				local oldCount, newCount = 0, 0

				for _, oldKey in old.keys do
					if Store.float32(oldKey.t) == key.t then
						oldCount += 1
					end
				end

				for _, other in current.keys do
					if other.t == key.t then
						newCount += 1
					end
				end

				if oldCount == 1 and newCount == 1 then
					for _, other in old.keys do
						if Store.float32(other.t) == key.t then
							candidate = other
						end
					end
				end

				if candidate and selection[candidate.id] then
					local linked: { string } = if color then { "r", "g", "b" } else { "value", "envelope" }
					for _, name in linked do
						local c = self.document.source.channels[name]
						if c and c.keys[i] and c.keys[i].t == key.t then
							c.keys[i].id = candidate.id
						end
					end
				end
			end
		end
	end

	local surviving = {}

	for _, curve in self.document.source.channels do
		for _, key in curve.keys do
			if selection[key.id] then
				surviving[key.id] = true
			end
		end
	end

	self.selection = surviving
	self.activeId = if active and surviving[active] then active else nil
	local checked, err = Store.validate(self.document, self.definition)
	if
		checked
		and (
			self.document.source.kind == "Channels"
			or (self.document.source.kind == "Constant" and not self.document.source.channels.value)
		)
	then
		self.readonly = true
		self.message = "Unsupported authoring source; native data is shown read-only."
	end

	if not checked then
		self.readonly = true
		self.message = err or "Invalid document"
		if self.document.source.kind == "NativeEnvelope" then
			local value = self.document.source.channels.value
			for i = 2, #value.keys do
				if value.keys[i].t == value.keys[i - 1].t then
					self.message =
						"Native scalar keys at the same time are not supported; original preserved."

					break
				end
			end
		end
	end

	self:emit()
end

function Loading.observe(self: Contract.Session)
	if self.closed then
		return
	end

	if not self.binding.alive() then
		self.deleted = true
		self:cancel()
		self.message = "Target was removed. Refresh after restoring it."
		self:emit()

		return
	end

	local current = self.binding.read()
	if Helpers.same(current, self.expected) then
		return
	end

	self:cancel()
	self:reload()
end

return Loading
