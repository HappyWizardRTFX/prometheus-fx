--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Model = require(script.Parent.SpawnModel)
local ScheduleText = require(script.Parent.Parent.Runtime.ScheduleText)
local Recovery = {}
export type Proposal = { config: Schema.ConfigV2, details: string, outcome: string }

function Recovery.future(e: ParticleEmitter): boolean
	local v2, legacy = e:GetAttribute("PFXSpawn"), e:GetAttribute("RTFXSpawn")
	return (type(v2) == "number" and v2 > Schema.version)
		or (type(legacy) == "number" and legacy > Schema.legacyVersion)
end

local function display(v: any): string
	if typeof(v) == "NumberRange" then
		return if v.Min == v.Max then tostring(v.Min) else tostring(v.Min) .. ".." .. tostring(v.Max)
	end
	return string.sub(tostring(v), 1, 100)
end

function Recovery.propose(
	e: ParticleEmitter,
	config: Schema.ConfigV2?,
	issues: { Schema.Issue },
	last: Schema.ConfigV2?
): Proposal?
	local portable = e:HasTag(Schema.burstTag)
	local timed = e:HasTag(Schema.durationTag)
	local schedule = e:GetAttribute(Schema.scheduleKey)
	if timed or schedule ~= nil then
		if #issues == 0 or issues[1].field == "Config" then
			return nil
		end
		local result: Schema.ConfigV2?
		if timed then
			local previous = if last then last.stream else nil
			result = Schema.validateV2({
				stream = {
					mode = "Once",
					rate = e.Rate,
					forTime = if previous then previous.forTime else 1,
					hold = if previous then previous.hold else nil,
				},
			})
		else
			local raw, _, readable = ScheduleText.parse(schedule)
			-- A parsed Stream clause omits its default hold deliberately.
			result = if readable > 0
				then Schema.validateV2(raw)
				else last or Schema.validateV2({ stream = { rate = e.Rate } })
		end
		if not result then
			return nil
		end
		local messages = {}
		for _, item in issues do
			table.insert(messages, item.message)
		end
		return {
			config = result,
			details = table.concat(messages, "\n"),
			outcome = ScheduleText.encode(result),
		}
	end
	if config and #issues == 0 then
		local missing = false
		if not portable then
			for i, burst in config.bursts do
				if burst.count.kind == "Either" and e:GetAttribute("PFXBurst" .. i .. "Count") == nil then
					missing = true
					break
				end
			end
			if not missing then
				local activeStreams = math.max(Model.streamCount(config), 1)
				for _, key in Schema.v2Keys do
					local si = tonumber(string.match(key, "^PFXStream(%d)"))
					if si and si > activeStreams and e:GetAttribute(key) ~= nil then
						missing = true
						break
					end
				end
			end
		end
		if not missing then
			return nil
		end
	end
	local attr = e:GetAttributes()
	-- Two independently marked formats have no authoritative source to repair from.
	if attr.RTFXSpawn ~= nil then
		return nil
	end
	if portable then
		for name in attr do
			if Schema.isRuntimeKey(name) then
				return nil
			end
		end
	end
	local missing, invalid, remaining = {}, {}, {}
	local function problem(key: string, reason: string)
		if attr[key] == nil then
			table.insert(missing, key)
		else
			table.insert(invalid, key .. " " .. reason)
		end
	end
	local result: Schema.ConfigV2
	if portable then
		local count, delay = attr.EmitCount, attr.EmitDelay
		if type(count) ~= "number" or count % 1 ~= 0 or not (count >= 0 and count <= 1000) then
			problem("EmitCount", "must be a whole number from 0 to 1000.")
			local saved = if last and last.bursts[1] then last.bursts[1].count else nil
			count = if type(count) == "number" and count == count
				then math.clamp(math.round(count), 0, 1000)
				else if saved and saved.kind == "Fixed" then saved.a else 30
		end
		if delay ~= nil and (type(delay) ~= "number" or not (delay >= 0 and delay <= 3600)) then
			problem("EmitDelay", "must be between 0 and 3600 seconds.")
			delay = if type(delay) == "number" and delay == delay then math.clamp(delay, 0, 3600) else 0
		end
		result = assert(
			(Schema.validateV2({ bursts = { { count = count, start = delay } } })),
			"Burst recovery failed"
		)
	else
		-- The normal reader also handles NumberRange, Either and sparse defaults.
		-- An unparented copy lets it read a candidate without writing to the emitter.
		local candidate = Instance.new("Configuration")
		local inferredCount, inferredExtra, streamFields = 0, 0, false
		local firstExtraKey: string? = nil
		for _, key in Schema.v2Keys do
			local value = attr[key]
			if value ~= nil then
				candidate:SetAttribute(key, value)
				local i = tonumber(string.match(key, "^PFXBurst(%d)"))
				inferredCount = math.max(inferredCount, i or 0)
				local si = tonumber(string.match(key, "^PFXStream(%d)"))
				if si and si >= 2 then
					inferredExtra = math.max(inferredExtra, si - 1)
					firstExtraKey = firstExtraKey or key
				end
				streamFields = streamFields
					or string.match(key, "^PFXStream%a") ~= nil
					or si ~= nil
					or key == "PFXStreamExtra"
					or key == "PFXRate"
					or key == "PFXRateEither"
					or key == "PFXRateHold"
			end
		end
		if attr.PFXSpawn ~= Schema.version then
			problem("PFXSpawn", "must be 2.")
			candidate:SetAttribute("PFXSpawn", Schema.version)
		end
		local stored = attr.PFXBurstCount
		local count = inferredCount
		if type(stored) == "number" and stored % 1 == 0 and stored >= inferredCount and stored <= 8 then
			count = stored
		else
			problem("PFXBurstCount", "must match the burst tracks (0 to 8).")
			candidate:SetAttribute("PFXBurstCount", count)
		end
		if type(attr.PFXStream) ~= "boolean" then
			problem("PFXStream", "must be true or false.")
			candidate:SetAttribute(
				"PFXStream",
				streamFields or (last ~= nil and last.stream ~= nil) or count == 0
			)
		end
		if candidate:GetAttribute("PFXStream") == true then
			local storedExtra = attr.PFXStreamExtra
			if inferredExtra > 0 or storedExtra ~= nil then
				if
					type(storedExtra) == "number"
					and storedExtra % 1 == 0
					and storedExtra >= inferredExtra
					and storedExtra <= Schema.maxStreams - 1
				then
					candidate:SetAttribute("PFXStreamExtra", if storedExtra > 0 then storedExtra else nil)
				else
					problem("PFXStreamExtra", "must match the extra stream tracks (0 to 7).")
					local extraCount = math.clamp(
						if type(storedExtra) == "number" and storedExtra == storedExtra
							then math.max(inferredExtra, math.round(storedExtra))
							else inferredExtra,
						0,
						Schema.maxStreams - 1
					)
					candidate:SetAttribute("PFXStreamExtra", if extraCount > 0 then extraCount else nil)
				end
			end
		elseif attr.PFXStreamExtra ~= nil or firstExtraKey ~= nil then
			if attr.PFXStreamExtra ~= nil then
				problem("PFXStreamExtra", "requires PFXStream = true.")
			elseif firstExtraKey then
				problem(firstExtraKey, "cannot be set while PFXStream is false.")
			end
			candidate:SetAttribute("PFXStreamExtra", nil)
		end
		if
			attr.PFXRateHold == nil
			and last
			and last.stream
			and candidate:GetAttribute("PFXStream") == true
		then
			candidate:SetAttribute("PFXRateHold", last.stream.hold)
		end
		for i = 1, count do
			local key = "PFXBurst" .. i .. "Count"
			local v = attr[key]
			if typeof(v) ~= "NumberRange" then
				problem(key, "must be a whole-number range from 0 to 1000.")
				local cached = if last and last.bursts[i] then Model.firstValue(last.bursts[i].count) else 30
				local n = if type(v) == "number" and v == v
					then math.clamp(math.round(v), 0, 1000)
					else cached
				candidate:SetAttribute(key, NumberRange.new(n))
			end
		end
		if attr.PFXLifeEither ~= nil and typeof(attr.PFXLifeEither) ~= "Vector3" then
			problem("PFXLifeEither", "must contain two lifetimes and a percentage.")
			candidate:SetAttribute("PFXLifeEither", nil)
		end
		local repaired, warnings = Schema.readV2(candidate)
		candidate:Destroy()
		if not repaired then
			return nil
		end
		for _, warning in warnings do
			table.insert(invalid, warning.message)
		end
		result = repaired
	end
	for _, key in Schema.v2Keys do
		if attr[key] ~= nil then
			table.insert(remaining, key .. " = " .. display(attr[key]))
		end
	end
	if portable then
		for _, key in { "EmitCount", "EmitDelay" } do
			if attr[key] ~= nil then
				table.insert(remaining, key .. " = " .. display(attr[key]))
			end
		end
	end
	local lines = {}
	if #missing > 0 then
		table.insert(lines, "Missing: " .. table.concat(missing, ", ") .. ".")
	end
	if #invalid > 0 then
		table.insert(lines, table.concat(invalid, " "))
	elseif #missing == 0 and issues[1] then
		table.insert(lines, issues[1].message)
	end
	if #remaining > 0 then
		table.insert(lines, "Still there: " .. table.concat(remaining, ", ") .. ".")
	end
	local b = result.bursts[1]
	local streamCount = Model.streamCount(result)
	local streamPrefix = if streamCount > 1
		then streamCount .. " streams + "
		else if streamCount == 1 then "Stream + " else ""
	local outcome = if streamCount == 0 and #result.bursts == 1
		then "Burst " .. string.lower(b.mode) .. " · " .. Model.valueText(b.count)
		else if #result.bursts > 0
			then streamPrefix .. #result.bursts .. " bursts"
			else if streamCount > 1 and result.stream
				then streamCount .. " streams · " .. Model.valueText(result.stream.rate) .. "/s"
				else if result.stream
					then "Stream · " .. Model.valueText(result.stream.rate) .. "/s"
					else "Empty schedule"
	return { config = result, details = table.concat(lines, "\n"), outcome = outcome }
end
return Recovery
