--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Timing = require(script.Parent.SpawnTiming)
local Temporary = require(script.Parent.TemporaryPreview)
local EditorState = require(script.Parent.Parent.Runtime.EditorState)
local SourceEnabled = require(script.Parent.SourceEnabled)

local Config = {}

export type Reader = (ParticleEmitter) -> Schema.PlaybackConfig?
export type Features = { lifeEitherBurst: boolean, lifeEitherStream: boolean }

export type Info = {
	config: Schema.PlaybackConfig?,
	reason: string?,
	canEmit: boolean,
	forever: boolean,
	native: boolean,
	timing: Timing.Result?,
}

local function excluded(reason: string, native: boolean?): Info
	return { reason = reason, canEmit = false, forever = false, native = native == true }
end

local nativeInfo = table.freeze(
	excluded("Native emission uses Roblox Rate and Enabled; no PFX schedule is configured.", true)
)

local function supportedParent(parent: Instance): boolean
	return Schema.isPartContainer(parent) or parent:IsA("Attachment")
end

-- The caller has just validated a frozen Workspace roster, including temporary
-- ownership. Only for a synchronous read-only traversal of those same members.
function Config.inspectPlainRoster(allowed: ((ParticleEmitter) -> boolean)?): (ParticleEmitter) -> Info?
	local parents: { [Instance]: boolean } = {}

	return function(emitter)
		if
			next(emitter:GetAttributes()) ~= nil
			or emitter:HasTag(Schema.burstTag)
			or emitter:HasTag(Schema.durationTag)
		then
			return nil
		end

		local parent = emitter.Parent
		if not parent then
			return excluded("The emitter needs a Part or Attachment.")
		end

		local supported = parents[parent]
		if supported == nil then
			supported = supportedParent(parent)
			parents[parent] = supported
		end

		if not supported then
			return excluded("The emitter needs a Part or Attachment.")
		end

		if allowed then
			local ok, permitted = pcall(allowed, emitter)
			if not ok then
				return excluded("Could not prepare emitter: " .. tostring(permitted))
			end

			if not permitted then
				return excluded("Excluded by Solo.")
			end
		end

		return nativeInfo
	end
end

local function legacyWarning(emitter: ParticleEmitter, entry: Schema.Issue): boolean
	-- v1 legitimately infers an omitted list count and warns about events outside
	-- a random loop window. These do not change its established runtime semantics.
	if entry.field == "Bursts" and emitter:GetAttribute("RTFXBurstCount") == nil then
		return true
	end

	local index = string.match(entry.field, "^Burst (%d+)$")
	if not index then
		return false
	end

	local prefix = "RTFXBurst" .. index
	local first = emitter:GetAttribute(prefix .. "FirstLoop")
	return emitter:GetAttribute(prefix .. "Time") ~= nil
		and emitter:GetAttribute(prefix .. "Count") ~= nil
		and (first == nil or type(first) == "boolean")
end

local function issue(
	emitter: ParticleEmitter,
	config: Schema.PlaybackConfig?,
	issues: { Schema.Issue }
): string?
	for _, entry in issues do
		if config and config.version == Schema.legacyVersion and legacyWarning(emitter, entry) then
			continue
		end

		return entry.message
	end

	return nil
end

local function freeze(value: any)
	if type(value) ~= "table" or table.isfrozen(value) then
		return
	end

	for _, item in value do
		freeze(item)
	end

	table.freeze(value)
end

