--!strict
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Group = require(script.Parent.GroupAuthoring)
local NumberFormat = require(script.Parent.Parent.editor.NumberFormat)
local TextureId = require(script.Parent.TextureId)

local Differences = {}

export type Match = {
	kind: string,
	field: string?,
	index: number?,
}

export type Row = {
	key: string,
	label: string,
	starred: string,
	others: { string },
	differing: number,
	target: string,
	match: Match?,
}

export type Report = { rows: { Row }, count: number }
export type Rosters = { [string]: Group.Roster }

local emitterFields = {
	{ "Mode", "Stream/Burst/Both", "Card" },
	{ "Life", "Particle life", "Life" },
	{ "Stream.value", "Spawn rate", "Stream", "rate" },
	{ "Stream.hold", "New pick every", "Stream", "hold" },
	{ "Stream.mode", "Forever/Once/Repeat", "Stream", "mode" },
	{ "Stream.times", "Times", "Stream", "times" },
	{ "Stream.on", "On", "Stream", "on" },
	{ "Stream.pause", "Pause", "Stream", "pause" },
	{ "Stream.start", "Start after", "Stream", "start" },
	{ "Stream.forTime", "For", "Stream", "forTime" },
}

local streamFields = {
	{ "value", "Spawn rate", "rate" },
	{ "hold", "New pick every", "hold" },
	{ "mode", "Forever/Once/Repeat", "mode" },
	{ "times", "Times", "times" },
	{ "on", "On", "on" },
	{ "pause", "Pause", "pause" },
	{ "start", "Start after", "start" },
	{ "forTime", "For", "forTime" },
}

local burstFields = {
	{ "value", "Count", "count" },
	{ "mode", "Once/Repeat", "mode" },
	{ "start", "Start after", "start" },
	{ "times", "Times", "times" },
	{ "every", "Every", "every" },
}

local footerFields = {
	{ "WhenDone", "When done", "WhenDone" },
	{ "Vanish", "Vanish time", "Vanish" },
	{ "AutoPlay", "Plays", "AutoPlay" },
}

local mediaFields = {
	{ "Texture", "Texture" },
	{ "FlipbookLayout", "Layout" },
	{ "FlipbookSizeX", "Columns" },
	{ "FlipbookSizeY", "Rows" },
	{ "FlipbookFramerate", "Frames per second" },
	{ "FlipbookMode", "Playback" },
}

