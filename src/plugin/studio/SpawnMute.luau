--!strict
-- Stable track IDs own edit-session mutes. The visible label is an owned projection.
local Http = game:GetService("HttpService")
local Studio = game:GetService("StudioService")
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local State = require(script.Parent.Parent.Runtime.EditorState)
local Metadata = require(script.Parent.PreviewMetadata)

local Mute = { conflict = "The emitter has preview recovery data from another editor." }
local live: { [string]: boolean } = {}

-- A live stamp proves ownership only on the exact instance that received it.
-- Ctrl+D copies the label and stamp to a new instance that no editor marked.
local holders: { [ParticleEmitter]: string } = setmetatable({}, { __mode = "k" }) :: any

local function clear(emitter: ParticleEmitter, stamp: string, keepStamp: boolean?)
	local holder = State.previewHolder(emitter)
	if not holder or holder:GetAttribute(State.previewMuteOwner) ~= stamp then
		return
	end

	if emitter:GetAttribute(State.previewAttribute) == State.previewLabel then
		emitter:SetAttribute(State.previewAttribute, nil)
	end

	if
		not keepStamp
		and State.previewHolder(emitter) == holder
		and holder:GetAttribute(State.previewMuteOwner) == stamp
	then
		Metadata.write(emitter, State.previewMuteOwner, nil, stamp)
	end
end

local function recoveryStamp(emitter: ParticleEmitter): string?
	local label = emitter:GetAttribute(State.previewAttribute)
	if label ~= nil and label ~= State.previewLabel then
		return nil
	end

	local holder = State.previewHolder(emitter)
	local stamp = if holder then holder:GetAttribute(State.previewMuteOwner) else nil
	if
		type(stamp) == "string"
		and (not live[stamp] or holders[emitter] ~= stamp)
		and State.previewMuteStamp(stamp) == Studio:GetUserId()
	then
		return stamp
	end

	return nil
end

function Mute.recoverable(emitter: ParticleEmitter): boolean
	return recoveryStamp(emitter) ~= nil
end

function Mute.recover(emitter: ParticleEmitter)
	local stamp = recoveryStamp(emitter)
	if stamp then
		clear(emitter, stamp)
	end
end

