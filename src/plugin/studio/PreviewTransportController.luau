--!strict
local RunService = game:GetService("RunService")
local StudioInput = game:GetService("UserInputService")
local Scope = require(script.Parent.Parent.ui.Scope)
local SpawnBinding = require(script.Parent.SpawnBinding)
local SpawnPreview = require(script.Parent.SpawnPreview)

local Transport = {}

function Transport.new(options: {
	scope: Scope.Scope,
	binding: SpawnBinding.Binding,
	preview: SpawnPreview.Preview,
	visible: () -> boolean,
	grouped: () -> boolean,
	groupRoots: () -> { Instance },
	playbackMembers: () -> { ParticleEmitter },
	groupMembers: () -> { ParticleEmitter },
	cancelAction: () -> (),
})
	local scope, binding, preview = options.scope, options.binding, options.preview

	-- Losing dock focus can move input to the viewport within the same Studio window.
	scope:track(StudioInput.WindowFocusReleased:Connect(function()
		preview:setEditFocused(false)
	end))

	scope:track(StudioInput.WindowFocused:Connect(function()
		preview:setEditFocused(true)
	end))

	local liveRevision = binding.revision
	local function update(dt: number, advance: boolean?)
		local visible, running = options.visible(), RunService:IsRunning()
		if not visible or running then
			binding:clearNativeMute()
		end

		if binding.revision ~= liveRevision then
			liveRevision = binding.revision

			if visible and not running and binding.target then
				-- Chance, rate and mode drags show at once without a new Emit.
				preview:liveEdit(binding.target)
			end
		end

		preview:update(
			binding.target,
			visible,
			preview.live,
			binding.commitRevision,
			running,
			dt,
			advance == true
		)
	end

	local function stop()
		options.cancelAction()
		preview:stop()
	end

	local function currentLoop(): boolean
		-- An open editor can keep its target when Explorer is empty.
		-- Only the displayed layers contribute to its Loop button.
		if not options.grouped() then
			return binding.target ~= nil and preview:replayingFor(binding.target)
		end

		if preview:canStop() then
			for _, member in options.playbackMembers() do
				if preview:replayingFor(member) then
					return true
				end
			end
		end

		return false
	end

	local function setCurrentLoop(value: boolean): boolean
		preview:setEditFocused(true)

		if options.grouped() then
			if value then
				return preview:replayExplicit(true, options.groupRoots(), "Selection")
			end

			-- A group may include several independently started players.
			for _, member in options.playbackMembers() do
				if preview:replayingFor(member) and not preview:setLayerReplay(member, false) then
					return false
				end
			end

			return true
		end

		local target = binding.target

		-- Stop releases all players but keeps the last panel scope until a rebind or Single Emit.
		local resumeParent = value and preview.suspended and preview.group and preview.target == target
		return if target and not resumeParent
			then preview:setLayerReplay(target, value)
			else preview:replayExplicit(value)
	end

	-- Single settings refresh in update(). Only an explicit Loop can take
	-- the new group values. A one-shot keeps its original player.
	local function committed(edited: ParticleEmitter?)
		if not preview:ownsExplicit() or (not edited and not options.grouped()) then
			return
		end

		if edited then
			preview:refreshGroup({ [edited] = true })
		else
			local sources = {}

			for _, member in options.groupMembers() do
				sources[member] = true
			end

			preview:refreshGroup(sources)
		end
	end

	return {
		committed = committed,
		update = update,
		stop = stop,
		groupRoots = options.groupRoots,
		setCurrentLoop = setCurrentLoop,
		currentLoop = currentLoop,
	}
end

return Transport
