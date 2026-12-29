--!strict
-- Keeps the curve inside the allowed range.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Contract = require(script.Parent.Contract)

local Limits = {}

function Limits.setTolerance(self: Contract.Session, value: number, relativeTolerance: number?): boolean
	local relative = relativeTolerance or 0
	if
		value ~= value
		or value <= 0
		or value == math.huge
		or relative ~= relative
		or relative < 0
		or relative == math.huge
	then
		return false
	end

	if value == self.definition.absoluteTolerance and relative == self.definition.relativeTolerance then
		return true
	end

	if self.ending then
		self:settle()
	end

	if self.operation then
		self.message = "Finish the current edit before changing quality."
		self:emit()
		return false
	end

	if self.binding.preferenceOnly then
		self.definition.absoluteTolerance = value
		self.definition.relativeTolerance = relative
		self.epoch += 1
		self.revision += 1
		self.compiled = nil
		self.compileThread = nil
		self:emit()

		return true
	end

	if not self:begin() then
		return false
	end

	self.definition.absoluteTolerance = value
	self.definition.relativeTolerance = relative
	self.epoch += 1
	self.revision += 1
	self.compiled = nil
	self.compileThread = nil
	if self.operation then
		self.operation.changed = true
	end

	self:commit()
	self:emit()
	return true
end

function Limits.projectKeepInRange(self: Contract.Session, enabled: boolean?)
	if self.definition.keepInRange == enabled then
		return
	end

	self.definition.keepInRange = enabled
	self.epoch += 1
	self.revision += 1
	self.compiled, self.compileThread = nil, nil
	self.appliedArtifact = nil
	self:emit()
end

-- Recompile the raw source under a new projection in one recording.
function Limits.setKeepInRange(self: Contract.Session, enabled: boolean, moved: Types.Document?): boolean
	if self.definition.valueType ~= "Scalar" then
		return false
	end

	if self.ending then
		self:settle()
	end

	if self.operation then
		return false
	end

	if not moved and self.definition.keepInRange == enabled then
		return true
	end

	local function preferenceOnly(): boolean
		self:projectKeepInRange(enabled)
		return true
	end

	if not moved and (self.binding.preferenceOnly or not self:isEditable()) then
		return preferenceOnly()
	end

	local previousMessage = self.message

	if not self:begin(if moved then "Move keys into range" else "Keep in range") then
		if not moved then
			self.message = previousMessage
			return preferenceOnly()
		end

		return false
	end

	if moved and not self:command({ kind = "Replace", preset = moved }) then
		self:cancel()
		return false
	end

	self.definition.keepInRange = enabled
	self.epoch += 1
	self.revision += 1
	self.compiled, self.compileThread = nil, nil
	if self.operation then
		self.operation.changed = true
	end

	self:commit()
	self:emit()
	return true
end

return Limits
