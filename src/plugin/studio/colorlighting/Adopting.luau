--!strict
-- Takes over a Brightness that somebody else changed.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Definitions = require(script.Parent.Parent.Parent.Shared.PropertyDefinitions)
local Color = require(script.Parent.Parent.Parent.Shared.compile.NativeColorSequence)
local Store = require(script.Parent.Parent.DocumentStore)
local Storage = require(script.Parent.Parent.BrightnessStorage)
local ActionHistory = require(script.Parent.Parent.ActionHistory)
local HttpService = game:GetService("HttpService")
local ChangeHistory = game:GetService("ChangeHistoryService")
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Adopting = {}

-- Creates the functions that take over a change.
function Adopting.create(light: Context.Context)
	local emitter = light.emitter
	local dataOf = light.dataOf
	local scalarReplaced = light.scalarReplaced
	local capture = light.capture
	local appendPacked = light.appendPacked
	local nativeProjection = light.nativeProjection

	local function adoptNativeBrightness(appendTo: string?): boolean
		if not emitter:IsDescendantOf(game) then
			return false
		end

		local before, invalid = capture()
		local data = if invalid then nil else dataOf(before)
		if not data or not scalarReplaced(before, data) then
			return false
		end

		local state = assert(data.state, "Missing native projection")
		local original = light.gradient(before)
		local after = table.clone(before)
		local changes: { Context.Change } = {}

		if state.color == before.color and state.active then
			local artifact = Color.compile(original, Definitions.Color, 0)
			if not artifact.colorPoints then
				return false
			end

			after.color = Helpers.sequence(artifact.colorPoints)
			table.insert(changes, { field = "color", value = after.color })
		end

		local stored, reason = Store.encode(original, light.nativeSnapshot(after.color), Definitions.Color)
		assert(stored, reason)

		appendPacked(changes, before, {
			mode = Helpers.readMode(emitter),
			gradient = stored,
			state = nativeProjection(after),
		})

		local canUndo, head = ChangeHistory:GetCanUndo()
		local append = appendTo ~= nil and canUndo and head == appendTo
		local name = if append
			then appendTo :: string
			else Helpers.adoptionPrefix .. HttpService:GenerateGUID(false)
		local began, token =
			pcall(ChangeHistory.TryBeginRecording, ChangeHistory, name, "PFX: Reconcile native Brightness")
		if not began or not token then
			return false
		end

		local ok, problem = pcall(light.apply, before, changes)
		local finished, finishProblem = pcall(function()
			ActionHistory.finishRecording(
				token,
				if ok and append
					then Enum.FinishRecordingOperation.Append
					else Enum.FinishRecordingOperation.Commit
			)

			return true
		end)

		if not ok then
			error(problem, 0)
		end

		if not finished then
			error(finishProblem, 0)
		end

		return true
	end
	light.adoptNativeBrightness = adoptNativeBrightness

	local function nativeBrightnessChanged()
		local failed = light.rejectedPreview
		if failed and emitter.Brightness ~= failed.brightness then
			light.rejectedPreview = nil
		end
	end
	light.nativeBrightnessChanged = nativeBrightnessChanged

	local function compoundMetadata(
		scalar: boolean,
		encoded: string,
		start: Context.Exposure,
		before: Context.Exposure,
		artifact: Types.CompiledArtifact?,
		pending: boolean
	): { Context.Change }
		local data = assert(dataOf(start), "Invalid Color authoring storage")
		local state = data.state
		local ownsBrightness = state ~= nil and state.brightness == start.brightness

		local accepted = artifact ~= nil
			and artifact.brightness == before.brightness
			and artifact.colorPoints ~= nil
			and Helpers.sequence(artifact.colorPoints) == before.color

		local legacy = not data.packed
			and (
				start.curve ~= nil
				or start.projection ~= nil
				or start.colorMode ~= nil
				or start.gradient ~= nil
			)

		if not data.packed and ((not scalar and not accepted) or (pending and legacy)) then
			return { { field = if scalar then "curve" else "gradient", value = encoded } }
		end

		local record: Storage.Record = {
			mode = Helpers.readMode(emitter),
			curve = if scalar then encoded else data.curveWire,
			gradient = if scalar then light.gradientWire(start, data) else encoded,
			state = state,
		}

		if accepted then
			record.state = Helpers.projection(
				before,
				if state and ownsBrightness then state.baseBrightness else start.brightness,
				nil,
				true
			)
		elseif not scalar and not pending and scalarReplaced(start, data) then
			record.curve = nil
			record.state = nativeProjection(before)
		elseif not scalar and not pending and state and (not state.active or not data.curve) then
			local updated = table.clone(state)
			updated.color, updated.brightness = before.color, before.brightness
			updated.baseBrightness = before.brightness
			updated.bakedColor, updated.bakedBrightness = nil, nil
			record.state = updated
		end

		local changes: { Context.Change } = {}
		appendPacked(changes, before, record)
		return changes
	end
	light.compoundMetadata = compoundMetadata

	local function needsBrightnessReconciliation(): boolean
		local before, invalid = capture()
		local data = if invalid then nil else dataOf(before)
		return data ~= nil and scalarReplaced(before, data)
	end
	light.needsBrightnessReconciliation = needsBrightnessReconciliation
end

return Adopting