local function inspect(
	emitter: ParticleEmitter,
	reader: Reader?,
	features: Features,
	allowed: ((ParticleEmitter) -> boolean)?,
	temporary: ((Instance?) -> boolean)?,
	continuing: boolean?,
	native: boolean?
): Info
	local isTemporary: (Instance?) -> boolean = temporary or Temporary.is
	if not emitter:IsDescendantOf(workspace) or isTemporary(emitter) then
		return excluded("Emitter was removed or is a temporary preview.")
	end

	local parent = emitter.Parent
	if not parent or not supportedParent(parent) then
		return excluded("The emitter needs a Part or Attachment.")
	end

	if allowed and not allowed(emitter) then
		return excluded("Excluded by Solo.")
	end

	-- The large read-only roster pass can classify completely plain emitters
	-- without checking each portable tag and schedule key individually.
	if temporary and next(emitter:GetAttributes()) == nil then
		local tags = emitter:GetTags()
		if not table.find(tags, Schema.burstTag) and not table.find(tags, Schema.durationTag) then
			return nativeInfo
		end
	end

	local hasV2 = Schema.hasV2(emitter)
	if not hasV2 and emitter:GetAttribute("RTFXSpawn") == nil then
		if not continuing then
			-- Only an explicit command on this emitter may play a stream that
			-- Roblox is not emitting. Roster inspection keeps calling it native.
			if not native or emitter.Enabled or EditorState.authoredEnabled(emitter) then
				return nativeInfo
			elseif SourceEnabled.owns(emitter) then
				return excluded("This stream is muted. Unmute it to preview.", true)
			elseif emitter.Rate <= 0 then
				return excluded("Set Rate above 0 to preview this stream.", true)
			end
		end

		-- An existing Loop can cross back to a plain Fixed stream. Roblox
		-- already supplies the rate when Enabled, so never double it. Keep
		-- the preview schedule in memory and leave the source untouched.
		local rate = if emitter.Enabled or SourceEnabled.owns(emitter) then 0 else emitter.Rate
		local stream = assert(Schema.validateV2({ stream = { mode = "Forever", rate = rate } }))
		freeze(stream)

		return { config = stream, canEmit = rate > 0, forever = true, native = true }
	end

	local authored: Schema.PlaybackConfig?
	local issues: { Schema.Issue }

	if hasV2 then
		authored, issues = Schema.readV2(emitter)
	else
		authored, issues = Schema.read(emitter)
	end

	local problem = issue(emitter, authored, issues)
	if not authored or problem then
		if problem then
			return excluded(problem)
		end

		return excluded("Spawn settings are unsupported; original data was preserved.")
	end

	local current = if reader then reader(emitter) else authored
	if not current then
		return excluded("Preview configuration is unavailable.")
	end

	-- A filter may mute tracks, but it cannot migrate a v1 run or change the format.
	if current.version ~= authored.version then
		return excluded("Preview format differs from its authored spawn data.")
	end

	local checked: Schema.PlaybackConfig?
	local validation: { Schema.Issue }

	if current.version == Schema.version then
		checked, validation = Schema.validateV2(current)
	else
		checked, validation = Schema.validate(current)
	end

	local invalid = issue(emitter, checked, validation)
	if not checked or invalid then
		return excluded(invalid or "Preview settings are invalid.")
	end

	if checked.version == Schema.version then
		local v2 = checked :: Schema.ConfigV2
		if
			v2.lifeEither
			and (not features.lifeEitherBurst or (v2.stream ~= nil and not features.lifeEitherStream))
		then
			return excluded("Lifetime Either preview needs the blocked Lifetime behavior check.")
		end
	end

	local life = { min = emitter.Lifetime.Min, max = emitter.Lifetime.Max }
	local timing = if checked.version == Schema.version
		then Timing.calculateV2(checked :: Schema.ConfigV2, life)
		else Timing.calculate(checked :: Schema.Config, life)
	if not timing.canEmit and not continuing then
		return excluded("All emission tracks are muted or empty.")
	end

	freeze(checked)

	return {
		config = checked,
		canEmit = timing.canEmit,
		forever = timing.infiniteSchedule,
		native = false,
		timing = timing,
	}
end

function Config.inspect(
	emitter: ParticleEmitter,
	reader: Reader?,
	features: Features?,
	allowed: ((ParticleEmitter) -> boolean)?,
	temporary: ((Instance?) -> boolean)?,
	continuing: boolean?,
	native: boolean?
): Info
	local ok, result =
		pcall(inspect, emitter, reader, features or Schema.features, allowed, temporary, continuing, native)

	return if ok then result else excluded("Could not prepare emitter: " .. ErrorText.clean(result))
end

return Config
