--!strict
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local Draft = require(script.Parent.TextDraft)

local Context = {}
function Context.read(binding: Binding.Binding, key: string?): Draft.Context?
	if binding.closed then
		return nil
	end

	return { owner = Draft.owner(binding), epoch = binding.epoch, revision = binding.revision, keyId = key }
end

-- The finish callback belongs only to the recording this control started.
function Context.gesture(binding: Binding.Binding, label: string)
	local token: string? = nil
	local epoch = 0

	return {
		begin = function(): boolean
			if binding.operation or not binding:begin(label) then
				return false
			end

			token = if binding.operation then binding.operation.token else nil
			epoch = binding.epoch
			return token ~= nil
		end,

		finish = function(cancel: boolean)
			local operation = binding.operation
			if binding.epoch == epoch and operation and operation.token == token then
				binding:finish(cancel)
			end

			token = nil
		end,
	}
end

return Context
