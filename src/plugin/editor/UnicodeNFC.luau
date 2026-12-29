--!strict
-- Canonical normalization for persisted name comparison. Hangul follows UAX #15.
local SBase, LBase, VBase, TBase = 0xAC00, 0x1100, 0x1161, 0x11A7
local LCount, VCount, TCount = 19, 21, 28
local NCount = VCount * TCount
local SCount = LCount * NCount

local function reorder(codes: { number }, first: number, last: number, classes: { [number]: number })
	-- The order of marks of the same class is significant. Keep it within each bucket.
	local buckets: { [number]: { number } } = {}
	local used: { number } = {}

	for index = first, last do
		local code = codes[index]
		local class = classes[code]
		local bucket = buckets[class]
		if not bucket then
			bucket = {}
			buckets[class] = bucket
			table.insert(used, class)
		end

		table.insert(bucket, code)
	end

	table.sort(used)
	local index = first

	for _, class in used do
		for _, code in buckets[class] do
			codes[index] = code
			index += 1
		end
	end
end

local function compose(starter: number, code: number, pairs: { [number]: number }): number?
	local leading, vowel = starter - LBase, code - VBase
	if leading >= 0 and leading < LCount and vowel >= 0 and vowel < VCount then
		return SBase + (leading * VCount + vowel) * TCount
	end

	local syllable, trailing = starter - SBase, code - TBase
	if
		syllable >= 0
		and syllable < SCount
		and syllable % TCount == 0
		and trailing > 0
		and trailing < TCount
	then
		return starter + trailing
	end

	return pairs[starter * 0x110000 + code]
end

return function(value: string): string
	local data = require(script.Parent.UnicodeNFCData)

	local expanded: { number } = {}
	local first, previousClass, needsOrder = 1, 0, false

	local function append(code: number)
		local class = data.classes[code] or 0
		if class == 0 then
			if needsOrder then
				reorder(expanded, first, #expanded, data.classes)
			end

			first, needsOrder = #expanded + 2, false
		elseif class < previousClass then
			needsOrder = true
		end

		table.insert(expanded, code)
		previousClass = class
	end

	for _, code in utf8.codes(value) do
		local syllable = code - SBase
		if syllable >= 0 and syllable < SCount then
			append(LBase + math.floor(syllable / NCount))
			append(VBase + math.floor((syllable % NCount) / TCount))
			local trailing = syllable % TCount
			if trailing ~= 0 then
				append(TBase + trailing)
			end
		else
			local mapping = data.decomposition[code]
			if mapping then
				for _, part in utf8.codes(mapping) do
					append(part)
				end
			else
				append(code)
			end
		end
	end

	if needsOrder then
		reorder(expanded, first, #expanded, data.classes)
	end

	local composed: { number } = {}
	local starter, lastClass = 0, 0

	for _, code in expanded do
		local class = data.classes[code] or 0
		if starter > 0 and (lastClass == 0 or lastClass < class) then
			local combined = compose(composed[starter], code, data.composition)
			if combined then
				composed[starter] = combined
				continue
			end
		end

		table.insert(composed, code)

		if class == 0 then
			starter = #composed
		end

		lastClass = class
	end

	local result: { string } = table.create(#composed)

	for index, code in composed do
		result[index] = utf8.char(code)
	end

	return table.concat(result)
end
