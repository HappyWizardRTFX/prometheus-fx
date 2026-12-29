--!strict
-- Changes several emitters at once.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local BatchEdit = require(script.Parent.Parent.BatchEdit)
local RunService = game:GetService("RunService")
local History = game:GetService("ChangeHistoryService")
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Schedule = require(script.Parent.Parent.Parent.Runtime.Schedule)
local ScheduleText = require(script.Parent.Parent.Parent.Runtime.ScheduleText)
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local Model = require(script.Parent.Parent.SpawnModel)
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local Timings = require(script.Parent.Parent.SpawnModeTimings)
local GroupEmitterEdit = require(script.Parent.Parent.GroupEmitterEdit)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)
local Fields = require(script.Parent.Fields)

local Grouping = {}

local function groupUnavailable(source: Contract.Binding): string?
	if source.legacy or source:importHint() then
		return "legacy import"
	end

	if not source.config or source.readOnly or source.recovery then
		return "unsupported data"
	end

	return nil
end

function Grouping.muteAllInPreview(
	self: Contract.Binding,
	targets: { ParticleEmitter },
	current: () -> boolean
): (boolean, string?)
	if not current() or History:IsRecordingInProgress() or game:GetService("RunService"):IsRunning() then
		return false, "Finish the current Studio edit before changing preview mutes."
	end

	if self.options.previewWritable then
		local ok, problem = self.options.previewWritable(true)
		if not ok then
			return false, problem
		end
	end

	if not current() or History:IsRecordingInProgress() then
		return false, "The preview selection changed. Try again."
	end

	type Plan = {
		source: Contract.Binding,
		emitter: ParticleEmitter,
		previous: { [string]: boolean },
		native: string?,
	}

	local plans: { Plan } = {}
	local on = false

	for _, emitter in targets do
		if not emitter:IsDescendantOf(workspace) or Temporary.is(emitter) then
			return false, "Select a working emitter in Workspace."
		end

		local source = Helpers.favoriteSource(self, emitter)
		local refused = groupUnavailable(source)
		if refused then
			return false, refused
		end

		local ids = table.clone(source.ids.bursts)
		local stream = source.ids.stream
		if stream then
			table.insert(ids, stream)
		end

		if source.ids.more then
			for _, extraId in source.ids.more do
				table.insert(ids, extraId)
			end
		end

		local previous: { [string]: boolean } = {}

		for _, id in ids do
			local muted = self.mute.get(emitter, id)
			previous[id], on = muted, on or not muted
		end

		if #ids > 0 then
			table.insert(plans, {
				source = source,
				emitter = emitter,
				previous = previous,
				native = if not source.controlled then stream else nil,
			})
		end
	end

	if #plans == 0 then
		return false, "Select an emitter with a preview track."
	end

	local touched, acquired = {}, {}
	local ok, problem = pcall(function()
		for _, plan in plans do
			local emitter, native = plan.emitter, plan.native

			assert(
				current() and not History:IsRecordingInProgress(),
				"The preview selection changed. Try again."
			)

			if on then
				local allowed, issue = self.mute.canMark(emitter)
				assert(allowed, issue)

				if native and not plan.previous[native] then
					assert(
						plan.source:canMuteNative() and not SourceEnabled.owns(emitter),
						"Finish the temporary preview before muting its emitter."
					)

					local lease = SourceEnabled.new(emitter, function()
						self:releaseBatchNativeMute(emitter)
						self:emit()
					end)
					self.batchNativeMutes[emitter] = { lease = lease, id = native }
					table.insert(acquired, emitter)
				end
			end

			table.insert(touched, plan)

			for id in plan.previous do
				self.mute.set(emitter, id, on)
			end

			local projected, issue = self.mute.project(
				emitter,
				plan.source.ids.stream,
				plan.source.ids.bursts,
				nil,
				nil,
				plan.source.ids.more
			)
			assert(projected, issue)
		end
	end)

	if not ok then
		for _, emitter in acquired do
			self:releaseBatchNativeMute(emitter)
		end

		for _, plan in touched do
			for id, before in plan.previous do
				self.mute.set(plan.emitter, id, before)
			end

			self.mute.project(
				plan.emitter,
				plan.source.ids.stream,
				plan.source.ids.bursts,
				nil,
				nil,
				plan.source.ids.more
			)
		end

		return false, ErrorText.clean(problem)
	end

	if not on then
		for _, plan in plans do
			self:releaseBatchNativeMute(plan.emitter)

			if self.nativeMute and self.nativeMute.lease.emitter == plan.emitter then
				self:clearNativeMute()
			end
		end
	end

	self.message = ""
	self.commitRevision += 1
	self:emit()

	return true, if on then "Muted all tracks in preview" else "Unmuted all tracks in preview"
