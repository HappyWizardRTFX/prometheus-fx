--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local ActionHistory = require(script.Parent.ActionHistory)
local BatchEdit = require(script.Parent.BatchEdit)
local RunService = game:GetService("RunService")
local History = game:GetService("ChangeHistoryService")
local Collection = game:GetService("CollectionService")
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Schedule = require(script.Parent.Parent.Runtime.Schedule)
local ScheduleText = require(script.Parent.Parent.Runtime.ScheduleText)
local Marker = require(script.Parent.IsolationMarker)
local Temporary = require(script.Parent.TemporaryPreview)
local Attributes = require(script.Parent.SpawnAttributes)
local Model = require(script.Parent.SpawnModel)
local TrackIds = require(script.Parent.SpawnTrackIds)
local SpawnMute = require(script.Parent.SpawnMute)
local SourceEnabled = require(script.Parent.SourceEnabled)
local Recovery = require(script.Parent.SpawnRecovery)
local Timings = require(script.Parent.SpawnModeTimings)
local GroupEmitterEdit = require(script.Parent.GroupEmitterEdit)
local Binding = {}
Binding.__index = Binding
type Ids = TrackIds.Ids
type Values = { [string]: any }
type Entry = { key: string, before: any, last: any, attempted: any, attempting: boolean }
export type GroupScope = {
	members: { ParticleEmitter },
	current: () -> boolean,
	eligible: (ParticleEmitter) -> boolean,
	started: () -> (),
	released: () -> (),
	preview: {
		draw: ((ParticleEmitter, ParticleEmitter) -> ()) -> (),
		close: () -> (),
	}?,
}
type GroupChange = { label: string, intent: GroupEmitterEdit.Intent, config: Schema.ConfigV2, extra: Values? }
type GroupOperation = {
	scope: GroupScope,
	change: GroupChange?,
	frame: RBXScriptConnection?,
	tick: thread?,
	lastBurst: number?,
	initial: { [ParticleEmitter]: Schema.ConfigV2 },
}
type Operation = {
	token: string,
	name: string,
	card: Model.Card?,
	journal: { Entry },
	entries: { [string]: Entry },
	closing: boolean,
	cancelled: boolean,
	group: GroupOperation?,
}
export type Options = {
	before: (() -> boolean)?,
	changed: (() -> ())?,
	committed: ((boolean) -> ())?,
	owner: number?,
	begin: ((string) -> string?)?,
	finish: ((string) -> ())?,
	write: ((ParticleEmitter, string, any) -> ())?,
	previewWritable: ((boolean?) -> (boolean, string?))?,
	group: (() -> GroupScope?)?,
	groupActive: (() -> boolean)?,
}
export type Binding = typeof(setmetatable(
	{} :: {
		target: ParticleEmitter?,
		config: Schema.ConfigV2?,
		legacy: Schema.Config?,
		issues: { Schema.Issue },
		controlled: boolean,
		readOnly: boolean,
		recovery: Recovery.Proposal?,
		lastValidSpawn: { [ParticleEmitter]: Schema.ConfigV2 },
		modeTimings: Timings.Cache,
		lifetime: Schema.Range,
		nativeRate: number,
		ids: Ids,
		pendingIds: Ids?,
		identity: typeof(TrackIds.new()),
		mute: typeof(SpawnMute.new()),
		nativeMute: { lease: SourceEnabled.Lease, id: string }?,
		batchNativeMutes: { [ParticleEmitter]: { lease: SourceEnabled.Lease, id: string } },
		memory: typeof(Model.memory()),
		rememberedIds: { [ParticleEmitter]: Ids },
		nativeStreams: { [ParticleEmitter]: Schema.Stream },
		idleEnabled: { [ParticleEmitter]: boolean },
		pendingNative: Schema.Stream?,
		selectedId: string?,
		expandedId: string?,
		-- Track cards are open unless collapsed; each card toggles on its own (E1).
		collapsed: { [string]: boolean },
		features: { lifeEitherBurst: boolean, lifeEitherStream: boolean },
		autoPlay: boolean,
		revision: number,
		commitRevision: number,
		epoch: number,
		closed: boolean,
		message: string,
		snapshot: Values,
		operation: Operation?,
		connections: { RBXScriptConnection },
		options: Options,
		applying: boolean,
		importDraft: {
			target: ParticleEmitter,
			revision: number,
			config: Schema.Config,
			warnings: string,
			count: any,
			delay: any,
			duration: any,
		}?,
	},
	Binding
))
local keys = table.clone(Schema.keys)
for _, key in
	{
		"EmitCount",
		"EmitDelay",
		"EmitDuration",
		"@Portable",
		"@TimedStream",
		"@Rate",
		"@Lifetime",
		"@LifeRange",
		"@RangeOrder",
		"@Enabled",
		"@SoloEnabled",
		"@AutoPlay",
		"@LegacyAutoPlay",
		Timings.repeatMatchKey,
	}
do
	table.insert(keys, key)
end
local function canonicalText(config: Schema.ConfigV2): string
	local c = Schema.copyV2(config)
	if c.stream and c.stream.rate.kind == "Between" then
		c.stream.rate.flip = nil
	end
	if c.moreStreams then
		for _, extra in c.moreStreams do
			if extra.rate.kind == "Between" then
				extra.rate.flip = nil
			end
		end
	end
	for _, burst in c.bursts do
		if burst.count.kind == "Between" then
			burst.count.flip = nil
		end
	end
	return ScheduleText.encode(c)
end
local function orderedConfig(e: ParticleEmitter, config: Schema.ConfigV2?): Schema.ConfigV2?
	local hint, stored = e:GetAttribute("PFXRangeOrder"), e:GetAttribute(Schema.scheduleKey)
	if config and type(hint) == "string" and type(stored) == "string" then
		local raw, problems = ScheduleText.parse(hint)
		if #problems == 0 then
			local ordered, issues = Schema.validateV2(raw)
			if ordered and #issues == 0 and canonicalText(ordered) == stored then
				if ordered.stream and ordered.stream.endless and config.stream then
					ordered.stream.times = config.stream.times
				end
				if ordered.moreStreams and config.moreStreams then
					for i, extra in ordered.moreStreams do
						local sourceExtra = config.moreStreams[i]
						if extra.endless and sourceExtra then
							extra.times = sourceExtra.times
						end
					end
				end
				return ordered
			end
		end
	end
	return config
end
local function readField(e: ParticleEmitter, key: string): any
	if key == "@RangeOrder" then
		return e:GetAttribute("PFXRangeOrder") or false
	end
	if key == "@LifeRange" then
		return e:GetAttribute("PFXLifeRange") or false
	end
	if key == "@TimedStream" then
		return e:HasTag(Schema.durationTag)
	end
	if key == "@Portable" then
		return e:HasTag(Schema.burstTag)
	end
	if key == "@Rate" then
		return e.Rate
	end
	if key == "@Lifetime" then
		return e.Lifetime
	end
	if key == "@Enabled" then
		return e.Enabled
	end
	if key == "@SoloEnabled" then
		-- Solo shows its own Enabled and keeps the authored value here.
		local record = Marker.read(e)
		return if record and record.owner == game:GetService("StudioService"):GetUserId()
			then record.enabled
			else nil
	end
	if key == "@LegacyAutoPlay" then
		return e:HasTag(Schema.legacyTag)
	end
	if key == "@AutoPlay" then
		return e:HasTag(Schema.tag)
	end
	return e:GetAttribute(key)
