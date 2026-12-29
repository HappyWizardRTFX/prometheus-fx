--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Attributes = {}
local defaultConfig = assert((Schema.validate({})), "Spawn defaults are unavailable")
local defaults = Schema.attributes(defaultConfig)
local required = { RTFXSpawn = true, RTFXLoop = true, RTFXBurstCount = true }
local v2Fixture: any = { stream = {}, bursts = {} }
local requiredV2: { [string]: boolean } = { PFXSpawn = true, PFXStream = true, PFXBurstCount = true }

for index = 1, 8 do
	table.insert(v2Fixture.bursts, {})
	requiredV2["PFXBurst" .. index .. "Count"] = true
end

local defaultConfigV2 = assert((Schema.validateV2(v2Fixture)), "Spawn v2 defaults are unavailable")
local defaultsV2 = Schema.attributesV2(defaultConfigV2)

function Attributes.encode(config: Schema.Config): { [string]: any }
	local values = Schema.attributes(config)

	for key, default in defaults do
		if not (required :: { [string]: boolean })[key] and values[key] == default then
			values[key] = nil
		end
	end

	-- Time/Count are mandatory even when zero/default. Schema.attributes already
	-- preserves every burst and omits only default Chance/FirstLoop.
	return values
end

function Attributes.same(a: Schema.Config, b: Schema.Config?): boolean
	if not b then
		return false
	end

	local x, y = Schema.attributes(a), Schema.attributes(b)

	for _, key in Schema.keys do
		if x[key] ~= y[key] then
			return false
		end
	end

	return true
end

-- The public Schema encoder stays complete. Only authoring edits omit defaults
-- whose absence has the same native reader meaning (BF-E23).
function Attributes.encodeV2(config: Schema.ConfigV2): { [string]: any }
	local values = Schema.attributesV2(config)

	for key, default in defaultsV2 do
		if not requiredV2[key] and values[key] == default then
			values[key] = nil
		end
	end

	return values
end

function Attributes.sameV2(a: Schema.ConfigV2, b: Schema.ConfigV2?): boolean
	if not b then
		return false
	end

	local x, y = Schema.attributesV2(a), Schema.attributesV2(b)

	for _, key in Schema.v2Keys do
		if x[key] ~= y[key] then
			return false
		end
	end

	return true
end

return Attributes
