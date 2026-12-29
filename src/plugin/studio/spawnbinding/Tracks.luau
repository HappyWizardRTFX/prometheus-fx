--!strict
-- Chooses and mutes streams and bursts.
local History = game:GetService("ChangeHistoryService")
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Model = require(script.Parent.Parent.SpawnModel)
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local Contract = require(script.Parent.Contract)

local Tracks = {}

function Tracks.clearNativeMute(self: Contract.Binding)
	local owned = self.nativeMute
	if owned then
		self.nativeMute = nil
		local emitter = owned.lease.emitter
		self.mute.set(emitter, owned.id, false)
		self.mute.project(emitter, nil, {})
		SourceEnabled.release(owned.lease)
	end
end

function Tracks.releaseBatchNativeMute(self: Contract.Binding, emitter: ParticleEmitter): boolean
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

function Tracks.trackId(self: Contract.Binding, track: string | number): string?
	if track == "stream" then
		return self.ids.stream
	end

	local n = Model.streamNumber(track)
	if n then
		return if self.ids.more then self.ids.more[n - 1] else nil
	end

	return if type(track) == "number" then self.ids.bursts[track] else nil
end

function Tracks.selectTrack(self: Contract.Binding, track: string | number, expand: boolean?)
	self.selectedId = self:trackId(track)

	if expand then
		self.expandedId = self.selectedId
		if self.selectedId then
			self.collapsed[self.selectedId] = nil
		end
	end

	self:emit()
end

function Tracks.isMuted(self: Contract.Binding, track: string | number): boolean
	local id = self:trackId(track)
	return self.target ~= nil and id ~= nil and self.mute.get(self.target, id)
end

function Tracks.canMuteNative(self: Contract.Binding): boolean
	local source = self.target
	local parent = source and source.Parent

	return source ~= nil
		and parent ~= nil
		and (Schema.isPartContainer(parent) or parent:IsA("Attachment"))
		and source:IsDescendantOf(workspace)
		and not game:GetService("RunService"):IsRunning()
end

function Tracks.muteTrack(self: Contract.Binding, track: string | number): boolean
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

function Tracks.mutedCount(self: Contract.Binding): number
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

function Tracks.previewConfig(self: Contract.Binding, emitter: ParticleEmitter?): Schema.PlaybackConfig?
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

return Tracks