end
function Binding.writeField(e: ParticleEmitter, key: string, value: any)
	if key == "@RangeOrder" then
		e:SetAttribute("PFXRangeOrder", if value == false then nil else value)
	elseif key == "@LifeRange" then
		e:SetAttribute("PFXLifeRange", if value == false then nil else value)
	elseif key == "@Portable" or key == "@TimedStream" then
		local tag = if key == "@Portable" then Schema.burstTag else Schema.durationTag
		if value then
			e:AddTag(tag)
		else
			e:RemoveTag(tag)
		end
	elseif key == "@Rate" then
		e.Rate = value
	elseif key == "@Lifetime" then
		e.Lifetime = value
	elseif key == "@Enabled" then
		e.Enabled = value
	elseif key == "@SoloEnabled" then
		local record = Marker.read(e)
		if record and type(value) == "boolean" then
			Marker.set(
				e,
				Marker.encode(
					record.owner,
					value,
					record.name,
					record.expectedEnabled,
					if record.v == 4 then record.expectedName else nil,
					record.expectedNative
				)
			)
		end
	elseif key == "@LegacyAutoPlay" then
		if value then
			e:AddTag(Schema.legacyTag)
		else
			e:RemoveTag(Schema.legacyTag)
		end
	elseif key == "@AutoPlay" then
		if value then
			e:AddTag(Schema.tag)
		else
			e:RemoveTag(Schema.tag)
		end
	else
		e:SetAttribute(key, value)
	end
end
local function snapshot(e: ParticleEmitter): Values
	local values: Values = {}
	for _, key in keys do
		values[key] = readField(e, key)
	end
	values["@PreviewBaseline"] = SourceEnabled.baselineEnabled(e)
	return values
end
local function same(a: Values, b: Values, authoredEnabled: boolean?): boolean
	for _, key in keys do
		if (not authoredEnabled or (key ~= "@Enabled" and key ~= "@SoloEnabled")) and a[key] ~= b[key] then
			return false
		end
	end
	return not authoredEnabled or a["@PreviewBaseline"] == b["@PreviewBaseline"]