function Mute.new()
	local records: { [Instance]: { [string]: boolean } } = setmetatable({}, { __mode = "k" }) :: any
	local marked: { [ParticleEmitter]: Configuration } = setmetatable({}, { __mode = "k" }) :: any
	local suspended: { [Instance]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local stamp: string? = nil
	local object = {}
	function object.get(emitter: Instance, id: string): boolean
		local row = records[emitter]
		return not suspended[emitter] and row ~= nil and row[id] == true
	end

	function object.set(emitter: Instance, id: string, value: boolean)
		local row = records[emitter]
		if not row then
			row = {}
			records[emitter] = row
		end

		if value then
			row[id] = true
		else
			row[id] = nil
		end

		if not next(row) then
			records[emitter] = nil
		end
	end

	function object.ownedHolder(emitter: ParticleEmitter): Configuration?
		if
			not stamp
			or not marked[emitter]
			or emitter:GetAttribute(State.previewAttribute) ~= State.previewLabel
		then
			return nil
		end

		local holder = State.previewHolder(emitter)
		return if holder and holder:GetAttribute(State.previewMuteOwner) == stamp then holder else nil
	end

	local function restoreStamp(
		emitter: ParticleEmitter,
		recorded: Configuration,
		permitted: ((boolean?) -> (boolean, string?))?
	): (boolean, string?)
		local owner = stamp
		if
			not owner
			or not marked[emitter]
			or emitter:GetAttribute(State.previewAttribute) ~= State.previewLabel
		then
			return true, nil
		end

		local helper = marked[emitter]
		if helper and helper ~= recorded then
			Metadata.retireDuplicateMute(emitter, recorded, helper, owner)
		end

		local holder, ambiguous = State.previewHolder(emitter)
		if ambiguous or (holder and holder:GetAttribute(State.previewMuteOwner) ~= nil) then
			return true, nil
		end

		if permitted then
			local allowed, reason = permitted()
			if not allowed then
				return false, reason
			end
		end

		local ok, reason = pcall(function()
			assert(
				emitter:GetAttribute(State.previewAttribute) == State.previewLabel,
				"Preview mute status changed."
			)

			Metadata.write(emitter, State.previewMuteOwner, owner, nil)
			holders[emitter] = owner
			return true
		end)

		return ok, if ok then nil else ErrorText.clean(reason)
	end

	function object.canMark(emitter: ParticleEmitter): (boolean, string?)
		local holder, ambiguous = State.previewHolder(emitter)
		local owner = if holder then holder:GetAttribute(State.previewMuteOwner) else nil
		local label = emitter:GetAttribute(State.previewAttribute)
		if
			ambiguous
			or (owner ~= nil and owner ~= stamp)
			or (label ~= nil and (label ~= State.previewLabel or owner == nil or owner ~= stamp))
		then
			return false, Mute.conflict
		end

		return true, nil
	end

	function object.project(
		emitter: ParticleEmitter,
		streamId: string?,
		burstIds: { string },
		permitted: ((boolean?) -> (boolean, string?))?,
		replayOwnsMute: Configuration?,
		moreStreamIds: { string }?
	): (boolean, string?)
		-- Native history can restore our label without returning its carrier.
		-- Only an exact recording that captured our label can authorize this write.
		if replayOwnsMute then
			local restored, reason = restoreStamp(emitter, replayOwnsMute, permitted)
			if not restored then
				suspended[emitter] = true
				return false, reason
			end
		end

		local flags = records[emitter]
		local on = if flags and streamId then flags[streamId] == true else false
		if flags and not on and moreStreamIds then
			for _, id in moreStreamIds do
				if flags[id] then
					on = true
					break
				end
			end
		end

		if flags and not on then
			for _, id in burstIds do
				if flags[id] then
					on = true
					break
				end
			end
		end

		if not on then
			suspended[emitter] = nil
			local owner = stamp
			if marked[emitter] and owner then
				-- Native Undo can reinstate the root label without an empty child
				-- that we retired. Keep ownership while a removed ID is still muted.
				local keepStamp = flags ~= nil
				local ok, reason = pcall(function()
					clear(emitter, owner, keepStamp)
					return true
				end)
				if not ok then
					return false, ErrorText.clean(reason)
				end

				if not keepStamp then
					marked[emitter] = nil
					holders[emitter] = nil
				end
			end

			return true, nil
		end

		local allowed, reason = object.canMark(emitter)
		if not allowed then
			-- Deferred history can follow an earlier passive read. A dormant
			-- track flag gates no playback until ownership is reconciled.
			suspended[emitter] = true
			return false, reason
		end

		if emitter:GetAttribute(State.previewAttribute) == State.previewLabel then
			local holder = State.previewHolder(emitter)
			if holder then
				marked[emitter] = holder

				if stamp then
					holders[emitter] = stamp
				end
			end

			suspended[emitter] = nil
			return true, nil
		end

		if permitted then
			local writable, why = permitted()
			if not writable then
				suspended[emitter] = true
				return false, why
			end
		end

		if not stamp then
			local fresh = "1:" .. tostring(Studio:GetUserId()) .. ":" .. Http:GenerateGUID(false)
			live[fresh] = true
			stamp = fresh
		end

		local token = stamp :: string
		local ok, problem = pcall(function()
			local holder = State.previewHolder(emitter)
			local previous = if holder then holder:GetAttribute(State.previewMuteOwner) else nil
			assert(previous == nil or previous == token, "Preview mute owner changed.")
			assert(emitter:GetAttribute(State.previewAttribute) == nil, "Preview mute status changed.")
			Metadata.write(emitter, State.previewMuteOwner, token, previous)
			assert(emitter:GetAttribute(State.previewAttribute) == nil, "Preview mute status changed.")

			emitter:SetAttribute(State.previewAttribute, State.previewLabel)
			local has = State.previewHolder(emitter)
			assert(
				has
					and has:GetAttribute(State.previewMuteOwner) == token
					and emitter:GetAttribute(State.previewAttribute) == State.previewLabel,
				"Preview mute ownership changed."
			)

			return has
		end)

		if not ok then
			pcall(clear, emitter, token)
			suspended[emitter] = true
			return false, ErrorText.clean(problem)
		end

		marked[emitter], suspended[emitter] = problem, nil
		holders[emitter] = token
		return true, nil
	end

	function object.resolve(
		emitter: Instance,
		streamId: string?,
		burstIds: { string }
	): { stream: boolean, bursts: { [number]: boolean } }
		local result = {
			stream = if streamId then object.get(emitter, streamId) else false,
			bursts = {} :: { [number]: boolean },
		}

		for i, id in burstIds do
			result.bursts[i] = object.get(emitter, id)
		end

		return result
	end

	function object.clear()
		if stamp then
			for emitter in marked do
				pcall(clear, emitter, stamp)
				holders[emitter] = nil
			end

			live[stamp] = nil
		end

		table.clear(marked)
		table.clear(suspended)
		table.clear(records)
	end

	return object
end

return Mute
