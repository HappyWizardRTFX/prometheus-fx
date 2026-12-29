--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Need = {}
function Need.read(target: Instance?): (boolean, number?, number?)
	if not target or not target:IsA("ParticleEmitter") then
		return false, nil, nil
	end

	local controlled = target:GetAttribute("RTFXSpawn") ~= nil or Schema.hasV2(target)

	if target:HasTag(Schema.tag) or target:HasTag(Schema.legacyTag) then
		return controlled, nil, nil
	end

	local burst, stream = target:HasTag(Schema.burstTag), target:HasTag(Schema.durationTag)
	local portable = not controlled or ((burst or stream) and Schema.readRuntime(target) ~= nil)
	if not portable then
		return controlled, nil, nil
	end

	local count, duration = target:GetAttribute("EmitCount"), target:GetAttribute("EmitDuration")
	local nativeCount = if (burst or not controlled)
			and type(count) == "number"
			and count > 0
			and count < math.huge
		then count
		else nil

	local nativeDuration = if (stream or not controlled)
			and type(duration) == "number"
			and duration > 0
			and duration < math.huge
		then duration
		else nil

	return controlled and not (nativeCount or nativeDuration), nativeCount, nativeDuration
end

return Need
