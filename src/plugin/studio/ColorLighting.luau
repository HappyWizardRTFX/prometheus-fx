--!strict
local ChangeHistory = game:GetService("ChangeHistoryService")
local Context = require(script.Parent.colorlighting.Context)
local Reading = require(script.Parent.colorlighting.Reading)
local Curves = require(script.Parent.colorlighting.Curves)
local Writing = require(script.Parent.colorlighting.Writing)
local Adopting = require(script.Parent.colorlighting.Adopting)
local Binding = require(script.Parent.colorlighting.Binding)
local Groups = require(script.Parent.colorlighting.Groups)
local Emission = require(script.Parent.colorlighting.Emission)
local LightValues = require(script.Parent.colorlighting.LightValues)
local Interface = require(script.Parent.colorlighting.Interface)
local Helpers = require(script.Parent.colorlighting.Helpers)

local Lighting = {}

type Exposure = Context.Exposure
export type EmissionGesture = Context.EmissionGesture

type Decoded = Context.Decoded

function Lighting.selectMode(emitter: Instance, mode: string): boolean
	if mode ~= "Gradient" and mode ~= "Brightness" then
		return false
	end

	Helpers.modes[emitter] = mode
	return true
end

function Lighting.validBrightnessStorage(emitter: ParticleEmitter): boolean
	local saved, invalid = Helpers.captureExposure(emitter)
	if invalid then
		return false
	end

	if not saved.curve and not saved.brightnessPayload and not saved.projection and not saved.colorMode then
		return true
	end

	return Helpers.decode(saved) ~= nil
end

function Lighting.new(emitter: ParticleEmitter)
	local light = Context.new({
		emitter = emitter,
	})

	Reading.create(light)
	Curves.create(light)
	Writing.create(light)
	Writing.createRecords(light)
	Adopting.create(light)
	Binding.create(light)
	Groups.create(light)
	Emission.create(light)
	LightValues.create(light)
	return Interface.create(light)
end

export type Controller = typeof(Lighting.new(nil :: any))

-- A Properties edit belongs to its emitter even when the editor selects another.
function Lighting.nativeObserver()
	type Pending = { model: Controller, recording: boolean, previousHead: string? }

	local pending: { [ParticleEmitter]: Pending } = {}
	local adopted: { [ParticleEmitter]: boolean } = setmetatable({}, { __mode = "k" }) :: any
	local selected: ParticleEmitter? = nil
	local selectedModel: Controller? = nil
	local brightness: RBXScriptConnection? = nil
	local closed, queued = false, false
	local appendHead: string? = nil
	local function schedule()
		if closed or queued or next(pending) == nil then
			return
		end

		queued = true
		task.defer(function()
			queued = false

			if closed or ChangeHistory:IsRecordingInProgress() then
				return
			end

			local head = appendHead
			appendHead = nil
			local canUndo, currentHead = ChangeHistory:GetCanUndo()

			for emitter, entry in pending do
				pending[emitter] = nil

				local receipt = if canUndo
						and entry.recording
						and currentHead ~= entry.previousHead
					then currentHead
					else head
				local ok, changed = pcall(entry.model.adoptNativeBrightness, receipt)
				if ok and changed then
					adopted[emitter] = true
				end
			end
		end)
	end

	local function enqueue(emitter: ParticleEmitter, model: Controller)
		local recording = ChangeHistory:IsRecordingInProgress()
		if not pending[emitter] or recording then
			local canUndo, head = ChangeHistory:GetCanUndo()
			pending[emitter] =
				{ model = model, recording = recording, previousHead = if canUndo then head else nil }
		end

		schedule()
	end

	local function replayed(name: string)
		appendHead = nil

		if name:sub(1, #Helpers.adoptionPrefix) == Helpers.adoptionPrefix then
			return
		end

		if selected and selectedModel then
			enqueue(selected, selectedModel)
		end

		for emitter in adopted do
			if emitter ~= selected and emitter:IsDescendantOf(game) then
				local entry = pending[emitter]
				local model = if entry then entry.model else Lighting.new(emitter)
				if model.needsBrightnessReconciliation() then
					enqueue(emitter, model)
				end
			end
		end
	end

	local finished = ChangeHistory.OnRecordingFinished:Connect(function(name, _, _, operation)
		if
			operation == Enum.FinishRecordingOperation.Commit
			and next(pending)
			and name:sub(1, #Helpers.adoptionPrefix) ~= Helpers.adoptionPrefix
		then
			appendHead = name
		end

		schedule()
	end)

	local undo = ChangeHistory.OnUndo:Connect(replayed)
	local redo = ChangeHistory.OnRedo:Connect(replayed)

	local function bind(emitter: ParticleEmitter?, model: Controller?)
		if brightness then
			brightness:Disconnect()
			brightness = nil
		end

		-- Deferred delivery can leave a native write unseen by the old signal.
		if
			selected
			and selectedModel
			and selected:IsDescendantOf(game)
			and selectedModel.needsBrightnessReconciliation()
		then
			enqueue(selected, selectedModel)
		end

		selected, selectedModel = emitter, model

		if emitter and model then
			if model.needsBrightnessReconciliation() then
				enqueue(emitter, model)
			end

			brightness = emitter:GetPropertyChangedSignal("Brightness"):Connect(function()
				model.nativeBrightnessChanged()
				enqueue(emitter, model)
			end)
		end
	end

	return {
		bind = bind,

		close = function()
			closed = true

			if brightness then
				brightness:Disconnect()
			end

			finished:Disconnect()
			undo:Disconnect()
			redo:Disconnect()
			table.clear(pending)
			table.clear(adopted)
			selected, selectedModel = nil, nil
		end,
	}
end

Lighting.mode = Helpers.readMode

return Lighting
