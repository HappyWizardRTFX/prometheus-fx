--!strict
-- Reads the emitter and follows its changes.
local History = game:GetService("ChangeHistoryService")
local Collection = game:GetService("CollectionService")
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local Model = require(script.Parent.Parent.SpawnModel)
local SpawnMute = require(script.Parent.Parent.SpawnMute)
local Recovery = require(script.Parent.Parent.SpawnRecovery)
local Timings = require(script.Parent.Parent.SpawnModeTimings)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Reading = {}

function Reading._read(self: Contract.Binding)
	local e = self.target
	if not e then
		return
	end

	local hasV2 = Schema.hasV2(e)
	self.controlled = e:GetAttribute("RTFXSpawn") ~= nil or hasV2
	if self.controlled and not self.operation then
		self:clearNativeMute()
		self:releaseBatchNativeMute(e)
	end

	self.config, self.issues, self.legacy = Schema.readV2(e)
	self.recovery = nil
	if self.controlled and Recovery.future(e) then
		self.config = nil
		self.issues = { { field = "Version", message = "Made with a newer PFX. Update the plugin to edit." } }
	elseif hasV2 and not self.legacy then
		self.recovery = Recovery.propose(e, self.config, self.issues, self.lastValidSpawn[e])
		if self.recovery then
			self.config = self.recovery.config
		elseif self.config then
			self.lastValidSpawn[e] = self.config
		end
	end

	if not self.recovery then
		self.config = Helpers.orderedConfig(e, self.config)
	end

	self.readOnly = self.controlled and self.config == nil
	self.lifetime = { min = e.Lifetime.Min, max = e.Lifetime.Max }
	self.nativeRate, self.autoPlay = e.Rate, e:HasTag(Schema.tag) or e:HasTag(Schema.legacyTag)
	if not self.controlled then
		local remembered = self.pendingNative or self.nativeStreams[e]
		local stream = if remembered then Model.streamCopy(remembered) else Model.newStream()
		stream.rate = { kind = "Fixed", a = e.Rate }
		self.config = { version = 2, stream = stream, bursts = {}, onFinish = "Complete" }
		self.nativeStreams[e] = Model.streamCopy(stream)
	end

	local replayOwnsMute: Configuration? = nil

	if self.config then
		self.ids, replayOwnsMute = self.identity.read(e, self.config, self.pendingIds, true)
		Timings.restore(self.modeTimings, e, self.ids, self.config)
		local stream = self.config.stream
		local repeatTiming = Timings.matchedRepeat(e)
		if stream and stream.mode ~= "Repeat" and repeatTiming then
			stream.times, stream.endless = repeatTiming.X, if repeatTiming.Y == 1 then true else nil
		end
	else
		self.ids = { bursts = {} }
	end

	self.pendingIds, self.pendingNative = nil, nil

	-- Projection is edit-session state. Native Undo must only capture authored tracks.
	if not self.operation then
		if
			not self.controlled
			and self.ids.stream
			and self.mute.get(e, self.ids.stream)
			and not (self.nativeMute and self.nativeMute.lease.emitter == e and self.nativeMute.id == self.ids.stream)
			and not self.batchNativeMutes[e]
		then
			self.mute.set(e, self.ids.stream, false)
		end

		local projected, problem = self.mute.project(
			e,
			self.ids.stream,
			self.ids.bursts,
			self.options.previewWritable,
			replayOwnsMute,
			self.ids.more
		)

		if not projected then
			self.message = problem or "Could not show the preview mute status."
		elseif self.message == SpawnMute.conflict then
			self.message = ""
		end
	end

	local present: { [string]: boolean } = {}

	if self.ids.stream then
		present[self.ids.stream] = true
	end

	if self.ids.more then
		for _, id in self.ids.more do
			present[id] = true
		end
	end

	for _, id in self.ids.bursts do
		present[id] = true
	end

	if self.selectedId and not present[self.selectedId] then
		self.selectedId = nil
	end

	if self.expandedId and not present[self.expandedId] then
		self.expandedId = nil
	end

	for id in self.collapsed do
		if not present[id] then
			self.collapsed[id] = nil
		end
	end

	self.snapshot = Helpers.snapshot(e)
