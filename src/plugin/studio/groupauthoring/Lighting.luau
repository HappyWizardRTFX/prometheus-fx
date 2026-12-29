--!strict
-- Changes the light values of all emitters.
local ErrorText = require(script.Parent.Parent.Parent.Shared.ErrorText)
local Definitions = require(script.Parent.Parent.Parent.Shared.PropertyDefinitions)
local ColorLighting = require(script.Parent.Parent.ColorLighting)
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local Batch = require(script.Parent.Parent.BatchEdit)
local RunService = game:GetService("RunService")
local Overrides = require(script.Parent.Parent.TextureOverrides)
local Contract = require(script.Parent.Contract)
local Members = require(script.Parent.Members)
local Skipping = require(script.Parent.Skipping)
local Helpers = require(script.Parent.Helpers)

local Lighting = {}

function Lighting.lightingRoster(members: { ParticleEmitter }, primary: ParticleEmitter?): Contract.Roster
	return Members.describe(members, primary, nil, function(entry)
		local model = ColorLighting.new(entry.emitter)
		local _, exposure, reason = model.groupDocument(Definitions.Color)
		entry.lighting, entry.exposure, entry.blocked = model, exposure, reason
	end)
end

function Lighting.applyLighting(
	roster: Contract.Roster,
	name: string,
	value: number,
	current: () -> boolean,
	label: string?
): (boolean, string?)
	local ok, problem = pcall(function()
		local plans: { Batch.Plan } = {}
		local skipped: { string } = {}

		for _, member in roster.eligible do
			local emitter = member.emitter
			local blocked = Skipping.skippedMember(member, nil)
			if blocked or not ColorLighting.validBrightnessStorage(emitter) then
				table.insert(skipped, member.label .. " (" .. (blocked or "invalid authoring storage") .. ")")
				continue
			end

			local model = assert(member.lighting, "Missing group lighting target")
			local before = assert(member.exposure, "Missing group lighting exposure")
			local plan = model.groupLighting(before, name, value)
			local guard = plan.guard
			plan.guard = function()
				return guard() and Members.blocked(emitter) == nil
			end

			table.insert(plans, plan)
		end

		local count, failure = Batch.apply(
			plans,
			label or (if name == "LightEmission" then "Light emission" else "Light influence"),
			current
		)
		assert(count, failure)

		return Skipping.skippedNotice(skipped)
	end)

	return ok, if ok then problem else ErrorText.clean(problem)
end

function Lighting.beginEmission(
	roster: Contract.Roster,
	current: () -> boolean,
	preview: (ParticleEmitter) -> boolean,
	completed: (boolean, string?) -> ()
): ColorLighting.EmissionGesture?
	if not current() or #roster.eligible == 0 then
		return nil
	end

	local value: number? = nil
	local dirty, active = false, true
	local copies: { [ParticleEmitter]: ParticleEmitter } = {}
	local owned: Temporary.Owned = {}
	local nextEmit = 0

	local candidates: { Contract.Member } = if roster.size > Helpers.previewLimit
		then (if roster.lead then { roster.lead } else {})
		else roster.eligible

	local heartbeat = RunService.Heartbeat:Connect(function()
		local latest = value
		if not active or not dirty or latest == nil or not current() then
			return
		end

		dirty = false
		local now = os.clock()
		local emit = now >= nextEmit
		if emit then
			nextEmit = now + 0.12
		end

		for _, member in candidates do
			local emitter = member.emitter
			if emitter.Parent == member.parent and preview(emitter) then
				local copy = copies[emitter]
				if not copy then
					local ok, made = pcall(Helpers.previewCopy, emitter, owned)
					if ok and made then
						copies[emitter], copy = made, made
					end
				end

				if copy then
					Overrides.appearance(emitter, copy)
					copy.LightEmission = latest

					if emit then
						copy:Emit(1)
					end
				end
			end
		end
	end)

	return {
		move = function(valueToApply)
			if not active or not (valueToApply >= 0 and valueToApply <= 1) then
				return false
			end

			value, dirty = valueToApply, true
			return true
		end,

		finish = function(cancel)
			if not active then
				return
			end

			active = false
			heartbeat:Disconnect()
			Helpers.retirePreviews(owned)

			local ok, problem = true, nil
			local latest = value
			if not cancel and current() and latest ~= nil then
				ok, problem = Lighting.applyLighting(roster, "LightEmission", latest, current)
			end

			completed(ok, problem)
		end,
	}
end

return Lighting