end
function Binding.new(options: Options?, cacheOwner: Binding?): Binding
	-- Weak-table metadata is erased at this dictionary boundary, as in RateLease.
	local rememberedIds: { [ParticleEmitter]: Ids } = setmetatable({}, { __mode = "k" }) :: any
	local nativeStreams: { [ParticleEmitter]: Schema.Stream } = setmetatable({}, { __mode = "k" }) :: any
	local idleEnabled: { [ParticleEmitter]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	return setmetatable({
		target = nil,
		config = nil,
		legacy = nil,
		issues = {},
		controlled = false,
		readOnly = false,
		recovery = nil,
		lastValidSpawn = setmetatable({}, { __mode = "k" }) :: any,
		modeTimings = setmetatable({}, { __mode = "k" }) :: any,
		lifetime = { min = 0, max = 0 },
		nativeRate = 0,
		ids = { bursts = {} },
		identity = if cacheOwner then cacheOwner.identity else TrackIds.new(),
		mute = SpawnMute.new(),
		nativeMute = nil,
		batchNativeMutes = {},
		memory = Model.memory(),
		rememberedIds = rememberedIds,
		nativeStreams = nativeStreams,
		idleEnabled = idleEnabled,
		features = Schema.features,
		autoPlay = false,
		revision = 0,
		commitRevision = 0,
		epoch = 0,
		closed = false,
		message = "",
		snapshot = {},
		operation = nil,
		connections = {},
		options = options or {},
		applying = false,
		collapsed = {},
		importDraft = nil,
	}, Binding)
end
function Binding.emit(self: Binding)
	if not self.closed and self.options.changed then
		self.options.changed()
	end
end
function Binding.groupLabel(self: Binding): string
	local parent = if self.target then self.target.Parent else nil
	if not parent then
		return "parent"
	end
	return if parent:IsA("BasePart") then "Part" else parent.ClassName
end
function Binding.clearNativeMute(self: Binding)
	local owned = self.nativeMute
	if owned then
		self.nativeMute = nil
		local emitter = owned.lease.emitter
		self.mute.set(emitter, owned.id, false)
		self.mute.project(emitter, nil, {})
		SourceEnabled.release(owned.lease)
	end
end

function Binding.releaseBatchNativeMute(self: Binding, emitter: ParticleEmitter): boolean
	local owned = self.batchNativeMutes[emitter]
	if not owned then
		return false
	end
	self.batchNativeMutes[emitter] = nil
	self.mute.set(emitter, owned.id, false)
	self.mute.project(emitter, nil, {})
	SourceEnabled.release(owned.lease)
	return true
end

function Binding._read(self: Binding)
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
		self.config = orderedConfig(e, self.config)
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
	self.snapshot = snapshot(e)
end

function Binding.refresh(self: Binding)
	if self.closed or self.applying or not self.target or (self.operation and self.operation.group) then
		return
	end
	local actual = snapshot(self.target)
	local dataChanged = not same(actual, self.snapshot, true)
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
function Binding.bind(self: Binding, target: Instance?): boolean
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
function Binding.begin(self: Binding, label: string): boolean
	if self.closed or not self.target then
		return false
	end
	self:refresh()
	if self.operation then
		return not self.operation.closing
	end
	local target, revision = self.target, self.revision
	if self.options.before and not self.options.before() then
		return false
	end
	-- Settling another editor can yield or invoke another author's callbacks.
	self:refresh()
	if self.closed or not self.target or self.target ~= target or self.revision ~= revision then
		self.message = "Spawn target changed while finishing another edit; start the gesture again."
		self:emit()
		return false
	end
	local group = if self.options.group then self.options.group() else nil
	if group and (#group.members == 0 or not group.current()) then
		return false
	end
	local token: string? = nil
	local name = "PrometheusFX.Spawn." .. game:GetService("HttpService"):GenerateGUID(false)
	local ok, message = pcall(function()
		token = if group
			then name
			elseif self.options.begin then self.options.begin(label)
			else History:TryBeginRecording(name, "PFX: " .. label)
	end)
	if not ok or not token then
		self.message = "Could not begin spawn history: " .. ErrorText.clean(message)
		self:emit()
		return false
	end
	self.operation = {
		token = token,
		name = name,
		card = if self.config then Model.card(self.config) else nil,
		journal = {},
		entries = {},
		closing = false,
		cancelled = false,
		group = if group then { scope = group, initial = {} } else nil,
	}
	if group then
		group.started()
	elseif self.config then
		self.identity.remember(self.target :: ParticleEmitter, self.config, self.ids)
		self.identity.begin(
			self.target :: ParticleEmitter,
			name,
			self.config,
			self.ids,
			self.mute.ownedHolder(self.target :: ParticleEmitter)
		)
	end
	return true
end
function Binding.finish(self: Binding, cancel: boolean?): boolean
	local op = self.operation
	if not op then
		return true
	end
	op.closing = true
	op.cancelled = op.cancelled or cancel == true
	if op.group then
		return self:_finishGroup(op.group, op.cancelled)
	end
	local e = self.target
	local write: (ParticleEmitter, string, any) -> () = self.options.write or Binding.writeField
	self.applying = true
	local restored, restoreProblem = pcall(function()
		if op.cancelled and e then
			for i = #op.journal, 1, -1 do
				local entry = op.journal[i]
				local actual = readField(e, entry.key)
				if actual == entry.last or (entry.attempting and actual == entry.attempted) then
					if actual ~= entry.before then
						write(e, entry.key, entry.before)
					end
					assert(readField(e, entry.key) == entry.before, "Spawn rollback readback differs.")
				end
			end
		end
	end)
	-- Close native history even if a selective rollback write failed.
	local ok, message = pcall(function()
		if self.options.finish then
			self.options.finish(op.token)
		else
			ActionHistory.finishRecording(op.token, Enum.FinishRecordingOperation.Commit)
		end
	end)
	self.applying = false
	if not ok then
		self.message = "Finishing spawn history: " .. ErrorText.clean(message)
		self:emit()
		return false
	end
	self.operation = nil
	if op.cancelled then
		self.pendingIds, self.pendingNative = nil, nil
	end
	if #op.journal > 0 then
		self.revision += 1
	end
	if #op.journal > 0 and not op.cancelled then
		self.commitRevision += 1
	end
	local ownedMute = if e then self.mute.ownedHolder(e) else nil
	self:_read()
	if e and self.config then
		self.identity.remember(e, self.config, self.ids)
		self.identity.finish(e, op.name, self.config, self.ids, op.cancelled, ownedMute)
	end
	if #op.journal > 0 and not op.cancelled and self.options.committed then
		local card = if self.config then Model.card(self.config) else nil
		self.options.committed(card ~= op.card)
	end
	if not restored then
		self.message = "Restoring spawn settings: " .. ErrorText.clean(restoreProblem)
	end
	self:emit()
	return restored
end
local function verifyConfiguration(e: ParticleEmitter, desired: Values)
	local expected: Schema.ConfigV2? = desired["@Config"]
	if expected then
		if desired["@Native"] then
			local stream = assert(expected.stream, "Native stream is missing")
			assert(
				e.Rate == Model.firstValue(stream.rate)
					and not Schema.hasV2(e)
					and e:GetAttribute("RTFXSpawn") == nil,
				"Native configuration readback differs"
			)
		else
			local written = orderedConfig(e, (Schema.readV2(e)))
			assert(Attributes.sameV2(expected, written), "Spawn configuration readback is not equivalent")
		end
	end
end
function Binding._apply(self: Binding, desired: Values, label: string): boolean
	self:refresh()
	local e = self.target
	if self.closed or not e or not e:IsDescendantOf(game) then
		self.message = "Select an emitter."
		return false
	end
	if same(desired, self.snapshot) then
		return true
	end
	local expectedFields = self.snapshot
	local gesture = self.operation ~= nil
	local revision = self.revision
	if not self:begin(label) then
		return false
	end
	if e ~= self.target or revision ~= self.revision then
		self:finish(true)
		self.message = "Spawn edit was not applied because the target changed."
		self:emit()
		return false
	end
	local op = assert(self.operation, "Spawn history is unavailable.")
	if op.closing then
		return false
	end
	self.applying = true
	local write: (ParticleEmitter, string, any) -> () = self.options.write or Binding.writeField
	local ok, message = pcall(function()
		for _, key in keys do
			local before, value = readField(e, key), desired[key]
			local expected = expectedFields[key]
			if value == expected or before == value then
				continue
			end
			assert(before == expected, "Spawn field changed before editing: " .. key)
			local entry: Entry? = op.entries[key]
			if not entry then
				local fresh: Entry =
					{ key = key, before = before, last = before, attempted = nil, attempting = false }
				op.entries[key] = fresh
				table.insert(op.journal, fresh)
				entry = fresh
			end
			local owned = assert(entry, "Spawn field ownership is unavailable.")
			owned.attempted = value
			owned.attempting = true
			write(e, key, value)
			assert(readField(e, key) == value, "Spawn write readback differs: " .. key)
			owned.last, owned.attempted = value, nil
			owned.attempting = false
		end
		verifyConfiguration(e, desired)
	end)
	self.applying = false
	if not ok then
		local restored = self:finish(true)
		self.message = if restored
			then "Spawn edit failed; owned values were restored: " .. ErrorText.clean(message)
			else "Spawn edit failed; recovery is still pending: " .. self.message
		self:emit()
		return false
	end
	self:_read()
	self.revision += 1
	if not gesture and not self:finish(false) then
		return false
	end
	self:emit()
	return true
end
local function notices(issues: { Schema.Issue }): string
	local text: { string } = {}
	for _, entry in issues do
		table.insert(text, entry.message)
	end
	return table.concat(text, " ")
end
local function cloneIds(ids: Ids): Ids
	return {
		stream = ids.stream,
		bursts = table.clone(ids.bursts),
		more = if ids.more then table.clone(ids.more) else nil,
	}
end
local function authored(self: Binding, e: ParticleEmitter): boolean
	local marker = Marker.read(e)
	if marker then
		assert(
			marker.owner == (self.options.owner or game:GetService("StudioService"):GetUserId()),
			"Solo belongs to another Studio user; Restore first."
		)
		return (Marker.original(e, marker))
	end
	return e.Enabled
end
type PreparedConfiguration = {
	config: Schema.ConfigV2,
	desired: Values,
	warnings: string,
	converted: boolean,
	issues: { Schema.Issue },
}

local function prepareConfiguration(
	self: Binding,
	requested: Schema.ConfigV2,
	extra: Values?,
	force: boolean?
): (PreparedConfiguration?, boolean)
	self:refresh()
	local e = self.target
	if not e or self.readOnly or not self.config then
		self.message = if self.issues[1] then self.issues[1].message else "Select an emitter."
		self:emit()
		return nil, false
	end
	local config, issues = Schema.validateV2(requested)
	if not config then
		return nil, false
	end
	local additional: Values = extra or {}
	local lifeChanged = (additional["@Lifetime"] ~= nil and additional["@Lifetime"] ~= e.Lifetime)
		or (additional["@LifeRange"] ~= nil and additional["@LifeRange"] ~= self.snapshot["@LifeRange"])
	local tagChanged = additional["@AutoPlay"] ~= nil and additional["@AutoPlay"] ~= self.autoPlay
	if
		not force
		and not self.recovery
		and not lifeChanged
		and not tagChanged
		and #self.issues == 0
		and (additional[Timings.repeatMatchKey] == nil or additional[Timings.repeatMatchKey] == self.snapshot[Timings.repeatMatchKey])
		and Attributes.sameV2(config, self.config)
	then
		return nil, true
	end
	local warnings = if self.legacy then notices(self.issues) else ""
	local converted = self.legacy ~= nil
	if
		config.stream
		and config.lifeEither
		and not self.config.stream
		and not self.features.lifeEitherStream
	then
		local life = config.lifeEither
		additional["@Lifetime"] = NumberRange.new(math.min(life.a, life.b), math.max(life.a, life.b))
		config.lifeEither = nil
		warnings ..= " Particle life Either works only without a stream; it is now Between."
	end
	local desired = table.clone(self.snapshot)
	for key, value in additional do
		desired[key] = if key == Timings.repeatMatchKey and value == false then nil else value
	end
	local native = Model.isNative(config)
	local burst = config.bursts[1]
	local wasPortable = e:HasTag(Schema.burstTag)
	local wasTimed = e:HasTag(Schema.durationTag)
	local available = (
		wasPortable or (e:GetAttribute("EmitCount") == nil and e:GetAttribute("EmitDelay") == nil)
	) and (wasTimed or e:GetAttribute("EmitDuration") == nil)
	local stream = config.stream
	if not stream or stream.mode == "Repeat" then
		desired[Timings.repeatMatchKey] = nil
	end
	local timed = available
		and stream ~= nil
		and config.moreStreams == nil
		and stream.mode == "Once"
		and stream.start == 0
		and stream.rate.kind == "Fixed"
		and #config.bursts == 0
		and not config.lifeEither
		and config.onFinish == "Complete"
	local portable = available
		and not stream
		and #config.bursts == 1
		and burst.mode == "Once"
		and burst.count.kind == "Fixed"
		and not config.lifeEither
		and config.onFinish == "Complete"
	desired["@TimedStream"] = timed
	if timed and stream then
		desired.EmitDuration = stream.forTime
	elseif wasTimed then
		desired.EmitDuration = nil
	end
	desired["@Portable"] = portable
	if portable and burst.count.kind == "Fixed" then
		desired.EmitCount = burst.count.a
		desired.EmitDelay = if burst.start > 0 then burst.start else nil
	elseif wasPortable then
		desired.EmitCount, desired.EmitDelay = nil, nil
	end
	local visible = Timings.visible(config)
	for _, key in Schema.keys do
		desired[key] = nil
	end
	desired["@RangeOrder"] = false
	if not (native or portable or timed) then
		local authoredText, runtimeText = ScheduleText.encode(visible), canonicalText(visible)
		desired[Schema.scheduleKey] = runtimeText
		if visible.stream and visible.stream.mode == "Repeat" and visible.stream.endless then
			desired.PFXStreamTimes = visible.stream.times
		end
		if visible.moreStreams then
			for i, moreStream in visible.moreStreams do
				if moreStream.mode == "Repeat" and moreStream.endless then
					desired["PFXStream" .. (i + 1) .. "Times"] = moreStream.times
				end
			end
		end
		desired["@RangeOrder"] = if authoredText ~= runtimeText then authoredText else false
	end
	desired["@Config"], desired["@Native"] = visible, native
	if native then
		desired["@Rate"] = Model.firstValue(assert(stream, "Native stream is unavailable").rate)
		desired["@AutoPlay"], desired["@LegacyAutoPlay"] = false, false
	else
		desired["@Rate"] = if timed and stream then Model.firstValue(stream.rate) else 0
		desired["@LegacyAutoPlay"] = false
		-- Portable Burst Once has no runtime autoplay preference. When it
		-- becomes scheduled, take the same default as a new schedule.
		local leavingPortable = wasPortable
			and not portable
			and not self.autoPlay
			and additional["@AutoPlay"] == nil
		if not self.controlled or leavingPortable then
			local ok, enabled = pcall(authored, self, e)
			if not ok then
				self.message = ErrorText.clean(enabled)
				self:emit()
				return nil, false
			end
			desired["@AutoPlay"] = not portable and available and enabled and e:IsDescendantOf(workspace)
			-- The plugin, not the user, left automatic playback off here. Keep
			-- the authored Enabled so that a timed stream can return it.
			local idle: boolean? = if enabled and not desired["@AutoPlay"] then true else nil
			self.idleEnabled[e] = idle :: any
		else
			desired["@AutoPlay"] = self.autoPlay
		end
		if additional["@AutoPlay"] ~= nil then
			desired["@AutoPlay"] = additional["@AutoPlay"]
			self.idleEnabled[e] = nil :: any
		end
	end
	-- A finite native Rate must be idle between plays, including after a client lease ends.
	-- Ordinary edits must not turn a disabled source on. After a timed
	-- stream, only its authored in-game autoplay requests native emission.
	if not Marker.read(e) then
		if timed then
			desired["@Enabled"] = false
		elseif wasTimed then
			desired["@Enabled"] = self.autoPlay or self.idleEnabled[e] == true
		elseif additional["@AutoPlay"] == true and desired["@Rate"] == 0 then
			desired["@Enabled"] = true
		end
	elseif desired["@SoloEnabled"] ~= nil then
		-- Turning Solo off must return the Enabled of the current track setup.
		if timed then
			desired["@SoloEnabled"] = false
		elseif wasTimed then
			desired["@SoloEnabled"] = self.autoPlay or self.idleEnabled[e] == true
		end
	end
	return { config = config, desired = desired, warnings = warnings, converted = converted, issues = issues },
		true
end

function Binding._configure(
	self: Binding,
	requested: Schema.ConfigV2,
	label: string,
	extra: Values?,
	wanted: Ids?,
	force: boolean?,
	intent: GroupEmitterEdit.Intent?
): boolean
	local operation = self.operation
	if (operation and operation.group) or self:groupEditing() then
		if not intent then
			self.message = "Select one emitter"
			self:emit()
			return false
		end
		local config = Schema.validateV2(requested)
		if not config or not self:begin(label) then
			return false
		end
		local current = assert(self.operation, "Missing group operation")
		local group = assert(current.group, "Missing group Emitter edit")
		group.change = { label = label, intent = intent, config = config, extra = extra }
		self.config = config
		if wanted then
			self.ids = cloneIds(wanted)
		end
		if extra then
			local lifetime = extra["@Lifetime"]
			if typeof(lifetime) == "NumberRange" then
				self.lifetime = { min = lifetime.Min, max = lifetime.Max }
			end
			if type(extra["@AutoPlay"]) == "boolean" then
				self.autoPlay = extra["@AutoPlay"]
			end
		end
		self.revision += 1
		self:emit()
		if operation then
			self:_queueGroupPreview(group)
			return true
		end
		return self:finish(false)
	end
	local prepared, ok = prepareConfiguration(self, requested, extra, force)
	if not prepared then
		return ok
	end
	if self.nativeMute and not prepared.desired["@Native"] then
		self:clearNativeMute()
		prepared, ok = prepareConfiguration(self, requested, extra, force)
		if not prepared then
			return ok
		end
	end
	local e, config = assert(self.target, "Prepared spawn target disappeared."), prepared.config
	local native = prepared.desired["@Native"]
	self.pendingIds = if wanted then cloneIds(wanted) else cloneIds(self.ids)
	self.pendingNative = if native and config.stream then Model.streamCopy(config.stream) else nil
	local result = self:_apply(prepared.desired, label)
	if result then
		if self.pendingIds or self.pendingNative then
			self:_read()
		end
		Timings.remember(self.modeTimings, e, self.ids, config)
		self.config = config
		self.message = (
			if prepared.converted then "Converted older spawn settings. Undo restores the original. " else ""
		)
			.. prepared.warnings
			.. notices(prepared.issues)
		self:emit()
	else
		self.pendingIds, self.pendingNative = nil, nil
	end
	return result
end
function Binding.trackId(self: Binding, track: string | number): string?
	if track == "stream" then
		return self.ids.stream
	end
	local n = Model.streamNumber(track)
	if n then
		return if self.ids.more then self.ids.more[n - 1] else nil
	end
	return if type(track) == "number" then self.ids.bursts[track] else nil
end
function Binding.selectTrack(self: Binding, track: string | number, expand: boolean?)
	self.selectedId = self:trackId(track)
	if expand then
		self.expandedId = self.selectedId
		if self.selectedId then
			self.collapsed[self.selectedId] = nil
		end
	end
	self:emit()
end
function Binding.isMuted(self: Binding, track: string | number): boolean
	local id = self:trackId(track)
	return self.target ~= nil and id ~= nil and self.mute.get(self.target, id)
end
function Binding.canMuteNative(self: Binding): boolean
	local source = self.target
	local parent = source and source.Parent
	return source ~= nil
		and parent ~= nil
		and (Schema.isPartContainer(parent) or parent:IsA("Attachment"))
		and source:IsDescendantOf(workspace)
		and not game:GetService("RunService"):IsRunning()
end
function Binding.muteTrack(self: Binding, track: string | number): boolean
	self:refresh()
	local e, id, epoch = self.target, self:trackId(track), self.epoch
	if not e or not id or self.readOnly or not e:IsDescendantOf(workspace) then
		return false
	end
	local function reject(reason: string?): boolean
		self.message = reason or "Could not change preview mute."
		self:emit()
		return false
	end
	if History:IsRecordingInProgress() then
		return reject("Finish the current Studio edit before changing preview mutes.")
	end
	local on = not self.mute.get(e, id)
	local native = track == "stream" and not self.controlled
	if on then
		local guard = self.options.previewWritable
		if guard then
			local allowed, reason = guard(true)
			if not allowed then
				return reject(reason)
			end
		end
		self:refresh()
		if
			self.target ~= e
			or self.epoch ~= epoch
			or self:trackId(track) ~= id
			or self.readOnly
			or (track == "stream" and not self.controlled) ~= native
			or self.mute.get(e, id)
			or not e:IsDescendantOf(workspace)
		then
			return reject("The preview target changed. Try again.")
		end
		local allowed, reason = self.mute.canMark(e)
		if not allowed then
			return reject(reason)
		end
	end
	if native and not on then
		if not self:releaseBatchNativeMute(e) then
			self:clearNativeMute()
		end
		self.mute.set(e, id, false)
		self.mute.project(e, self.ids.stream, self.ids.bursts, nil, nil, self.ids.more)
	else
		if native then
			if not self:canMuteNative() then
				return false
			end
			local ok, lease = pcall(SourceEnabled.new, e, function()
				if self.nativeMute and self.nativeMute.lease.emitter == e then
					self:clearNativeMute()
					self:emit()
				end
			end)
			if not ok then
				return reject(tostring(lease))
			end
			self.nativeMute = { lease = lease, id = id }
		end
		self.mute.set(e, id, on)
		local projected, problem =
			self.mute.project(e, self.ids.stream, self.ids.bursts, nil, nil, self.ids.more)
		if not projected then
			self.mute.set(e, id, not on)
			if native then
				self:clearNativeMute()
			end
			return reject(problem)
		end
	end
	self.message = ""
	self.commitRevision += 1
	self:emit()
	return true
end
function Binding.mutedCount(self: Binding): number
	local count = 0
	if self.ids.stream and self:isMuted("stream") then
		count += 1
	end
	local moreIds: { string } = self.ids.more or {}
	for i in moreIds do
		if self:isMuted("stream" .. (i + 1)) then
			count += 1
		end
	end
	for i in self.ids.bursts do
		if self:isMuted(i) then
			count += 1
		end
	end
	return count
end
function Binding.previewConfig(self: Binding, emitter: ParticleEmitter?): Schema.PlaybackConfig?
	local e = emitter or self.target
	if not e then
		return nil
	end
	local config, _, legacy = Schema.readV2(e)
	if not config then
		return nil
	end
	local ids = if e == self.target then self.ids else self.identity.read(e, config)
	local flags = self.mute.resolve(e, ids.stream, ids.bursts)
	if legacy then
		local copy = Schema.copy(legacy)
		if flags.stream then
			copy.rate = { min = 0, max = 0 }
		end
		local index = 0
		for _, burst in copy.bursts do
			if burst.time < copy.duration.max then
				index += 1
				if flags.bursts[index] then
					burst.count = { min = 0, max = 0 }
				end
			end
		end
		return copy
	end
	local filtered = Model.withoutMuted(config, flags)
	if filtered.moreStreams and ids.more then
		local kept: { Schema.Stream } = {}
		for i, extra in filtered.moreStreams do
			local id = ids.more[i]
			if not (id and self.mute.get(e, id)) then
				table.insert(kept, extra)
			end
		end
		filtered.moreStreams = if #kept > 0 then kept else nil
	end
	if not filtered.stream and filtered.moreStreams then
		-- Stream 1 muted: the next unmuted stream anchors the schedule.
		filtered.stream = table.remove(filtered.moreStreams, 1)
		if #filtered.moreStreams == 0 then
			filtered.moreStreams = nil
		end
	end
	return filtered
end
local function trackIntent(track: string | number, field: string?): GroupEmitterEdit.Intent?
	local streamIndex = Model.streamNumber(track)
	if streamIndex then
		return { kind = "Stream", index = if streamIndex > 1 then streamIndex else nil, field = field }
	end
	if type(track) == "number" then
		return { kind = "Burst", index = track, field = field }
	end
	return nil
end
function Binding.setValue(self: Binding, track: string | number, field: string, value: Schema.Value): boolean
	self:refresh()
	if not self.config then
		return false
	end
	local c = Schema.copyV2(self.config)
	if Model.isStream(track) then
		local stream = Model.streamAt(c, track)
		if field ~= "rate" or not stream then
			return false
		end
		stream.rate = value
	else
		local burst = c.bursts[track :: number]
		if field ~= "count" or not burst then
			return false
		end
		burst.count = value
	end
	return self:_configure(c, "Edit " .. field, nil, nil, nil, trackIntent(track, field))
end
function Binding.setTiming(self: Binding, track: string | number, field: string, value: number): boolean
	self:refresh()
	if
		not self.config
		or not ({
			start = true,
			forTime = true,
			on = true,
			pause = true,
			times = true,
			every = true,
			hold = true,
		} :: {
			[string]: boolean,
		})[field]
	then
		return false
	end
	if field == "hold" then
		if not Model.isStream(track) or not (value > -math.huge and value < math.huge) then
			return false
		end
		value = math.clamp(math.round(value * 100) / 100, 0.05, 5)
	end
	local c = Schema.copyV2(self.config)
	local target: any = if Model.isStream(track)
		then Model.streamAt(c, track)
		elseif type(track) == "number" then c.bursts[track]
		else nil
	if not target then
		return false
	end
	target[field] = value
	if Model.isStream(track) and field == "times" then
		target.endless = nil
	end
	return self:_configure(
		c,
		if field == "hold" then "Edit New pick every" else "Edit " .. field,
		nil,
		nil,
		nil,
		trackIntent(track, field)
	)
end
function Binding.setStreamEndless(self: Binding, on: boolean, track: string?): boolean
	self:refresh()
	local config = self.config
	local which = track or "stream"
	local current = Model.streamAt(config, which)
	if self.readOnly or not config or not current or current.mode ~= "Repeat" then
		return false
	end
	local nextConfig = Schema.copyV2(config)
	local stream = assert(Model.streamAt(nextConfig, which), "Repeat requires a Stream track")
	stream.endless = if on then true else nil
	return self:_configure(
		nextConfig,
		if on then "Repeat forever" else "Repeat forever off",
		nil,
		nil,
		nil,
		trackIntent(which, "endless")
	)
end
function Binding.setMode(self: Binding, track: string | number, mode: string): boolean
	self:refresh()
	if not self.config or (mode ~= "Forever" and mode ~= "Once" and mode ~= "Repeat") then
		return false
	end
	local c = Schema.copyV2(self.config)
	if Model.isStream(track) then
		local stream = Model.streamAt(c, track)
		if not stream then
			return false
		end
		stream.mode = mode :: any
	else
		local burst = c.bursts[track :: number]
		if not burst then
			return false
		end
		burst.mode = mode :: any
	end
	return self:_configure(c, "Change track mode", nil, nil, nil, trackIntent(track, "mode"))
end
function Binding.addStream(self: Binding): boolean
	self:refresh()
	if not self.target or not self.config or self.readOnly then
		return false
	end
	if self.config.stream then
		-- P499: with Stream 1 present, add Stream 2..8 beside it.
		if Model.streamCount(self.config) >= Schema.maxStreams then
			if self:groupEditing() then
				return self:_configure(
					self.config,
					"Add stream",
					nil,
					nil,
					nil,
					{ kind = "AddStream", index = Schema.maxStreams + 1 }
				)
			end
			self.message = "Eight streams maximum."
			self:emit()
			return false
		end
		local c = Schema.copyV2(self.config)
		local more = c.moreStreams or {}
		table.insert(more, Model.newStream({ kind = "Fixed" :: "Fixed", a = 10 }))
		c.moreStreams = more
		local ids = cloneIds(self.ids)
		ids.more = ids.more or {}
		table.insert(assert(ids.more, "Missing stream ids"), self.identity.fresh())
		local added =
			self:_configure(c, "Add stream", nil, ids, nil, { kind = "AddStream", index = #more + 1 })
		if added then
			self:selectTrack("stream" .. (#more + 1), true)
		end
		return added
	end
	local saved = self.memory.get(self.target)
	local rate = if saved.stream
		then saved.stream.rate
		else { kind = "Fixed" :: "Fixed", a = if self.nativeRate > 0 then self.nativeRate else 10 }
	local c = Schema.copyV2(self.config)
	c.stream = Model.newStream(rate)
	local ids = cloneIds(self.ids)
	ids.stream = self.identity.fresh()
	local result = self:_configure(c, "Add stream", nil, ids, nil, { kind = "Stream" })
	if result then
		self:selectTrack("stream", true)
	end
	return result
end
function Binding.deleteStream(self: Binding, track: string?): boolean
	self:refresh()
	local n = Model.streamNumber(track or "stream")
	if n and n >= 2 then
		local config = self.config
		if self.readOnly or not config or not config.moreStreams or not config.moreStreams[n - 1] then
			return false
		end
		local c = Schema.copyV2(config)
		local more = assert(c.moreStreams, "Missing extra streams")
		table.remove(more, n - 1)
		c.moreStreams = if #more > 0 then more else nil
		local ids = cloneIds(self.ids)
		if ids.more then
			table.remove(ids.more, n - 1)
			if #ids.more == 0 then
				ids.more = nil
			end
		end
		return self:_configure(c, "Delete stream", nil, ids, nil, { kind = "DeleteStream", index = n })
	end
	local e = self.target
	if not e or not self.config or not self.config.stream or self.readOnly then
		return false
	end
	local saved = self.memory.get(e)
	local memory: Model.Memory = {
		stream = Model.streamCopy(self.config.stream),
		moreStreams = saved.moreStreams,
		bursts = saved.bursts,
	}
	local oldIds = cloneIds(self.ids)
	local c = Schema.copyV2(self.config)
	c.stream = nil
	local ids = cloneIds(self.ids)
	ids.stream = nil
	if c.moreStreams and #c.moreStreams > 0 then
		-- Stream 2 becomes Stream 1 and keeps its identity.
		c.stream = table.remove(c.moreStreams, 1)
		ids.stream = if ids.more then table.remove(ids.more, 1) else self.identity.fresh()
		if #c.moreStreams == 0 then
			c.moreStreams = nil
		end
		if ids.more and #ids.more == 0 then
			ids.more = nil
		end
	end
	local extra: Values? = if self.snapshot[Timings.repeatMatchKey] ~= nil
		then { [Timings.repeatMatchKey] = false }
		else nil
	local result = self:_configure(c, "Delete stream", extra, ids, nil, { kind = "DeleteStream", index = 1 })
	if result then
		self.memory.set(e, memory)
		self.rememberedIds[e] = oldIds
	end
	return result
end
function Binding.addBurst(self: Binding): boolean
	self:refresh()
	if not self.config or self.readOnly then
		return false
	end
	if #self.config.bursts >= 8 then
		if self:groupEditing() then
			return self:_configure(self.config, "Add burst", nil, nil, nil, { kind = "AddBurst", index = 9 })
		end
		self.message = "Eight bursts maximum."
		self:emit()
		return false
	end
	local c = Schema.copyV2(self.config)
	table.insert(c.bursts, Model.newBurst())
	local ids = cloneIds(self.ids)
	table.insert(ids.bursts, self.identity.fresh())
	local result = self:_configure(c, "Add burst", nil, ids, nil, { kind = "AddBurst", index = #c.bursts })
	if result then
		self:selectTrack(#c.bursts, true)
	end
	return result
end
function Binding.deleteBurst(self: Binding, index: number): boolean
	self:refresh()
	if not self.config or self.readOnly or index % 1 ~= 0 or not self.config.bursts[index] then
		return false
	end
	local c = Schema.copyV2(self.config)
	table.remove(c.bursts, index)
	local ids = cloneIds(self.ids)
	table.remove(ids.bursts, index)
	return self:_configure(c, "Delete burst", nil, ids, nil, { kind = "DeleteBurst", index = index })
end
local function cardConfig(
	self: Binding,
	e: ParticleEmitter,
	card: Model.Card
): (Schema.ConfigV2, Ids, () -> ())
	local prior = assert(self.config, "Spawn mode requires a current configuration.")
	local saved = self.memory.get(e)
	local c, memory = Model.chooseCard(prior, card, saved, self.nativeRate)
	local ids, remembered = cloneIds(self.ids), self.rememberedIds[e]
	local nextRemembered = if remembered then cloneIds(remembered) else { bursts = {} } :: Ids
	if prior.stream and not c.stream then
		nextRemembered.stream = self.ids.stream
		nextRemembered.more = if self.ids.more then table.clone(self.ids.more) else nil
		ids.stream = nil
		ids.more = nil
	end
	if not prior.stream and c.stream then
		ids.stream = if remembered and saved.stream then remembered.stream else self.identity.fresh()
		if c.moreStreams and #c.moreStreams > 0 then
			local more: { string } = if remembered
					and saved.moreStreams
					and remembered.more
				then table.clone(remembered.more)
				else {}
			for i = 1, #c.moreStreams do
				if not more[i] then
					more[i] = self.identity.fresh()
				end
			end
			for i = #more, #c.moreStreams + 1, -1 do
				more[i] = nil
			end
			ids.more = more
		else
			ids.more = nil
		end
	elseif not c.moreStreams or #c.moreStreams == 0 then
		ids.more = nil
	end
	if #prior.bursts > 0 and #c.bursts == 0 then
		nextRemembered.bursts = table.clone(self.ids.bursts)
		ids.bursts = {}
	end
	if #prior.bursts == 0 and #c.bursts > 0 then
		ids.bursts = if remembered and saved.bursts then table.clone(remembered.bursts) else {}
		for i in c.bursts do
			if not ids.bursts[i] then
				ids.bursts[i] = self.identity.fresh()
			end
		end
	end
	return c, ids, function()
		self.memory.set(e, memory)
		self.rememberedIds[e] = nextRemembered
	end
end

function Binding.chooseCard(self: Binding, card: Model.Card): boolean
	self:refresh()
	local e = self.target
	if not e or not self.config or self.readOnly then
		return false
	end
	if Model.card(self.config) == card then
		if self.options.group and self.options.group() and not self.recovery then
			return self:_configure(self.config, "Choose " .. card, nil, nil, nil, { kind = "Card" })
		end
		return if self.recovery
			then self:_configure(self.config, "Repair spawn settings", nil, nil, true)
			else true
	end
	local c, ids, remember = cardConfig(self, e, card)
	local result = self:_configure(c, "Choose " .. card, nil, ids, nil, { kind = "Card" })
	if result then
		remember()
	end
	return result
end
local function whenDone(self: Binding, mode: string): Schema.ConfigV2
	local current = assert(self.config, "When done requires a current configuration.")
	local c = Schema.copyV2(current)
	c.onFinish = mode :: any
	if mode == "Complete" then
		c.vanishAt = nil
	elseif c.vanishAt == nil then
		c.vanishAt = Model.effectLength(c, self.lifetime).defaultVanishAt
	end
	return c
end

function Binding.setWhenDone(self: Binding, mode: string): boolean
	self:refresh()
	if not self.config or (mode ~= "Complete" and mode ~= "Kill") then
		return false
	end
	return self:_configure(whenDone(self, mode), "Change when done", nil, nil, nil, { kind = "WhenDone" })
end

-- A detached snapshot reads the same authoring rules without rebinding any UI.
local function favoriteSource(owner: Binding, emitter: ParticleEmitter): Binding
	local source = Binding.new({ owner = owner.options.owner, write = owner.options.write }, owner)
	source.target = emitter
	source.modeTimings = owner.modeTimings
	source.lastValidSpawn = owner.lastValidSpawn
	source.memory = owner.memory
	source.rememberedIds = owner.rememberedIds
	source.nativeStreams = owner.nativeStreams
	source.idleEnabled = owner.idleEnabled
	source:_read()
	return source
end
local function groupUnavailable(source: Binding): string?
	if source.legacy or source:importHint() then
		return "legacy import"
	end
	if not source.config or source.readOnly or source.recovery then
		return "unsupported data"
	end
	return nil
end

function Binding.muteAllInPreview(
	self: Binding,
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
	type Plan =
		{ source: Binding, emitter: ParticleEmitter, previous: { [string]: boolean }, native: string? }
	local plans: { Plan } = {}
	local on = false
	for _, emitter in targets do
		if not emitter:IsDescendantOf(workspace) or Temporary.is(emitter) then
			return false, "Select a working emitter in Workspace."
		end
		local source = favoriteSource(self, emitter)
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

function Binding.groupInfo(
	self: Binding,
	emitter: ParticleEmitter
): (Schema.ConfigV2?, string?, string?, { [string]: string }?, boolean?)
	local source = favoriteSource(self, emitter)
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

function Binding._queueGroupPreview(self: Binding, group: GroupOperation)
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
				local baseline = favoriteSource(self, source)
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
	owner: Binding,
	source: Binding,
	prepared: PreparedConfiguration?,
	ids: Ids,
	allowed: (() -> boolean)?
): BatchEdit.Plan
	local emitter = assert(source.target, "Missing group emitter")
	local expected, parent = source.snapshot, emitter.Parent
	local write: (ParticleEmitter, string, any) -> () = source.options.write or Binding.writeField
	local fields: { BatchEdit.Field } = {}
	if prepared then
		for _, key in keys do
			if expected[key] ~= prepared.desired[key] then
				table.insert(fields, {
					before = expected[key],
					after = prepared.desired[key],
					read = function()
						return readField(emitter, key)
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
			return same(snapshot(emitter), expected, true)
		end,
		verify = function()
			if prepared then
				verifyConfiguration(emitter, prepared.desired)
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

function Binding._finishGroup(self: Binding, group: GroupOperation, cancel: boolean): boolean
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
			local source = favoriteSource(self, emitter)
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
			local ids = cloneIds(source.ids)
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
				local values: Values = extra or {}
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
				local values: Values = extra or {}
				values[Timings.repeatMatchKey] = Vector2.new(stream.times, if stream.endless then 1 else 0)
				extra = values
			end
			local prepared, valid = prepareConfiguration(source, config, extra)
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

function Binding.groupEditing(self: Binding): boolean
	return self.options.groupActive ~= nil and self.options.groupActive()
end

function Binding.runGroupFavorite(self: Binding, id: string, value: string?): boolean
	if id == "Emitter.Mode" and (value == "Stream" or value == "Burst" or value == "Both") then
		return self:chooseCard(value)
	elseif id == "Emitter.WhenDone" and value then
		return self:setWhenDone(value)
	elseif id == "Emitter.AddBurst" then
		return self:addBurst()
	elseif id == "Emitter.Track.Stream.Timing" and value then
		return self:setMode("stream", value)
	elseif id == "Emitter.Track.Stream.ValueMode" and self.config and self.config.stream then
		return self:setValue("stream", "rate", Model.cycleValue(self.config.stream.rate, false))
	end
	return false
end

function Binding.favoriteCurrent(self: Binding, emitter: ParticleEmitter, id: string): (any, string?)
	local source = favoriteSource(self, emitter)
	local config = source.config
	if not config or source.readOnly or source.recovery then
		return nil, "The selected emitter is read-only."
	end
	if id == "Emitter.Mode" then
		return Model.card(config) or false, nil
	elseif id == "Emitter.WhenDone" then
		return config.onFinish, nil
	elseif id == "Emitter.AddBurst" then
		if #config.bursts >= 8 then
			return nil, "Eight bursts maximum."
		end
		return true, nil
	elseif config.stream then
		return if id == "Emitter.Track.Stream.Timing" then config.stream.mode else config.stream.rate.kind,
			nil
	end
	return nil, "The selected emitter has no editable Stream."
end
function Binding.prepareFavorite(
	self: Binding,
	emitter: ParticleEmitter,
	id: string,
	value: string?
): (BatchEdit.Plan?, string?)
	local source = favoriteSource(self, emitter)
	if not source.config or source.readOnly or source.recovery then
		return nil, "The selected emitter is read-only."
	end
	local config = Schema.copyV2(source.config)
	local ids, remember = cloneIds(source.ids), nil
	if id == "Emitter.Mode" then
		if value ~= "Stream" and value ~= "Burst" and value ~= "Both" then
			return nil, "Choose an Emitter mode."
		end
		if Model.card(config) ~= value then
			config, ids, remember = cardConfig(source, emitter, value :: Model.Card)
		end
	elseif id == "Emitter.WhenDone" then
		if value ~= "Complete" and value ~= "Kill" then
			return nil, "Choose what happens when the effect ends."
		end
		config = whenDone(source, value)
	elseif id == "Emitter.AddBurst" then
		if #config.bursts >= 8 then
			return nil, "Eight bursts maximum."
		end
		table.insert(config.bursts, Model.newBurst())
		table.insert(ids.bursts, source.identity.fresh())
	else
		local stream = config.stream
		if not stream then
			return nil, "The selected emitter has no editable Stream."
		end
		if
			id == "Emitter.Track.Stream.Timing"
			and (value == "Forever" or value == "Once" or value == "Repeat")
		then
			stream.mode = value
		elseif id == "Emitter.Track.Stream.ValueMode" then
			stream.rate = Model.cycleValue(stream.rate, false)
		else
			return nil, "The Stream option is unavailable."
		end
	end
	local prepared, okay = prepareConfiguration(source, config)
	if not okay then
		return nil, if source.message ~= "" then source.message else "Emitter settings could not be prepared."
	end
	local expected, parent = source.snapshot, emitter.Parent
	local write: (ParticleEmitter, string, any) -> () = source.options.write or Binding.writeField
	local fields: { BatchEdit.Field } = {}
	if prepared then
		for _, key in keys do
			if expected[key] ~= prepared.desired[key] then
				table.insert(fields, {
					before = expected[key],
					after = prepared.desired[key],
					read = function()
						return readField(emitter, key)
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
			return emitter.Parent == parent and emitter:IsDescendantOf(game) and not Temporary.is(emitter)
		end,
		verify = function()
			if prepared then
				verifyConfiguration(emitter, prepared.desired)
			end
		end,
		committed = function()
			if #fields == 0 or not prepared then
				return
			end
			local nextConfig = prepared.config
			self.identity.remember(emitter, nextConfig, ids)
			if prepared.desired["@Native"] and nextConfig.stream then
				self.nativeStreams[emitter] = Model.streamCopy(nextConfig.stream)
			end
			Timings.remember(self.modeTimings, emitter, ids, nextConfig)
			if remember then
				remember()
			end
			if self.target == emitter and not self.closed then
				self:_read()
				self.revision += 1
				self.commitRevision += 1
				self:emit()
			end
			if self.options.committed then
				self.options.committed(false)
			end
		end,
	},
		nil
end

function Binding.setVanishAt(self: Binding, value: number): boolean
	self:refresh()
	if not self.config or self.config.onFinish ~= "Kill" then
		return false
	end
	local c = Schema.copyV2(self.config)
	c.vanishAt = value
	return self:_configure(c, "Edit Vanish at", nil, nil, nil, { kind = "Vanish" })
end
function Binding.lifeValue(self: Binding): Schema.Value
	local hint = self.snapshot["@LifeRange"]
	local r = self.lifetime
	if
		(typeof(hint) == "Vector2" or typeof(hint) == "Vector3")
		and math.min(hint.X, hint.Y) == r.min
		and math.max(hint.X, hint.Y) == r.max
	then
		return Model.between(hint.X, hint.Y)
	end
	return if r.min == r.max
		then { kind = "Fixed", a = r.min }
		else { kind = "Between", min = r.min, max = r.max }
end
function Binding.setLife(self: Binding, value: Schema.Value): boolean
	self:refresh()
	if not self.target then
		return false
	end
	local a, b = Model.valueSides(value)
	if a ~= a or b ~= b or math.abs(a) == math.huge or math.abs(b) == math.huge then
		return false
	end
	a, b = math.clamp(a, 0, 20), math.clamp(b, 0, 20)
	local range = NumberRange.new(math.min(a, b), math.max(a, b))
	if self.readOnly then
		return false
	end
	if not self.config then
		return false
	end
	if
		value.kind == "Either"
		and (not self.features.lifeEitherBurst or (self.config.stream and not self.features.lifeEitherStream))
	then
		self.message = "Particle life Either needs the blocked Lifetime behavior check."
		self:emit()
		return false
	end
	local c = Schema.copyV2(self.config)
	c.lifeEither = if value.kind == "Either" then { a = a, b = b, pick = value.pick } else nil
	return self:_configure(c, "Edit particle life", {
		["@Lifetime"] = range,
		["@LifeRange"] = if value.kind == "Between" and a >= b then Vector2.new(a, b) else false,
	}, nil, nil, { kind = "Life" })
end
function Binding.matchStarred(
	self: Binding,
	kind: string,
	field: string?,
	index: number?,
	label: string
): boolean
	self:refresh()
	local config = self.config
	if not config or self.readOnly or not self:groupEditing() then
		return false
	end
	local extra: Values? = nil
	if kind == "Life" then
		extra = { ["@Lifetime"] = self.snapshot["@Lifetime"], ["@LifeRange"] = self.snapshot["@LifeRange"] }
	elseif kind == "AutoPlay" then
		if not self.controlled then
			return false
		end
		extra = { ["@AutoPlay"] = self.autoPlay }
	end
	local intent =
		{ kind = kind :: any, field = field, index = index, matchStarred = true } :: GroupEmitterEdit.Intent
	return self:_configure(config, label, extra, nil, nil, intent)
end

function Binding.setAutoPlay(self: Binding, value: boolean): boolean
	self:refresh()
	if not self.config or not self.controlled then
		return false
	end
	return self:_configure(
		self.config,
		"Change automatic playback",
		{ ["@AutoPlay"] = value },
		nil,
		nil,
		{ kind = "AutoPlay" }
	)
end
function Binding.backToPlain(self: Binding): boolean
	if self:groupEditing() then
		self.message = "Select one emitter"
		return false
	end
	self:refresh()
	if not self.target or not self.config or self.readOnly then
		return false
	end
	local desired = table.clone(self.snapshot)
	desired["@LifeRange"] = false
	desired["@RangeOrder"] = false
	desired[Timings.repeatMatchKey] = nil
	for _, key in Schema.keys do
		desired[key] = nil
	end
	if desired["@Portable"] then
		desired.EmitCount, desired.EmitDelay, desired["@Portable"] = nil, nil, false
	end
	if desired["@TimedStream"] then
		desired.EmitDuration, desired["@TimedStream"] = nil, false
		if not Marker.read(self.target) then
			desired["@Enabled"] = self.autoPlay or self.idleEnabled[self.target] == true
		elseif desired["@SoloEnabled"] ~= nil then
			desired["@SoloEnabled"] = self.autoPlay or self.idleEnabled[self.target] == true
		end
	end
	desired["@AutoPlay"], desired["@LegacyAutoPlay"] = false, false
	local rate = if self.recovery
		then self.target.Rate
		else if self.config.stream then Model.firstValue(self.config.stream.rate) else 0
	desired["@Rate"] = NumberRange.new(rate).Min
	self.pendingNative = Model.newStream({ kind = "Fixed", a = desired["@Rate"] })
	self.pendingIds = { stream = self.ids.stream or self.identity.fresh(), bursts = {} }
	local result = self:_apply(desired, "Use plain Roblox emission")
	if result and self.pendingNative then
		self:_read()
	end
	if not result then
		self.pendingNative, self.pendingIds = nil, nil
	end
	return result
end
function Binding.repair(self: Binding): boolean
	self:refresh()
	if not self.recovery then
		return false
	end
	return self:_configure(self.recovery.config, "Repair spawn settings", nil, nil, true)
end
function Binding.startOver(self: Binding): boolean
	self:refresh()
	return self.recovery ~= nil and self:backToPlain()
end
function Binding.adoptNativeRate(self: Binding): boolean
	self:refresh()
	if not self.config or not self.controlled or self.readOnly then
		return false
	end
	local c = Schema.copyV2(self.config)
	local stream = c.stream or Model.newStream()
	stream.rate = { kind = "Fixed", a = self.nativeRate }
	c.stream = stream
	return self:_configure(c, "Use native rate as scripted rate", nil, nil, true)
end

function Binding.importHint(self: Binding): string?
	local e = self.target
	if not e or self.controlled then
		return nil
	end
	if
		e:GetAttribute("EmitCount") == nil
		and e:GetAttribute("EmitDelay") == nil
		and e:GetAttribute("EmitDuration") == nil
	then
		return nil
	end
	return "Preview EmitCount / EmitDelay / EmitDuration as PFX spawn settings; original attributes are preserved."
end
function Binding.importLegacy(self: Binding, confirm: boolean?): boolean
	if self:groupEditing() then
		self.message = "Select one emitter"
		return false
	end
	self:refresh()
	local e = self.target
	if not e or not self:importHint() then
		return false
	end
	local count, delay, duration =
		e:GetAttribute("EmitCount"), e:GetAttribute("EmitDelay"), e:GetAttribute("EmitDuration")
	local draft = self.importDraft
	if
		not confirm
		or not draft
		or draft.target ~= e
		or draft.revision ~= self.revision
		or draft.count ~= count
		or draft.delay ~= delay
		or draft.duration ~= duration
	then
		for key, value in { EmitCount = count, EmitDelay = delay, EmitDuration = duration } do
			if type(value) ~= "number" or value ~= value or math.abs(value) == math.huge then
				self.message = tostring(key) .. " must be a finite number; nothing was imported."
				self:emit()
				return false
			end
		end
		local seconds = if type(duration) == "number" then duration else 0
		local config, issues = Schema.validate({
			loop = "Once",
			duration = math.max(0.05, seconds),
			delay = delay or 0,
			rate = if seconds > 0 then e.Rate else 0,
			bursts = if count ~= nil then { { time = 0, count = count } } else {},
		})
		assert(config, "Invalid import preview.")
		local importNotices, seen = {}, {}
		for _, issue in issues do
			if not seen[issue.message] then
				seen[issue.message] = true
				table.insert(importNotices, issue.message)
			end
		end
		local warnings = table.concat(importNotices, " ")
		self.importDraft = {
			target = e,
			revision = self.revision,
			config = config,
			warnings = warnings,
			count = count,
			delay = delay,
			duration = duration,
		}
		self.message = string.format(
			"Import preview: Once; delay %.4g s; duration %.4g s; rate %.4g/s; %s. Click Confirm Import. Original Emit attributes will be kept.",
			config.delay.min,
			config.duration.min,
			config.rate.min,
			if config.bursts[1] then "burst " .. tostring(config.bursts[1].count.min) else "no burst"
		)
		if warnings ~= "" then
			self.message ..= " " .. warnings
		end
		self:emit()
		return true
	end
	local converted, conversionIssues = Schema.migrate(draft.config)
	local applied = self:_configure(converted, "Import emit attributes", nil, nil, true)
	if applied then
		self.importDraft = nil
		self.message = "Emit attributes imported; original attributes were preserved."
		if draft.warnings ~= "" then
			self.message ..= " " .. draft.warnings
		end
		if #conversionIssues > 0 then
			self.message ..= " " .. notices(conversionIssues)
		end
		self:emit()
	end
	return applied
end
function Binding.close(self: Binding, unloading: boolean?): boolean
	if self.closed then
		return true
	end
	local ok, finished = pcall(self.finish, self, true)
	if not ok then
		self.message = "Finishing spawn history: " .. ErrorText.clean(finished)
	end
	if not (ok and finished) and not unloading then
		return false
	end
	self.closed = true
	self:clearNativeMute()
	for emitter in self.batchNativeMutes do
		self:releaseBatchNativeMute(emitter)
	end
	for _, connection in self.connections do
		connection:Disconnect()
	end
	table.clear(self.connections)
	self.identity.clear()
	self.mute.clear()
	self.memory.clear()
	table.clear(self.lastValidSpawn)
	table.clear(self.modeTimings)
	table.clear(self.rememberedIds)
	table.clear(self.nativeStreams)
	table.clear(self.idleEnabled)
	self.pendingIds, self.pendingNative = nil, nil
	if self.operation and self.operation.group then
		local group = self.operation.group
		if group.frame then
			group.frame:Disconnect()
			group.frame = nil
		end
		if group.tick then
			pcall(task.cancel, group.tick)
			group.tick = nil
		end
	end
	self.operation = nil
	return ok and finished == true
end
return Binding