local function describe(member: Group.Member): string
	local source = member.source
	if source and source.kind == "ColorGradient" then
		return Group.gradientSummary(source)
	end

	local curve = source and source.channels.value
	if curve and #curve.keys > 0 then
		local keys = curve.keys
		local low, high = keys[1].value, keys[1].value

		for _, point in keys do
			low, high = math.min(low, point.value), math.max(high, point.value)
		end

		return if low == high
			then NumberFormat.display(low)
			else ("%d keys · %s–%s · %s → %s"):format(
				#keys,
				NumberFormat.display(low),
				NumberFormat.display(high),
				NumberFormat.display(keys[1].value),
				NumberFormat.display(keys[#keys].value)
			)
	end

	if typeof(member.native) == "Content" then
		return member.native.Uri or "No image"
	end

	return "No value"
end

local function detail(member: Group.Member, key: string): string?
	return if member.details then member.details[key] else nil
end

local function collect(members: { Group.Member }, read: (Group.Member) -> string): { string }
	local values, seen = {}, {}
	local distinct = 0

	for _, member in members do
		local value = read(member)
		if not seen[value] then
			seen[value] = true
			distinct += 1

			if #values < 3 then
				table.insert(values, value)
			end
		end
	end

	if distinct > 3 then
		table.insert(values, "+" .. tostring(distinct - 3))
	end

	return values
end

local function addDetail(
	rows: { Row },
	roster: Group.Roster,
	key: string,
	label: string,
	match: Match?,
	leadOnly: boolean?
)
	local lead = roster.lead
	if not lead then
		return
	end

	local starred = detail(lead, key)
	if leadOnly and starred == nil then
		return
	end

	local peers = {}

	for _, member in roster.differences do
		if detail(member, key) ~= starred then
			table.insert(peers, member)
		end
	end

	if #peers == 0 then
		return
	end

	local function display(value: string?): string
		if value == nil then
			return "Missing"
		end

		return if string.match(key, "^Stream%d*%.hold$") ~= nil then value .. " s" else value
	end

	table.insert(rows, {
		key = key,
		label = label,
		starred = display(starred),
		others = collect(peers, function(member)
			return display(detail(member, key))
		end),
		differing = #peers,
		target = key,
		match = if starred ~= nil then match else nil,
	})
end

local function addWhole(rows: { Row }, roster: Group.Roster?, key: string, label: string, match: Match?)
	if roster and roster.lead and #roster.differences > 0 then
		table.insert(rows, {
			key = key,
			label = label,
			starred = describe(roster.lead),
			others = collect(roster.differences, describe),
			differing = #roster.differences,
			target = key,
			match = match,
		})
	end
end

local function emitterRows(rows: { Row }, roster: Group.Roster)
	local lead = roster.lead
	if not lead then
		return
	end

	local leadOnly = false
	local maxStreams = lead.streamCount or (if detail(lead, "Stream.value") ~= nil then 1 else 0)
	local maxBursts = lead.burstCount or 0

	for _, member in roster.differences do
		maxStreams = math.max(
			maxStreams,
			member.streamCount or (if detail(member, "Stream.value") ~= nil then 1 else 0)
		)

		maxBursts = math.max(maxBursts, member.burstCount or 0)

		if detail(member, "Mode") ~= detail(lead, "Mode") then
			leadOnly = true
		end
	end

	for _, field in emitterFields do
		addDetail(rows, roster, field[1], field[2], { kind = field[3], field = field[4] }, leadOnly)
	end

	for index = 2, maxStreams do
		local prefix = "Stream" .. tostring(index) .. "."

		for _, field in streamFields do
			addDetail(rows, roster, prefix .. field[1], ("Stream %d · %s"):format(index, field[2]), {
				kind = "Stream",
				field = field[3],
				index = index,
			}, leadOnly)
		end
	end

	for index = 1, maxBursts do
		local prefix = "Burst" .. tostring(index) .. "."

		for _, field in burstFields do
			addDetail(rows, roster, prefix .. field[1], ("Burst %d · %s"):format(index, field[2]), {
				kind = "Burst",
				field = field[3],
				index = index,
			}, leadOnly)
		end
	end

	for _, field in footerFields do
		local match = if field[1] == "AutoPlay" and not lead.controlled then nil else { kind = field[3] }
		addDetail(rows, roster, field[1], field[2], match, leadOnly)
	end
end

local empty: Report = table.freeze({ rows = table.freeze({}), count = 0 })
local emitterCache = setmetatable({} :: { [Group.Roster]: Report }, { __mode = "k" })
local textureCache = setmetatable({} :: { [Group.Roster]: Report }, { __mode = "k" })
local curveCache = setmetatable({} :: { [Rosters]: Report }, { __mode = "k" })
function Differences.compute(module: string, rosters: Rosters): Report
	local rows: { Row } = {}

	if module == "Curves" then
		local cached = curveCache[rosters]
		if cached then
			return cached
		end

		for _, property in Definitions.product do
			addWhole(
				rows,
				rosters[property.id],
				property.id,
				property.property,
				{ kind = "Curve", field = property.id }
			)
		end

		local brightness = Definitions.Brightness
		addWhole(
			rows,
			rosters[brightness.id],
			brightness.id,
			"Brightness",
			{ kind = "Curve", field = brightness.id }
		)

		local lighting = rosters[Group.lightingKey]
		if lighting and #lighting.differences > 0 then
			addDetail(
				rows,
				lighting,
				"LightInfluence",
				"Light influence",
				{ kind = "Lighting", field = "LightInfluence" }
			)

			addDetail(
				rows,
				lighting,
				"LightEmission",
				"Light emission",
				{ kind = "Lighting", field = "LightEmission" }
			)
		end

		local result = { rows = rows, count = #rows }
		curveCache[rosters] = result
		return result
	end

	local roster = rosters[module]
	if not roster or #roster.differences == 0 then
		return empty
	end

	local cache = if module == "Emitter" then emitterCache else textureCache
	local cached = cache[roster]
	if cached then
		return cached
	end

	if module == "Emitter" then
		emitterRows(rows, roster)
	elseif roster.lead and roster.lead.details then
		for _, field in mediaFields do
			local key = field[1]
			local supported = key == "FlipbookLayout"
				or key == "FlipbookSizeX"
				or key == "FlipbookSizeY"
				or key == "FlipbookFramerate"
				or key == "FlipbookMode"
				or (key == "Texture" and TextureId.parse(roster.lead.details.Texture or "") ~= nil)

			addDetail(
				rows,
				roster,
				key,
				field[2],
				if supported then { kind = "Texture", field = key } else nil
			)
		end

		if #rows == 0 then
			addWhole(rows, roster, "Texture", "Texture", nil)
		end
	else
		addWhole(rows, roster, "Texture", "Texture", { kind = "Texture", field = "Texture" })
	end

	local result = { rows = rows, count = #rows }
	cache[roster] = result
	return result
end

return Differences