end

function Reading.refresh(self: Contract.Binding)
	if self.closed or self.applying or not self.target or (self.operation and self.operation.group) then
		return
	end

	local actual = Helpers.snapshot(self.target)
	local dataChanged = not Helpers.same(actual, self.snapshot, true)
	if not dataChanged then
		self.snapshot["@Enabled"] = actual["@Enabled"]
		self.snapshot["@SoloEnabled"] = actual["@SoloEnabled"]

		if not self.identity.pending(self.target) then
			return
		end

		-- Deferred history may arrive after this state was already read. Consume
		-- its identity snapshot without invalidating a fresh text/capture lease
		-- unless it actually restores different track identities.
		local prior = self.ids
		self:_read()
		local priorMore: { string } = prior.more or {}
		local currentMore: { string } = self.ids.more or {}
		local identitiesChanged = prior.stream ~= self.ids.stream
			or #prior.bursts ~= #self.ids.bursts
			or #priorMore ~= #currentMore

		for i, id in priorMore do
			identitiesChanged = identitiesChanged or currentMore[i] ~= id
		end

		for i, id in prior.bursts do
			identitiesChanged = identitiesChanged or self.ids.bursts[i] ~= id
		end

		if not identitiesChanged then
			return
		end
	end

	if self.operation then
		self:finish(true)
		self.message =
			"Spawn edit cancelled because the target changed externally; external values were preserved."
	end

	self:_read()
	self.revision += 1
	self.commitRevision += 1
	self:emit()
end

function Reading.bind(self: Contract.Binding, target: Instance?): boolean
	if Temporary.is(target) then
		target = nil
	end

	if self.closed then
		return false
	end

	if target == self.target then
		self:refresh()
		return true
	end

	if not self:finish(true) then
		return false
	end

	self:clearNativeMute()

	for _, connection in self.connections do
		connection:Disconnect()
	end

	table.clear(self.connections)
	self.target = if target and target:IsA("ParticleEmitter") then target else nil
	self.config, self.issues = nil, {}
	self.recovery = nil
	self.legacy = nil
	self.pendingIds, self.pendingNative = nil, nil
	self.selectedId, self.expandedId = nil, nil

	table.clear(self.collapsed)
	self.controlled, self.readOnly, self.autoPlay = false, false, false
	self.message, self.snapshot = "", {}
	self.importDraft = nil
	self.epoch += 1
	self.revision += 1
	self.commitRevision += 1
	local e = self.target

	if e then
		self:_read()
		local queued = false
		local function changed()
			if queued or self.closed then
				return
			end

			queued = true
			task.defer(function()
				queued = false

				if self.target == e then
					self:refresh()
				end
			end)
		end

		table.insert(
			self.connections,
			e.AttributeChanged:Connect(function(key)
				if
					Schema.isRuntimeKey(key)
					or key == "EmitCount"
					or key == "EmitDelay"
					or key == "EmitDuration"
					or key == "PFXRangeOrder"
					or key == "PFXLifeRange"
				then
					changed()
				end
			end)
		)

		for _, key in { "Rate", "Lifetime", "Enabled" } do
			table.insert(self.connections, e:GetPropertyChangedSignal(key):Connect(changed))
		end

		for _, tag in { Schema.tag, Schema.legacyTag, Schema.burstTag, Schema.durationTag } do
			for _, signal in
				{ Collection:GetInstanceAddedSignal(tag), Collection:GetInstanceRemovedSignal(tag) }
			do
				table.insert(
					self.connections,
					signal:Connect(function(item: Instance)
						if item == e then
							changed()
						end
					end)
				)
			end
		end

		table.insert(self.connections, History.OnUndo:Connect(changed))
		table.insert(self.connections, History.OnRedo:Connect(changed))
	end

	self:emit()
	return true
end

return Reading
