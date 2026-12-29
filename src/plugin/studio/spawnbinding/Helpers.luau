--!strict
-- What several modules of this folder use.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local ScheduleText = require(script.Parent.Parent.Parent.Runtime.ScheduleText)
local Marker = require(script.Parent.Parent.IsolationMarker)
local Attributes = require(script.Parent.Parent.SpawnAttributes)
local Model = require(script.Parent.Parent.SpawnModel)
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local Timings = require(script.Parent.Parent.SpawnModeTimings)
local Contract = require(script.Parent.Contract)
local Fields = require(script.Parent.Fields)

local Helpers = {}

Helpers.keys = table.clone(Schema.keys)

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
	table.insert(Helpers.keys, key)
end

function Helpers.canonicalText(config: Schema.ConfigV2): string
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

function Helpers.orderedConfig(e: ParticleEmitter, config: Schema.ConfigV2?): Schema.ConfigV2?
	local hint, stored = e:GetAttribute("PFXRangeOrder"), e:GetAttribute(Schema.scheduleKey)
	if config and type(hint) == "string" and type(stored) == "string" then
		local raw, problems = ScheduleText.parse(hint)
		if #problems == 0 then
			local ordered, issues = Schema.validateV2(raw)
			if ordered and #issues == 0 and Helpers.canonicalText(ordered) == stored then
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

function Helpers.snapshot(e: ParticleEmitter): Contract.Values
	local values: Contract.Values = {}

	for _, key in Helpers.keys do
		values[key] = Fields.readField(e, key)
	end

	values["@PreviewBaseline"] = SourceEnabled.baselineEnabled(e)
	return values
end

function Helpers.same(a: Contract.Values, b: Contract.Values, authoredEnabled: boolean?): boolean
	for _, key in Helpers.keys do
		if (not authoredEnabled or (key ~= "@Enabled" and key ~= "@SoloEnabled")) and a[key] ~= b[key] then
			return false
		end
	end

	return not authoredEnabled or a["@PreviewBaseline"] == b["@PreviewBaseline"]
end

function Helpers.verifyConfiguration(e: ParticleEmitter, desired: Contract.Values)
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
			local written = Helpers.orderedConfig(e, (Schema.readV2(e)))
			assert(Attributes.sameV2(expected, written), "Spawn configuration readback is not equivalent")
		end
	end
end

function Helpers.notices(issues: { Schema.Issue }): string
	local text: { string } = {}

	for _, entry in issues do
		table.insert(text, entry.message)
	end

	return table.concat(text, " ")
end

function Helpers.cloneIds(ids: Contract.Ids): Contract.Ids
	return {
		stream = ids.stream,
		bursts = table.clone(ids.bursts),
		more = if ids.more then table.clone(ids.more) else nil,
	}
end

function Helpers.authored(self: Contract.Binding, e: ParticleEmitter): boolean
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

function Helpers.prepareConfiguration(
	self: Contract.Binding,
	requested: Schema.ConfigV2,
	extra: Contract.Values?,
	force: boolean?
): (Contract.PreparedConfiguration?, boolean)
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

	local additional: Contract.Values = extra or {}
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

	local warnings = if self.legacy then Helpers.notices(self.issues) else ""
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
		local authoredText, runtimeText = ScheduleText.encode(visible), Helpers.canonicalText(visible)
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
			local ok, enabled = pcall(Helpers.authored, self, e)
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

function Helpers.cardConfig(
	self: Contract.Binding,
	e: ParticleEmitter,
	card: Model.Card
): (Schema.ConfigV2, Contract.Ids, () -> ())
	local prior = assert(self.config, "Spawn mode requires a current configuration.")
	local saved = self.memory.get(e)
	local c, memory = Model.chooseCard(prior, card, saved, self.nativeRate)
	local ids, remembered = Helpers.cloneIds(self.ids), self.rememberedIds[e]
	local nextRemembered = if remembered
		then Helpers.cloneIds(remembered)
		else { bursts = {} } :: Contract.Ids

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

function Helpers.whenDone(self: Contract.Binding, mode: string): Schema.ConfigV2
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

-- A detached snapshot reads the same authoring rules without rebinding any UI.
function Helpers.favoriteSource(owner: Contract.Binding, emitter: ParticleEmitter): Contract.Binding
	local source = owner.new({ owner = owner.options.owner, write = owner.options.write }, owner)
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

return Helpers
