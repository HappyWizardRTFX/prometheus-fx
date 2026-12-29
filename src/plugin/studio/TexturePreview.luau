--!strict
local History = game:GetService("ChangeHistoryService")
local RunService = game:GetService("RunService")
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Temporary = require(script.Parent.TemporaryPreview)
local TemporaryEmitter = require(script.Parent.TemporaryEmitter)
local Overrides = require(script.Parent.TextureOverrides)
local Flipbook = require(script.Parent.FlipbookProperties)
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Preview = { temporary = Temporary.is }
function Preview.trying(source: Instance?): boolean
	return source ~= nil and Overrides.copy(source :: ParticleEmitter) ~= nil
end

export type Texture = string | Content
type Session = { copy: TemporaryEmitter.Copy, texture: Texture, modifier: number, flipbook: Flipbook.Patch? }

function Preview.new(isolated: () -> (boolean, string?), changed: (string) -> (), _legacyOptions: any?)
	local sessions: { [ParticleEmitter]: Session } = {}
	local heartbeat: RBXScriptConnection? = nil
	local focus: ParticleEmitter? = nil
	local labelVisible = true
	local lastRetirementMessage: string? = nil

	local function stop(source: ParticleEmitter): (boolean, string?)
		local session = sessions[source]
		if session then
			local copy = session.copy
			local clean = pcall(copy.close)
			if not clean then
				return false, "Move the added objects out of the temporary copy, then try again."
			end

			Overrides.release(source, copy.emitter)

			if source.LocalTransparencyModifier == 1 then
				source.LocalTransparencyModifier = session.modifier
			end

			sessions[source] = nil
		end

		if heartbeat and not next(sessions) then
			heartbeat:Disconnect()
			heartbeat = nil
		end

		return true, nil
	end

	local function restore(filter: { Instance }?, texture: Texture?): (boolean, string?)
		local allClean, issue = true, nil :: string?

		for source, session in sessions do
			if (not filter or table.find(filter, source)) and (not texture or texture == session.texture) then
				local ok, why = stop(source)
				if not ok then
					allClean, issue = false, why
				end
			end
		end

		return allClean, issue
	end

	local function update()
		local safe = isolated()
		local message: string? = nil

		for source, session in sessions do
			local ok, live = false, false

			if safe and not Temporary.is(source) then
				ok, live = pcall(session.copy.sync)
			end

			if not ok or not live then
				local clean, why = stop(source)
				message = if clean then "Try on ended for an unavailable emitter." else why
			elseif source.LocalTransparencyModifier ~= 1 then
				-- Preserve a newer local visibility setting while the overlay owns the mask.
				session.modifier = source.LocalTransparencyModifier
				session.copy.emitter.LocalTransparencyModifier = session.modifier
				source.LocalTransparencyModifier = 1
			end
		end

		if message and message ~= lastRetirementMessage then
			changed(message)
		end

		lastRetirementMessage = message
	end

	local function validate(target: Instance?): (boolean, string?)
		if
			not target
			or not target:IsA("ParticleEmitter")
			or not target:IsDescendantOf(workspace)
			or Temporary.is(target)
		then
			return false, "Select a working emitter in Workspace."
		end

		local parent = target.Parent
		if not parent or not (parent:IsA("Attachment") or Schema.isPartContainer(parent)) then
			return false, "The emitter needs a Part or Attachment."
		end

		if Overrides.copy(target) and not sessions[target] then
			return false, "Another texture preview owns this emitter."
		end

		return true, nil
	end

	local function start(target: Instance?, texture: Texture, patch: Flipbook.Patch?): (boolean, string)
		local safe, issue = isolated()
		if not safe then
			return false, issue or "Temporary preview is unavailable here."
		end

		local valid, reason = validate(target)
		if not valid then
			return false, reason or "Select a working emitter."
		end

		if History:IsRecordingInProgress() then
			return false, "Finish the current Studio edit, then try on again."
		end

		local source = target :: ParticleEmitter
		local session = sessions[source]
		if session then
			session.copy.emitter.TextureContent = if type(texture) == "string"
				then Content.fromUri(texture)
				else texture
			session.texture, session.flipbook = texture, patch
			Overrides.update(source, session.copy.emitter, patch)
			session.copy.setFlipbook(patch)
		else
			local carrier = source.Parent :: Instance
			local made, result = pcall(TemporaryEmitter.new, source, {
				texture = texture,
				flipbook = patch,
				containerName = "Prometheus FX Temporary Texture Preview",
				emitterSuffix = " (temporary texture)",
				labelText = "Trying on texture",

				preferredParent = function(child: Instance): Instance?
					return if child == source
							and carrier:IsDescendantOf(workspace)
							and not carrier:IsDescendantOf(child)
							and not Temporary.is(carrier)
						then carrier
						else nil
				end,
			})

			if not made then
				return false, "Temporary preview failed: " .. ErrorText.clean(result)
			end

			local copy = result :: TemporaryEmitter.Copy
			local modifier = source.LocalTransparencyModifier
			copy.emitter.LocalTransparencyModifier = modifier
			sessions[source] = { copy = copy, texture = texture, modifier = modifier, flipbook = patch }
			Overrides.bind(source, copy.emitter, patch)
			source.LocalTransparencyModifier = 1

			local label = copy.container:FindFirstChild("TemporaryLabel", true)
			local caption = if label then label:FindFirstChildOfClass("TextLabel") else nil
			if label and label:IsA("BillboardGui") and caption then
				label.Size = UDim2.fromOffset(136, 18)
				caption.BackgroundTransparency, caption.TextSize, caption.TextTransparency = 0.6, 10, 0.25
			end

			copy.setLabelVisible(labelVisible)

			if not heartbeat then
				heartbeat = RunService.Heartbeat:Connect(update)
			end
		end

		focus = source
		return true, "Trying on in place."
	end

	local function selected(target: Instance?): Session?
		local source = target or focus
		return if source then sessions[source :: ParticleEmitter] else nil
	end

	return {
		start = start,
		validate = validate,
		restore = restore,

		close = function()
			if heartbeat then
				heartbeat:Disconnect()
				heartbeat = nil
			end

			local clean = true

			for source, session in sessions do
				local retired = pcall(session.copy.close)
				local released = pcall(Overrides.release, source, session.copy.emitter)

				local restored = pcall(function()
					if source.LocalTransparencyModifier == 1 then
						source.LocalTransparencyModifier = session.modifier
					end
				end)
				clean = clean and retired and released and restored
			end

			table.clear(sessions)
			focus = nil
			return clean, if clean then nil else "Temporary texture preview cleanup was incomplete."
		end,

		focus = function(target: Instance?)
			focus = target :: ParticleEmitter?
		end,

		setLabelVisible = function(value: boolean)
			labelVisible = value

			for _, session in sessions do
				session.copy.setLabelVisible(value)
			end
		end,

		getCopy = function(target: Instance?): ParticleEmitter?
			local session = selected(target)
			return if session then session.copy.emitter else nil
		end,

		texture = function(target: Instance?): Texture?
			local session = selected(target)
			return if session then session.texture else nil
		end,

		flipbook = function(target: Instance?): Flipbook.Patch?
			local session = selected(target)
			return if session then session.flipbook else nil
		end,

		setFlipbook = function(texture: Texture, patch: Flipbook.Patch?)
			for source, session in sessions do
				if session.texture == texture then
					session.flipbook = patch
					Overrides.update(source, session.copy.emitter, patch)
					session.copy.setFlipbook(patch)
				end
			end
		end,

		getContainer = function(target: Instance?): Folder?
			local session = selected(target)
			return if session then session.copy.container else nil
		end,

		connected = function()
			return if heartbeat and heartbeat.Connected then 1 else 0
		end,
	}
end

return Preview