end

function Grouping.groupInfo(
	self: Contract.Binding,
	emitter: ParticleEmitter
): (Schema.ConfigV2?, string?, string?, { [string]: string }?, boolean?)
	local source = Helpers.favoriteSource(self, emitter)
	local reason = groupUnavailable(source)
	local config = source.config
	if reason or not config then
		return nil, nil, reason
	end

	local visible = Timings.visible(config)
	local repeatTiming = Timings.matchedRepeat(emitter)
	local key = ScheduleText.encode(visible)
		.. "|"
		.. tostring(source.snapshot["@Lifetime"])
		.. "|"
		.. tostring(source.snapshot["@LifeRange"])
		.. "|"
		.. tostring(source.autoPlay)
		.. "|"
		.. tostring(repeatTiming)

	return config,
		key,
		nil,
		GroupEmitterEdit.details(visible, source:lifeValue(), source.autoPlay, repeatTiming),
		source.controlled
end

function Grouping._queueGroupPreview(self: Contract.Binding, group: Contract.GroupOperation)
	local stage = group.scope.preview
	if not stage or group.frame or RunService:IsRunning() then
		return
	end

	if group.tick then
		pcall(task.cancel, group.tick)
		group.tick = nil
	end

	group.frame = RunService.Heartbeat:Once(function()
		group.frame = nil
		if not self.operation or self.operation.group ~= group or not group.scope.current() then
			return
		end

		local change = group.change
		if not change then
			return
		end

		local now = os.clock()
		local pulse = now >= (group.lastBurst or 0) + 0.15
		if pulse then
			group.lastBurst = now
		end

		local hasEither = false
		local minInterval = 0.15
		local stageOrder = 0
		stage.draw(function(source, copy)
			stageOrder += 1
			local seed = (stageOrder * 2654435761) % 4294967296
			local initial = group.initial[source]
			if not initial then
				local baseline = Helpers.favoriteSource(self, source)
				if groupUnavailable(baseline) or not baseline.config then
					return
				end

				initial = baseline.config
				group.initial[source] = initial
			end

			local config = GroupEmitterEdit.apply(initial, change.config, change.intent)
			if not config then
				return
			end

			local ids = if source == self.target then self.ids else self.identity.read(source, initial)
			local flags = self.mute.resolve(source, ids.stream, ids.bursts)
			local stream = config.stream
			local lifetime = change.extra and change.extra["@Lifetime"]

			if config.lifeEither then
				hasEither = true
				local lifeSlot = math.floor(now / 0.2)
				local sampledLife = Schedule.sampleValue({
					kind = "Either",
					a = config.lifeEither.a,
					b = config.lifeEither.b,
					pick = config.lifeEither.pick,
				}, seed, 0, 50, 3, false, lifeSlot)
				copy.Lifetime = NumberRange.new(sampledLife)
			else
				copy.Lifetime = if typeof(lifetime) == "NumberRange" then lifetime else source.Lifetime
			end

			local function sampleStreamRate(entry: Schema.Stream, base: number): number
				if entry.rate.kind ~= "Either" then
					return Model.firstValue(entry.rate)
				end

				hasEither = true
				local hold = math.max(entry.hold, 0.05)
				minInterval = math.min(minInterval, hold)

				local slot = math.floor(now / hold)
				return Schedule.sampleValue(entry.rate, seed, 0, base, 1, false, slot)
			end

			local rate = if stream and not flags.stream then sampleStreamRate(stream, 0) else 0

			if config.moreStreams then
				for i, extra in config.moreStreams do
					local extraId = if ids.more then ids.more[i] else nil
					if not (extraId and self.mute.get(source, extraId)) then
						rate += sampleStreamRate(extra, i * 10)
					end
				end
			end

			copy.Rate = rate
			copy.Enabled = rate > 0

			if change.intent.kind == "Burst" or change.intent.kind == "Life" then
				local index = change.intent.index or 1
				local burst = config.bursts[index]
				if burst and not flags.bursts[index] then
					if burst.count.kind == "Either" then
						hasEither = true
					end

					if pulse then
						local rawCount = if burst.count.kind == "Either"
							then Schedule.sampleValue(
								burst.count,
								seed,
								math.floor(now / 0.15),
								100 * index,
								2,
								true
							)
							else Model.firstValue(burst.count)
						local clamped = math.clamp(math.round(rawCount), 0, 12)

						if clamped > 0 then
							copy:Emit(clamped)
						end
					end
				end
			end
		end)

		if hasEither and self.operation and self.operation.group == group and group.scope.current() then
			group.tick = task.delay(math.max(0.05, minInterval), function()
				group.tick = nil
				if self.operation and self.operation.group == group and group.scope.current() then
					self:_queueGroupPreview(group)
				end
			end)
		end
	end)
