--!strict
local Store = require(script.Parent.DocumentStore)
local Types = require(script.Parent.Parent.Shared.Types)
local Samples = require(script.Parent.Parent.editor.LifeSamples)
local ColorLighting = require(script.Parent.ColorLighting)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)

local Source = {}
Source.properties = { "Size", "Transparency", "Squash", "Color", "Brightness", "LightInfluence" }
Source.appearanceProperties = { "Texture", "FlipbookLayout" }

function Source.appearance(target: Instance): (string, number?)
	if not target:IsA("ParticleEmitter") then
		return "", nil
	end

	local columns = ({ None = 1, Grid2x2 = 2, Grid4x4 = 4, Grid8x8 = 8 })[target.FlipbookLayout.Name]
	return target.Texture, columns
end

function Source.accepts(target: Instance): boolean
	return target:IsA("ParticleEmitter")
end

function Source.capture(target: Instance): Samples.Inputs?
	if not target:IsA("ParticleEmitter") then
		return nil
	end

	local function number(sequence: NumberSequence): Types.NativeSnapshot
		local points = {}

		for _, key in sequence.Keypoints do
			table.insert(points, { t = key.Time, value = key.Value, envelope = key.Envelope })
		end

		return Store.native(points)
	end

	local model = ColorLighting.new(target)
	local colors = Gradient.points(model.original().source)

	if model.baked() then
		colors = model.appliedDisplay(colors)
	end

	return {
		Size = number(target.Size),
		Transparency = number(target.Transparency),
		Squash = number(target.Squash),
		Color = Store.colorNative(colors),
	}
end

return Source
