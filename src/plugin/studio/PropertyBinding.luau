--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Store = require(script.Parent.DocumentStore)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Metadata = require(script.Parent.AuthoringMetadata)

local Binding = {}

function Binding.points(snapshot: Types.NativeSnapshot): { Types.NativePoint }?
	if snapshot.backend ~= "NativeNumberSequence" then
		return nil
	end

	local raw = snapshot.points
	assert(#raw >= 2 and #raw <= 20, "Invalid numeric native snapshot")
	local points = {}

	for _, p in raw do
		table.insert(points, table.clone(p))
	end

	return points
end

function Binding.new(instance: Instance, definition: Types.PropertyDefinition): Session.PropertyBinding
	assert(instance:IsA(definition.className), "Incompatible target class")
	local target = instance :: any -- Property names are checked by the manual registry and API audit.
	local graphPoints = Binding.points
	local colorBackend = definition.backends[1] == "NativeColorSequence"

	local function writeColor(points: { Types.ColorPoint })
		local native = {}

		for _, p in points do
			table.insert(native, ColorSequenceKeypoint.new(p.t, Color3.new(p.r, p.g, p.b)))
		end

		local expected = ColorSequence.new(native)
		target[definition.property] = expected
		assert(target[definition.property] == expected, "Curve changed during write")
	end

	local function writePoints(points: { Types.NativePoint })
		local native = {}

		for _, p in points do
			table.insert(native, NumberSequenceKeypoint.new(p.t, p.value, p.envelope))
		end

		local expected = NumberSequence.new(native)
		target[definition.property] = expected
		assert(target[definition.property] == expected, "Curve changed during write")
	end

	local function read(): Session.Snapshot
		local points = {}
		local colors = {}

		for _, k in target[definition.property].Keypoints do
			if colorBackend then
				table.insert(colors, { t = k.Time, r = k.Value.R, g = k.Value.G, b = k.Value.B })
			else
				table.insert(points, { t = k.Time, value = k.Value, envelope = k.Envelope })
			end
		end

		local metadata, invalidMetadata = Metadata.read(instance, definition)

		return {
			native = if colorBackend then Store.colorNative(colors) else Store.native(points),
			metadata = metadata,
			invalidMetadata = invalidMetadata,
		}
	end

	return {
		read = read,

		alive = function()
			return instance:IsDescendantOf(game)
		end,

		importNative = function(snapshot)
			if colorBackend then
				return Gradient.document(snapshot.colorPoints or {}, definition, Store.id)
			end

			return Store.import(assert(graphPoints(snapshot), "Unsupported native snapshot"), definition)
		end,

		writeArtifact = function(artifact)
			if colorBackend then
				assert(
					artifact.backend == "NativeColorSequence" and artifact.colorPoints,
					"Unsupported color artifact"
				)

				writeColor(artifact.colorPoints :: { Types.ColorPoint })
				return
			end

			assert(
				artifact.backend == "NativeNumberSequence" and artifact.points,
				"Unsupported compiled artifact"
			)

			writePoints(artifact.points :: { Types.NativePoint })
		end,

		writeSnapshot = function(snapshot)
			if colorBackend then
				writeColor(snapshot.colorPoints or {})
				return
			end

			local points = assert(graphPoints(snapshot), "Unsupported rollback snapshot")
			writePoints(points)
		end,

		writeMetadata = function(value)
			Metadata.write(instance, definition, value)
		end,

		observe = function(callback)
			local active, queued = true, false

			local function changed()
				if queued or not active then
					return
				end

				queued = true
				task.defer(function()
					queued = false

					if active then
						callback()
					end
				end)
			end

			local stopMetadata = Metadata.observe(instance, definition, changed)
			local connections = {
				instance:GetPropertyChangedSignal(definition.property):Connect(changed),
				instance.AncestryChanged:Connect(changed),
				instance.Destroying:Connect(changed),
			}

			return function()
				active = false
				stopMetadata()

				for _, c in connections do
					c:Disconnect()
				end
			end
		end,
	}
end

return Binding