end

local function configurationPlan(
	owner: Contract.Binding,
	source: Contract.Binding,
	prepared: Contract.PreparedConfiguration?,
	ids: Contract.Ids,
	allowed: (() -> boolean)?
): BatchEdit.Plan
	local emitter = assert(source.target, "Missing group emitter")
	local expected, parent = source.snapshot, emitter.Parent
	local write: (ParticleEmitter, string, any) -> () = source.options.write or Fields.writeField
	local fields: { BatchEdit.Field } = {}

	if prepared then
		for _, key in Helpers.keys do
			if expected[key] ~= prepared.desired[key] then
				table.insert(fields, {
					before = expected[key],
					after = prepared.desired[key],

					read = function()
						return Fields.readField(emitter, key)
					end,

					write = function(nextValue)
						write(emitter, key, nextValue)
					end,
				})
			end
		end
	end

	return {
		fields = fields,

		guard = function()
			return emitter.Parent == parent
				and emitter:IsDescendantOf(game)
				and not Temporary.is(emitter)
				and (not allowed or allowed())
		end,

		preflight = function()
			return Helpers.same(Helpers.snapshot(emitter), expected, true)
		end,

		verify = function()
			if prepared then
				Helpers.verifyConfiguration(emitter, prepared.desired)
			end
		end,

		committed = function()
			if #fields == 0 or not prepared then
				return
			end

			local config = prepared.config
			owner.identity.remember(emitter, config, ids)

			if prepared.desired["@Native"] and config.stream then
				owner.nativeStreams[emitter] = Model.streamCopy(config.stream)
			end

			Timings.remember(owner.modeTimings, emitter, ids, config)
		end,
	}
end

