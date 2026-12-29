--!strict
-- What the curve editor reads and writes.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Definitions = require(script.Parent.Parent.Parent.Shared.PropertyDefinitions)
local Gradient = require(script.Parent.Parent.Parent.Shared.curves.ColorGradient)
local Compiler = require(script.Parent.Parent.Parent.Shared.compile.ColorBrightness)
local Color = require(script.Parent.Parent.Parent.Shared.compile.NativeColorSequence)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Metadata = require(script.Parent.Parent.AuthoringMetadata)
local Store = require(script.Parent.Parent.DocumentStore)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Binding = {}

-- Creates bind.
function Binding.create(light: Context.Context)
	local emitter = light.emitter
	local dataOf = light.dataOf
	local scalarReplaced = light.scalarReplaced
	local capture = light.capture
	local apply = light.apply

	local function bind(definition: Types.PropertyDefinition): Session.PropertyBinding
		local scalar = definition.id == Definitions.Brightness.id
		local colorDefinition: Types.PropertyDefinition

		if scalar then
			colorDefinition = table.clone(Definitions.Color)
			colorDefinition.absoluteTolerance = definition.absoluteTolerance
		else
			colorDefinition = definition
		end

		return {
			read = function()
				local current, invalid = capture()
				local data = dataOf(current)

				return {
					native = if scalar
						then light.nativeBrightness(current.brightness)
						else light.nativeSnapshot(current.color),
					metadata = if data then (if scalar then data.curveWire else data.gradientWire) else nil,
					invalidMetadata = invalid or data == nil,
					exposure = current,
				}
			end,

			alive = function()
				return emitter:IsDescendantOf(game)
			end,

			writable = function()
				return not scalar or emitter.LightInfluence == 0
			end,

			validateEdit = if scalar
				then function(doc)
					local _, problem = Compiler.nativePeak(doc.source.channels.value)
					return problem
				end
				else nil,
			importNative = function(native)
				return if scalar
					then Helpers.flatCurve(definition, native)
					else Gradient.document(native.colorPoints or {}, definition, Store.id)
			end,

			keepAuthored = function(saved)
				local exposure = assert(saved.exposure, "Missing Color authoring exposure")
				local data = dataOf(exposure)

				if scalar then
					return not scalarReplaced(exposure, data)
				end

				local state = data and data.state
				return if state then exposure.color == state.color else nil
			end,

			compileDocument = function(doc, revision, basis, checkpoint)
				local saved = assert(basis.exposure, "Missing Color compilation baseline")
				local data = dataOf(saved)
				local state = data and data.state
				if
					scalar
					or (
						data
						and data.curve
						and state
						and state.active
						and saved.influence == 0
						and not scalarReplaced(saved, data)
					)
				then
					local colors = if scalar then light.gradient(saved) else doc
					local brightness = if scalar
						then doc
						else light.authorCurve(Definitions.Brightness, saved)

					return Compiler.compile(
						colors.source,
						brightness.source.channels.value,
						colorDefinition,
						revision,
						checkpoint
					)
				end

				return Color.compile(doc, colorDefinition, revision)
			end,

			writeArtifact = function(artifact)
				local before = capture()
				local compiled = assert(artifact.colorPoints, "Missing fitted Color keypoints")
				local changes: { Context.Change } =
					{ { field = "color", value = Helpers.sequence(compiled) } }

				if artifact.brightness then
					assert(before.influence == 0, "Brightness curve needs Light influence 0")
					table.insert(changes, { field = "brightness", value = artifact.brightness })
				end

				apply(before, changes)
			end,

			writeSnapshot = function(native)
				if not scalar then
					local recorded = assert(native.colorPoints, "Missing recorded Color keypoints")
					apply(capture(), { { field = "color", value = Helpers.sequence(recorded) } })
				end
			end,

			writeMetadata = function(value)
				apply(capture(), { { field = if scalar then "curve" else "gradient", value = value } })
			end,

			writeCompoundMetadata = function(encoded, baseline, snapshot, artifact, pending)
				local before = assert(snapshot.exposure, "Missing native pair after baking")
				local start = assert(baseline.exposure, "Missing native pair before editing")
				apply(before, light.compoundMetadata(scalar, encoded, start, before, artifact, pending))
			end,

			rollback = function(before, owned)
				local baseline = assert(before.exposure, "Missing Color rollback baseline")
				local expected = assert(owned.exposure, "Missing owned Color rollback state")
				local live = capture()

				light.restore(baseline, expected, light.fields)

				if live.brightness ~= expected.brightness then
					-- A writer reacting inside our failed preview already owns
					-- its scalar. Preserve the exact pair left by the rollback.
					light.rejectedPreview = capture()
				end
			end,

			observe = function(callback)
				local active, queued = true, false

				local function change()
					if queued or not active then
						return
					end

					queued = true
					task.defer(function()
						queued = false

						if active then
							local owned = light.emissionOwner
							if owned then
								local live, invalid = capture()
								if not invalid and light.samePair(live, owned) then
									return
								end
							end

							callback()
						end
					end)
				end

				-- The Color metadata observer also watches all carrier attributes.
				local stop = Metadata.observe(emitter, Definitions.Color, change)
				local connections =
					{ emitter.AncestryChanged:Connect(change), emitter.Destroying:Connect(change) }

				for _, name in { "Color", "Brightness", "LightInfluence", "LightEmission" } do
					table.insert(connections, emitter:GetPropertyChangedSignal(name):Connect(change))
				end

				for _, name in
					{
						Helpers.curveAttribute,
						Helpers.projectionAttribute,
						Helpers.modeAttribute,
						Helpers.payloadDefinition.attribute,
					}
				do
					table.insert(connections, emitter:GetAttributeChangedSignal(name):Connect(change))
				end

				return function()
					active = false
					stop()

					for _, connection in connections do
						connection:Disconnect()
					end
				end
			end,
		}
	end
	light.bind = bind
end

return Binding
