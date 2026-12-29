--!strict
local Context = {}

local Temporary = require(script.Parent.TemporaryPreview)

function Context.relevant(selected: { Instance }): boolean
	if #selected == 0 then
		return true
	end

	for _, object in selected do
		if Temporary.is(object) then
			continue
		end

		if object == workspace or object:IsDescendantOf(workspace) or object:IsA("ParticleEmitter") then
			return true
		end
	end

	return false
end

return Context