function Grouping._finishGroup(
	self: Contract.Binding,
	group: Contract.GroupOperation,
	cancel: boolean
): boolean
	self.operation = nil
	local scope, change = group.scope, group.change

	if group.frame then
		group.frame:Disconnect()
		group.frame = nil
	end

	if group.tick then
		pcall(task.cancel, group.tick)
		group.tick = nil
	end

	if scope.preview then
		scope.preview.close()
	end

	local changed = 0
	local ok, failure = pcall(function()
		if cancel or not change then
			return ""
		end

		assert(scope.current(), "The group changed before the edit.")
		local plans: { BatchEdit.Plan } = {}
		local adding = change.intent.kind == "AddBurst" or change.intent.kind == "AddStream"
		local skipped, skipReason = 0, nil :: string?

		for _, emitter in scope.members do
			if not scope.eligible(emitter) then
				if adding then
					skipped += 1
					skipReason = skipReason or "Emitter is unavailable."
				end

				continue
			end

			local source = Helpers.favoriteSource(self, emitter)
			local original = source.config
			if adding and (not original or groupUnavailable(source)) then
				skipped += 1
				skipReason = skipReason or "Emitter is read-only."
				continue
			end

			assert(
				original and not groupUnavailable(source),
				"An emitter changed authoring format during the edit."
			)

			local config, compileProblem, index =
				GroupEmitterEdit.apply(original, change.config, change.intent)
			if adding and not config then
				skipped += 1
				skipReason = skipReason or compileProblem
				continue
			end

			assert(config, compileProblem)

			if
				(change.intent.kind == "DeleteBurst" or change.intent.kind == "DeleteStream") and not index
			then
				continue
			end

			local ids = Helpers.cloneIds(source.ids)

			if change.intent.kind == "AddBurst" and index then
				table.insert(ids.bursts, math.min(index, #ids.bursts + 1), self.identity.fresh())
			elseif change.intent.kind == "DeleteBurst" and index and ids.bursts[index] then
				table.remove(ids.bursts, index)
			elseif change.intent.kind == "AddStream" and index then
				if index == 1 then
					ids.stream = ids.stream or self.identity.fresh()
				else
					local more = ids.more or {}
					table.insert(more, math.min(index - 1, #more + 1), self.identity.fresh())
					ids.more = more
				end
			elseif change.intent.kind == "DeleteStream" and index then
				if index == 1 then
					if ids.more and #ids.more > 0 then
						ids.stream = table.remove(ids.more, 1)
						if #ids.more == 0 then
							ids.more = nil
						end
					else
						ids.stream = nil
					end
				elseif ids.more and ids.more[index - 1] then
					table.remove(ids.more, index - 1)

					if #ids.more == 0 then
						ids.more = nil
					end
				end
			end

			ids.stream = if config.stream then (ids.stream or self.identity.fresh()) else nil

			if config.moreStreams and #config.moreStreams > 0 then
				local more: { string } = ids.more or {}
				for i = #more, #config.moreStreams + 1, -1 do
					more[i] = nil
				end

				for i = #more + 1, #config.moreStreams do
					more[i] = self.identity.fresh()
				end

				ids.more = more
			else
				ids.more = nil
			end

			for i = #ids.bursts, #config.bursts + 1, -1 do
				ids.bursts[i] = nil
			end

			for i = #ids.bursts + 1, #config.bursts do
				ids.bursts[i] = self.identity.fresh()
			end

			local extra = if change.extra then table.clone(change.extra) else nil

			if
				change.intent.kind == "DeleteStream"
				and change.intent.index == 1
				and source.snapshot[Timings.repeatMatchKey] ~= nil
			then
				local values: Contract.Values = extra or {}
				values[Timings.repeatMatchKey] = false
				extra = values
			end

			local stream = config.stream
			if
				change.intent.matchStarred
				and change.intent.kind == "Stream"
				and (change.intent.index == nil or change.intent.index == 1)
				and change.intent.field == "times"
				and stream
				and stream.mode ~= "Repeat"
			then
				local values: Contract.Values = extra or {}
				values[Timings.repeatMatchKey] = Vector2.new(stream.times, if stream.endless then 1 else 0)
				extra = values
			end

			local prepared, valid = Helpers.prepareConfiguration(source, config, extra)
			if adding and not valid then
				skipped += 1
				skipReason = skipReason or source.message
				continue
			end

			assert(
				valid,
				if source.message ~= "" then source.message else "Could not prepare emitter settings."
			)

			table.insert(
				plans,
				configurationPlan(self, source, prepared, ids, function()
					return scope.eligible(emitter)
				end)
			)
		end

		assert(
			not adding or #plans > 0,
			skipReason
				or (
					if change.intent.kind == "AddStream"
						then "No emitters can add a stream."
						else "No emitters can add a burst."
				)
		)

		local count, problem = BatchEdit.apply(plans, change.label, scope.current)
		changed = assert(count, problem)
		return if skipped > 0 then ("%d skipped (%s)"):format(skipped, skipReason or "Unavailable") else ""
	end)

	self.pendingIds, self.pendingNative = nil, nil
	if self.target and self.target:IsDescendantOf(game) then
		self:_read()
	end

	self.revision += 1

	if changed > 0 then
		self.commitRevision += 1
	end

	self.message = ErrorText.clean(failure)
	self:emit()
	scope.released()

	if self.options.committed and changed > 0 then
		self.options.committed(false)
	end

	return ok
end

return Grouping
