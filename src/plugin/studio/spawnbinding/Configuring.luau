--!strict
-- Saves the streams and bursts of an emitter.
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Model = require(script.Parent.Parent.SpawnModel)
local Timings = require(script.Parent.Parent.SpawnModeTimings)
local GroupEmitterEdit = require(script.Parent.Parent.GroupEmitterEdit)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Configuring = {}

function Configuring._configure(
	self: Contract.Binding,
	requested: Schema.ConfigV2,
	label: string,
	extra: Contract.Values?,
	wanted: Contract.Ids?,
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
			self.ids = Helpers.cloneIds(wanted)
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

	local prepared, ok = Helpers.prepareConfiguration(self, requested, extra, force)
	if not prepared then
		return ok
	end

	if self.nativeMute and not prepared.desired["@Native"] then
		self:clearNativeMute()
		prepared, ok = Helpers.prepareConfiguration(self, requested, extra, force)
		if not prepared then
			return ok
		end
	end

	local e, config = assert(self.target, "Prepared spawn target disappeared."), prepared.config
	local native = prepared.desired["@Native"]
	self.pendingIds = if wanted then Helpers.cloneIds(wanted) else Helpers.cloneIds(self.ids)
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
			.. Helpers.notices(prepared.issues)
		self:emit()
	else
		self.pendingIds, self.pendingNative = nil, nil
	end

	return result
end

return Configuring
