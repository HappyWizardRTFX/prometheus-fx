--!strict
-- Reads the saved and the native color.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Definitions = require(script.Parent.Parent.Parent.Shared.PropertyDefinitions)
local Gradient = require(script.Parent.Parent.Parent.Shared.curves.ColorGradient)
local Store = require(script.Parent.Parent.DocumentStore)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)

local Reading = {}

-- Creates the functions that read.
function Reading.create(light: Context.Context)
	local lastStorage: Context.Exposure? = nil
	local decoded: Context.Decoded? = nil
	local function dataOf(saved: Context.Exposure): Context.Decoded?
		local last = lastStorage
		if
			not last
			or last.curve ~= saved.curve
			or last.brightnessPayload ~= saved.brightnessPayload
			or last.gradient ~= saved.gradient
			or last.projection ~= saved.projection
			or last.colorMode ~= saved.colorMode
		then
			lastStorage, decoded = saved, Helpers.decode(saved)
		end

		return decoded
	end
	light.dataOf = dataOf

	local lastNative: ColorSequence? = nil
	local lastGradient: Types.Document? = nil
	local lastSnapshot: Types.NativeSnapshot? = nil
	local function nativeSnapshot(color: ColorSequence): Types.NativeSnapshot
		local saved = lastSnapshot
		if lastNative == color and saved then
			return saved
		end

		local snapshot = Store.colorNative(Helpers.points(color))
		lastNative, lastSnapshot, lastGradient = color, snapshot, nil
		return snapshot
	end
	light.nativeSnapshot = nativeSnapshot

	local function nativeGradient(color: ColorSequence): Types.Document
		local snapshot = nativeSnapshot(color)
		local saved = lastGradient
		if saved then
			return saved
		end

		local keys = assert(snapshot.colorPoints, "Missing native Color points")
		local doc = Gradient.document(keys, Definitions.Color, Store.id)
		lastGradient = doc

		return doc
	end

	local function gradient(exposure: Context.Exposure): Types.Document
		local data = dataOf(exposure)
		if data and data.gradient then
			local state = data.state
			if state then
				if state.color == exposure.color then
					return data.gradient
				end
			else
				if data.original and Store.sameNative(data.original, nativeSnapshot(exposure.color)) then
					return data.gradient
				end
			end
		end

		return nativeGradient(exposure.color)
	end
	light.gradient = gradient

	local lastBrightness: number? = nil
	local lastScalar: Types.NativeSnapshot? = nil
	local function nativeBrightness(value: number): Types.NativeSnapshot
		local snapshot = lastScalar
		if lastBrightness == value and snapshot then
			return snapshot
		end

		local fresh =
			Store.native({ { t = 0, value = value, envelope = 0 }, { t = 1, value = value, envelope = 0 } })
		lastBrightness, lastScalar = value, fresh

		return fresh
	end
	light.nativeBrightness = nativeBrightness
end

return Reading
