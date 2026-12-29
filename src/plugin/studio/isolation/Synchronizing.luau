--!strict
-- Makes every emitter match the chosen eyes.
local Marker = require(script.Parent.Parent.IsolationMarker)
local SourceEnabled = require(script.Parent.Parent.SourceEnabled)
local EditorState = require(script.Parent.Parent.Parent.Runtime.EditorState)
local Context = require(script.Parent.Context)

local Synchronizing = {}

-- Finds out what an emitter looks like without Solo.
function Synchronizing.createBaseline(solo: Context.Context)
	local owner = solo.owner

	local function nativeEnabled(emitter: ParticleEmitter, baseline: boolean, visible: boolean): boolean
		local schema = require(script.Parent.Parent.Parent.Runtime.Schema)

		if schema.hasV2(emitter) then
			local config = schema.readV2(emitter)
			if config and not config.stream then
				return baseline
			end
		end

		return visible
	end
	solo.nativeEnabled = nativeEnabled

	local function expectedNative(emitter: ParticleEmitter, saved: Context.Saved): boolean
		local marker = Marker.read(emitter)
		if marker and marker.owner == owner then
			return if marker.expectedNative ~= nil
				then marker.expectedNative
				else nativeEnabled(emitter, saved.enabled, marker.expectedEnabled)
		end

		return saved.expectedEnabled
	end
	solo.expectedNative = expectedNative

	-- A working copy's false is temporary, not an authored edit. After it closes,
	-- compare against the current Solo underlay rather than the old stored false.
	local function captureExternal()
		for emitter, saved in solo.state.saved do
			-- An editor write to the marker can still be waiting for its signal.
			local marker = Marker.read(emitter)
			if marker and marker.owner == owner then
				saved.enabled = marker.enabled
			end

			local expected = expectedNative(emitter, saved)
			if not SourceEnabled.owns(emitter) and emitter.Enabled ~= expected then
				saved.enabled = emitter.Enabled
			end

			if emitter.Name ~= saved.expectedName then
				solo.notice = "Solo preserved an external change to " .. emitter.Name .. "."
				saved.name = emitter.Name
				saved.foreignName = true
			end
		end
	end
	solo.captureExternal = captureExternal
end

-- Creates synchronize.
function Synchronizing.create(solo: Context.Context)
	local root = solo.root
	local owner = solo.owner
	local write = solo.write

	local function applyEmitter(emitter: ParticleEmitter)
		local enabled = solo.desired(emitter)
		if enabled == nil then
			return
		end

		if not enabled then
			SourceEnabled.finish(emitter)
		end

		local saved = solo.state.saved[emitter]
		local marker = Marker.read(emitter)
		assert(
			not marker or marker.owner == owner,
			"Solo belongs to another Studio user; ask them to Restore first."
		)

		if not saved then
			local originalEnabled, originalName = EditorState.authoredEnabled(emitter), emitter.Name

			if marker then
				originalEnabled, originalName = Marker.original(emitter, marker)
			end

			saved = {
				enabled = originalEnabled,
				name = originalName,
				expectedEnabled = emitter.Enabled,
				expectedName = emitter.Name,
			}
			solo.state.saved[emitter] = saved
		end

		local underlay = solo.nativeEnabled(emitter, saved.enabled, enabled)
		saved.expectedEnabled = if SourceEnabled.owns(emitter) then false else underlay
		saved.expectedName = if saved.foreignName then emitter.Name else saved.name
		if
			solo.state.explorerNames
			and not enabled
			and not saved.foreignName
			and saved.expectedName:sub(-#Marker.suffix) ~= Marker.suffix
		then
			saved.expectedName ..= Marker.suffix
		end

		write(
			emitter,
			underlay,
			saved.expectedName,
			Marker.encode(
				owner,
				saved.enabled,
				saved.name,
				enabled,
				if solo.state.explorerNames then saved.expectedName else nil,
				saved.expectedEnabled
			)
		)

		assert(
			emitter.Enabled == saved.expectedEnabled and emitter.Name == saved.expectedName,
			"Emitter isolation write did not match readback"
		)
	end
	solo.applyEmitter = applyEmitter

	local function synchronize()
		local candidates: Context.Mask = {}

		if solo.state.global then
			for _, object in root:QueryDescendants("ParticleEmitter") do
				candidates[object :: ParticleEmitter] = true
			end
		else
			for parent in solo.state.groups do
				if parent:IsDescendantOf(root) or parent == root then
					for _, object in parent:QueryDescendants("ParticleEmitter") do
						if object:IsA("ParticleEmitter") then
							candidates[object] = true
						end
					end
				end
			end
		end

		for emitter, saved in solo.state.saved do
			if not candidates[emitter] then
				if emitter.Parent then
					write(
						emitter,
						if SourceEnabled.owns(emitter)
								or emitter.Enabled == solo.expectedNative(emitter, saved)
							then saved.enabled
							else emitter.Enabled,
						if emitter.Name == saved.expectedName then saved.name else emitter.Name,
						nil
					)
				end

				solo.state.saved[emitter] = nil
			end
		end

		for emitter in candidates do
			applyEmitter(emitter)
		end
	end
	solo.synchronize = synchronize
end

return Synchronizing
