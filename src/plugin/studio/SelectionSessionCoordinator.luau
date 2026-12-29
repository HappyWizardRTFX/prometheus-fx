--!strict
local Target = require(script.Parent.TargetController)
local SpawnBinding = require(script.Parent.SpawnBinding)
local Temporary = require(script.Parent.TemporaryPreview)

local Coordinator = {}

function Coordinator.new(options: {
	target: Target.Controller,
	spawn: SpawnBinding.Binding,
	prepare: () -> (),
	apply: (Instance?, boolean) -> (),
})
	local target, spawn = options.target, options.spawn

	local function bind(instance: Instance?, publish: (() -> ())?): boolean
		if Temporary.is(instance) or (instance and not instance:IsDescendantOf(game)) then
			instance = nil
		end

		local picking = instance ~= target.target
		options.prepare()

		if not spawn:bind(instance) then
			return false
		end

		if publish then
			publish()
		end

		options.apply(instance, picking)
		return true
	end

	return {
		bind = bind,

		resume = function(grouped: boolean, editing: boolean, selected: Instance?, primary: Instance?)
			if not target.session and (not grouped or editing) then
				bind(if grouped then primary else selected or target.target)
			end
		end,

		releasePreview = function(): boolean
			if target.target or target.session or spawn.target then
				return bind(nil)
			end

			return false
		end,

		releaseDeleted = function(): boolean
			if not target.session or not target.session.deleted then
				return false
			end

			if not bind(nil) then
				-- A failed rollback must not keep the deleted graph session on Heartbeat.
				if not spawn.operation then
					spawn:bind(nil)
				end

				options.apply(nil, true)
			end

			return true
		end,
	}
end

return Coordinator
