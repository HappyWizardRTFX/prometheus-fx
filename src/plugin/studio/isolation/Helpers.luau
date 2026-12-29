--!strict
-- Small functions that several of these parts use.
local Context = require(script.Parent.Context)

local Helpers = {}

function Helpers.copy(state: Context.State): Context.State
	local groups, saved = {}, {}
	for parent, mask in state.groups do
		groups[parent] = table.clone(mask)
	end

	for emitter, value in state.saved do
		saved[emitter] = table.clone(value)
	end

	return {
		global = if state.global then table.clone(state.global) else nil,
		groups = groups,
		saved = saved,
		excluded = table.clone(state.excluded),
		explorerNames = state.explorerNames,
	}
end

return Helpers
