--!strict
-- Begins, applies and ends one change.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local ActionHistory = require(script.Parent.Parent.ActionHistory)
local History = game:GetService("ChangeHistoryService")
local Model = require(script.Parent.Parent.SpawnModel)
local Contract = require(script.Parent.Contract)
local Fields = require(script.Parent.Fields)
local Helpers = require(script.Parent.Helpers)

local Changing = {}

function Changing.groupLabel(self: Contract.Binding): string
	local parent = if self.target then self.target.Parent else nil
	if not parent then
		return "parent"
	end

	return if parent:IsA("BasePart") then "Part" else parent.ClassName
end

function Changing.begin(self: Contract.Binding, label: string): boolean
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

function Changing.finish(self: Contract.Binding, cancel: boolean?): boolean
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
	local write: (ParticleEmitter, string, any) -> () = self.options.write or Fields.writeField
	self.applying = true

	local restored, restoreProblem = pcall(function()
		if op.cancelled and e then
			for i = #op.journal, 1, -1 do
				local entry = op.journal[i]
				local actual = Fields.readField(e, entry.key)
				if actual == entry.last or (entry.attempting and actual == entry.attempted) then
					if actual ~= entry.before then
						write(e, entry.key, entry.before)
					end

					assert(Fields.readField(e, entry.key) == entry.before, "Spawn rollback readback differs.")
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

function Changing._apply(self: Contract.Binding, desired: Contract.Values, label: string): boolean
	self:refresh()
	local e = self.target
	if self.closed or not e or not e:IsDescendantOf(game) then
		self.message = "Select an emitter."
		return false
	end

	if Helpers.same(desired, self.snapshot) then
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
	local write: (ParticleEmitter, string, any) -> () = self.options.write or Fields.writeField
	local ok, message = pcall(function()
		for _, key in Helpers.keys do
			local before, value = Fields.readField(e, key), desired[key]
			local expected = expectedFields[key]
			if value == expected or before == value then
				continue
			end

			assert(before == expected, "Spawn field changed before editing: " .. key)
			local entry: Contract.Entry? = op.entries[key]
			if not entry then
				local fresh: Contract.Entry =
					{ key = key, before = before, last = before, attempted = nil, attempting = false }
				op.entries[key] = fresh
				table.insert(op.journal, fresh)
				entry = fresh
			end

			local owned = assert(entry, "Spawn field ownership is unavailable.")
			owned.attempted = value
			owned.attempting = true
			write(e, key, value)
			assert(Fields.readField(e, key) == value, "Spawn write readback differs: " .. key)
			owned.last, owned.attempted = value, nil
			owned.attempting = false
		end

		Helpers.verifyConfiguration(e, desired)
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

function Changing.groupEditing(self: Contract.Binding): boolean
	return self.options.groupActive ~= nil and self.options.groupActive()
end

return Changing
