--!strict
-- Read helpers for the multi-emitter Selection card.
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Model = require(script.Parent.SpawnModel)

local Amount = {}
-- True when PFX manages the emitter; false for a plain Roblox emitter.
function Amount.controlled(e: Instance): boolean
	return e:GetAttribute("RTFXSpawn") ~= nil or Schema.hasV2(e :: any)
end

-- Display read with the same native fallback as SpawnBinding._read. Nil means
-- unreadable or unsupported data (open it in the Emitter tab to update).
function Amount.read(e: Instance): Schema.ConfigV2?
	if not Amount.controlled(e) then
		return Model.native((e :: any).Rate)
	end

	local config = Schema.readV2(e :: any)
	return config
end

-- Row chips: stream "10 /sec" or "×2"; one burst "47"; several bursts "×3".
function Amount.chips(config: Schema.ConfigV2): (string?, string?, string?, string?)
	local streamCount = Model.streamCount(config)
	local stream: string?, streamHint: string? = nil, nil
	if streamCount == 1 and config.stream then
		stream = Model.valueText(config.stream.rate) .. " /sec"
	elseif streamCount > 1 and config.stream then
		local streamParts = { Model.valueText(config.stream.rate) .. " /sec" }

		if config.moreStreams then
			for _, extra in config.moreStreams do
				table.insert(streamParts, Model.valueText(extra.rate) .. " /sec")
			end
		end

		stream = "×" .. tostring(streamCount)
		streamHint = "Streams: " .. table.concat(streamParts, ", ")
	end

	local count = #config.bursts
	if count == 0 then
		return stream, nil, nil, streamHint
	end

	if count == 1 then
		return stream, Model.valueText(config.bursts[1].count), nil, streamHint
	end

	local parts = {}

	for _, burst in config.bursts do
		table.insert(parts, Model.valueText(burst.count))
	end

	return stream, "×" .. tostring(count), "Bursts: " .. table.concat(parts, ", "), streamHint
end

return Amount
