--!strict
-- Repairs, imports and removes the PFX settings of an emitter.
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Marker = require(script.Parent.Parent.IsolationMarker)
local Model = require(script.Parent.Parent.SpawnModel)
local Timings = require(script.Parent.Parent.SpawnModeTimings)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Restoring = {}

function Restoring.backToPlain(self: Contract.Binding): boolean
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

function Restoring.repair(self: Contract.Binding): boolean
	self:refresh()

	if not self.recovery then
		return false
	end

	return self:_configure(self.recovery.config, "Repair spawn settings", nil, nil, true)
end

function Restoring.startOver(self: Contract.Binding): boolean
	self:refresh()
	return self.recovery ~= nil and self:backToPlain()
end

function Restoring.adoptNativeRate(self: Contract.Binding): boolean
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

function Restoring.importHint(self: Contract.Binding): string?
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

function Restoring.importLegacy(self: Contract.Binding, confirm: boolean?): boolean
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
			self.message ..= " " .. Helpers.notices(conversionIssues)
		end

		self:emit()
	end

	return applied
end

return Restoring
