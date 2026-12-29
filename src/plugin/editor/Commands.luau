--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Chords = require(script.Parent.Parent.Shared.curves.CurveChords)
local TangentCapability = require(script.Parent.TangentCapability)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local CurveInsert = require(script.Parent.CurveInsert)
local Sources = require(script.Parent.Parent.Shared.curves.ValueSource)
local Movement = require(script.Parent.KeyMovement)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Weights = require(script.Parent.Parent.Shared.curves.TangentWeights)

local Commands = {}

local function unweight(key: Types.Key)
	-- Keep an already-disabled flag untouched. Compact keys omit an absent
	-- flag, so writing false on a no-op would change the source after reopening.
	if key.weighted then
		key.weighted = if key.inWeight ~= nil or key.outWeight ~= nil then false else nil
	end
end

export type Command = {
	kind: "Replace"
		| "Duplicate"
		| "Add"
		| "Delete"
		| "Move"
		| "Edit"
		| "EditSelected"
		| "Interpolation"
		| "Tangent"
		| "Mode"
		| "Weighted"
		| "Normalize",
	documentId: string?,
	historyLabel: string?,
	channel: string?,
	keyId: string?,
	newKeyId: string?,
	ids: { [string]: boolean }?,
	t: number?,
	value: number?,
	offset: number?,
	dt: number?,
	dv: number?,
	interpolation: Types.Interpolation?,
	tangent: Types.TangentMode?,
	keyShape: Types.NewKeyShape?,
	keyTangents: boolean?,
	side: string?,
	preset: Types.Document?,
	mode: string?,
	weighted: boolean?,
	weight: number?,
	crossing: boolean?,
	snapStep: number?,
	color: { r: number, g: number, b: number }?,
	edits: { [string]: { t: number?, value: number? } }?,
	constrainEnvelope: boolean?,
	envelopePrecision: number?,
}

export type ColorMove = { time: number, low: number, high: number }

function Commands.colorMove(
	curve: Types.ScalarCurve,
	ids: { [string]: boolean },
	crossing: boolean?
): ColorMove?
	local low, high = -math.huge, math.huge
	local time: number? = nil
	local keys = curve.keys
	for i, key in keys do
		if ids[key.id] then
			time = time or key.t
			low = math.max(low, curve.domain.min - key.t)
			high = math.min(high, curve.domain.max - key.t)

			if crossing == false then
				local before, after = keys[i - 1], keys[i + 1]
				if before and not ids[before.id] then
					low = math.max(low, before.t - key.t)
				end

				if after and not ids[after.id] then
					high = math.min(high, after.t - key.t)
				end
			end
		end
	end

	return if time and low <= high then { time = time, low = low, high = high } else nil
end

function Commands.colorDelta(move: ColorMove, dt: number, step: number?): number
	local delta = math.clamp(dt, move.low, move.high)

	if step and step > 0 then
		delta = math.clamp(math.round((move.time + delta) / step) * step - move.time, move.low, move.high)
	end

	return delta
end

local function applyColor(
	doc: Types.Document,
	command: Command,
	generateId: () -> string,
	limit: number
): string?
	local curves = doc.source.channels
	local keys = curves.r.keys
	local index: number? = nil

	for i, k in keys do
		if k.id == command.keyId then
			index = i
		end
	end

	local rank: { [string]: number } = {}

	for i, k in keys do
		rank[k.id] = i
	end

	local moveIds = command.ids or { [command.keyId or ""] = true }

	if command.kind == "Add" or command.kind == "Duplicate" then
		if #keys >= limit then
			return "Color stop limit reached"
		end

		if command.kind == "Duplicate" and not index then
			return "Color stop no longer exists"
		end

		local t = if command.kind == "Duplicate" and index then keys[index].t else command.t
		if not t or not Curve.finite(t) or t < curves.r.domain.min or t > curves.r.domain.max then
			return "Color time is outside its domain"
		end

		local id = command.newKeyId or generateId()
		if rank[id] or id == "" then
			return "Duplicate color ID"
		end

		local color = command.color
			or (
				if command.kind == "Duplicate" and index
					then Gradient.at(doc.source, index)
					else Gradient.evaluate(doc.source, t)
			)

		rank[id] = if index then index + 0.5 else #keys + 1

		for name, c in curves do
			local key: Types.Key = {
				id = id,
				t = t,
				value = (color :: any)[name],
				interpolation = "Linear",
				tangent = "Auto",
				inSlope = 0,
				outSlope = 0,
			}

			if command.kind == "Duplicate" and index then
				table.insert(c.keys, index + 1, key)
			else
				table.insert(c.keys, key)
			end
		end

		if command.kind == "Duplicate" then
			moveIds = { [id] = true }
		end
	elseif command.kind == "Delete" then
		local count = 0

		for _, key in keys do
			if moveIds[key.id] then
				count += 1
			end
		end

		if count == 0 then
			return "Select a color stop"
		end

		if count >= #keys then
			return "The last color stop cannot be deleted"
		end

		for _, c in curves do
			for i = #c.keys, 1, -1 do
				if moveIds[c.keys[i].id] then
					table.remove(c.keys, i)
				end
			end
		end
	elseif command.kind == "Edit" and index then
		if command.color then
			for name, c in curves do
				c.keys[index].value = (command.color :: any)[name]
			end
		end

		if command.t then
			if command.t ~= keys[index].t then
				-- A typed Time appends to its destination run; dragging keeps the approach order.
				rank[keys[index].id] = #keys + 1
			end

			for _, c in curves do
				c.keys[index].t = command.t
			end
		end
	elseif command.kind ~= "Move" then
		return "Unsupported color command"
	end

	if command.kind == "Move" or command.kind == "Duplicate" then
		local move = Commands.colorMove(curves.r, moveIds, command.crossing)
		if not move then
			return "Select a movable color stop"
		end

		local dt = Commands.colorDelta(move, command.dt or 0, command.snapStep)

		for _, c in curves do
			for _, key in c.keys do
				if moveIds[key.id] then
					key.t += dt
				end
			end
		end
	end

	for _, c in curves do
		table.sort(c.keys, function(a, b)
			return a.t < b.t or (a.t == b.t and rank[a.id] < rank[b.id])
		end)
	end

	return Gradient.validate(doc.source, limit)
end

-- What every curve command works on.
type Work = {
	doc: Types.Document,
	command: Command,
	generateId: () -> string,
	limit: number,
	definition: Types.PropertyDefinition?,
	channel: string,
	curve: Types.ScalarCurve,
	-- The curves whose points stay at the same times as this one.
	linked: { [string]: Types.ScalarCurve },
}

type Slopes = { { incoming: number, outgoing: number } }
type Chosen = { [string]: boolean }

-- The envelope must have the same points as the curve, or both would drift apart.
local function checkEnvelope(curve: Types.ScalarCurve, envelope: Types.ScalarCurve): string?
	if #envelope.keys ~= #curve.keys then
		return "Scalar channels use different key grids."
	end

	for ownerIndex, key in curve.keys do
		if key.id ~= envelope.keys[ownerIndex].id or key.t ~= envelope.keys[ownerIndex].t then
			return "Scalar channels use different key grids."
		end
	end

	return nil
end

-- Finds the spans whose shape will change.
local function findSpans(curve: Types.ScalarCurve, command: Command, ids: Chosen): { [number]: boolean }
	local envelopeOwners: { [number]: boolean } = {}

	if command.kind == "Weighted" then
		local owners: { [number]: boolean } = {}

		for ownerIndex, key in curve.keys do
			if ids[key.id] then
				owners[ownerIndex] = true

				if ownerIndex > 1 then
					owners[ownerIndex - 1] = true
				end
			end
		end

		Chords.cubic(curve, owners)
		envelopeOwners = owners
	elseif command.kind == "Mode" or command.kind == "Interpolation" then
		for ownerIndex, key in curve.keys do
			if ids[key.id] then
				envelopeOwners[ownerIndex] = true

				if command.kind == "Mode" and ownerIndex > 1 then
					envelopeOwners[ownerIndex - 1] = true
				end
			end
		end
	end

	return envelopeOwners
end

-- Reads how steep the curve looks on both sides of every point.
local function readSlopes(curve: Types.ScalarCurve): Slopes
	local visible: { { incoming: number, outgoing: number } } = {}

	for j, key in curve.keys do
		local previous, following = curve.keys[j - 1], curve.keys[j + 1]
		local incoming = if not previous or previous.interpolation == "Constant"
			then 0
			else if previous.interpolation == "Linear"
				then (key.value - previous.value) / (key.t - previous.t)
				else Curve.slope(curve, j, false)

		local outgoing = if not following or key.interpolation == "Constant"
			then 0
			else if key.interpolation == "Linear"
				then (following.value - key.value) / (following.t - key.t)
				else Curve.slope(curve, j, true)
		table.insert(visible, { incoming = incoming, outgoing = outgoing })
	end

	return visible
end

local function findStraight(
	curve: Types.ScalarCurve,
	command: Command,
	ids: Chosen,
	visible: Slopes
): { [number]: boolean }
	-- A custom cubic can still trace the original line exactly. Inspect the
	-- unmodified handles before changing either end of a selected span.
	local straight: { [number]: boolean } = {}

	if command.kind == "Mode" and command.mode == "Smooth" then
		for j = 1, #curve.keys - 1 do
			local a, b = curve.keys[j], curve.keys[j + 1]
			if ids[a.id] and ids[b.id] and a.value ~= b.value then
				local chord = (b.value - a.value) / (b.t - a.t)
				local tolerance = 1e-9 * math.max(1, math.abs(chord))
				straight[j] = math.abs(visible[j].outgoing - chord) <= tolerance
					and math.abs(visible[j + 1].incoming - chord) <= tolerance
			end
		end
	end

	return straight
end

-- Sets the mode of one point. Returns the kind of tangent it needs, or a problem.
local function setMode(
	curve: Types.ScalarCurve,
	command: Command,
	j: number,
	tangent: Types.TangentMode?,
	visible: Slopes
): (Types.TangentMode?, string?)
	local key = curve.keys[j]
	local wasCubic = key.interpolation == "Cubic"
	local mode = command.mode
	if mode == "Linear" or mode == "Constant" then
		key.interpolation = mode
	elseif mode == "Auto" or mode == "User" or mode == "Break" or mode == "Smooth" then
		key.interpolation = "Cubic"
		tangent = if mode == "Break"
			then "Broken"
			else if mode == "Auto"
				then "Auto"
				else if mode == "Smooth"
					then (if wasCubic and key.tangent ~= "Auto" then "User" else "Auto")
					else "User"
	else
		return nil, "Unknown key mode"
	end

	-- Intervals are owned by their left key. The incoming interval is
	-- therefore changed explicitly as part of the same atomic command.
	local previous = curve.keys[j - 1]
	if previous then
		if previous.interpolation ~= "Cubic" and key.interpolation == "Cubic" then
			previous.inSlope, previous.outSlope = visible[j - 1].incoming, visible[j - 1].outgoing
			if previous.tangent == "Auto" then
				previous.tangent = "Broken"
			end

			unweight(previous)
		end

		previous.interpolation = key.interpolation

		if key.interpolation ~= "Cubic" then
			unweight(previous)
		end
	end

	if mode == "Linear" or mode == "Constant" then
		unweight(key)
	end

	return tangent, nil
end

local function setTangent(
	curve: Types.ScalarCurve,
	j: number,
	tangent: Types.TangentMode,
	wasCubic: boolean,
	visible: Slopes
)
	local key = curve.keys[j]
	if key.tangent == "Auto" and tangent ~= "Auto" then
		key.inSlope = if wasCubic then Curve.slope(curve, j, false) else visible[j].incoming
		key.outSlope = if wasCubic then Curve.slope(curve, j, true) else visible[j].outgoing
	end

	key.tangent = tangent

	if tangent == "User" then
		if j == #curve.keys then
			key.outSlope = key.inSlope
		else
			key.inSlope = key.outSlope
		end
	end
end

-- A run that has just become smooth ends level, so that it does not swing past its last points.
local function easeEnds(
	curve: Types.ScalarCurve,
	j: number,
	ids: Chosen,
	straight: { [number]: boolean },
	wasCubic: boolean
)
	local key = curve.keys[j]
	local previous, following = curve.keys[j - 1], curve.keys[j + 1]
	local beforeSelected = previous ~= nil and ids[previous.id] == true
	local afterSelected = following ~= nil and ids[following.id] == true
	local levelSpan = (previous and beforeSelected and previous.value == key.value)
		or (following and afterSelected and following.value == key.value)

	local endOfStraight = (not beforeSelected and straight[j]) or (not afterSelected and straight[j - 1])
	if levelSpan or endOfStraight or (not wasCubic and not (beforeSelected and afterSelected)) then
		-- Ease the ends of a converted run and preserve its level spans.
		key.tangent, key.inSlope, key.outSlope = "User", 0, 0
	end
end

-- Sets the slope and the length of one handle.
local function setSlope(curve: Types.ScalarCurve, command: Command, j: number, slope: number): string?
	local key = curve.keys[j]
	if command.side == "in" then
		key.inSlope = slope
	else
		key.outSlope = slope
	end

	if key.tangent == "User" then
		key.inSlope = slope
		key.outSlope = slope
	end

	if command.weight ~= nil then
		key.weighted = true
		local neighbor = if command.side == "in" then curve.keys[j - 1] else curve.keys[j + 1]
		local other = if neighbor and neighbor.weighted
			then (if command.side == "in" then neighbor.outWeight or 1 / 3 else neighbor.inWeight or 1 / 3)
			else 1 / 3
		local weight = Weights.limit(command.weight, other)

		if weight == nil then
			return "Tangent time bounds could not be verified"
		end

		if command.side == "in" then
			key.inWeight = weight
		else
			key.outWeight = weight
		end
	end

	return nil
end

local function shapeEnvelope(
	curve: Types.ScalarCurve,
	envelope: Types.ScalarCurve,
	envelopeOwners: { [number]: boolean }
)
	local cubic: { [number]: boolean } = {}

	for ownerIndex in envelopeOwners do
		if curve.keys[ownerIndex].interpolation == "Cubic" then
			cubic[ownerIndex] = true
		end
	end

	Chords.cubic(envelope, cubic)

	for ownerIndex in envelopeOwners do
		envelope.keys[ownerIndex].interpolation = curve.keys[ownerIndex].interpolation

		if curve.keys[ownerIndex].interpolation ~= "Cubic" then
			unweight(envelope.keys[ownerIndex])
		end
	end
end

-- Runs the commands Mode, Weighted, Interpolation and Tangent.
local function shape(work: Work): string?
	local doc, command, channel, curve = work.doc, work.command, work.channel, work.curve
	local ids = command.ids or { [command.keyId or ""] = true }
	local envelope = if channel == "value" then doc.source.channels.envelope else nil
	local mismatch = if envelope then checkEnvelope(curve, envelope) else nil
	if mismatch then
		return mismatch
	end

	if command.kind == "Weighted" then
		local allowed, reason = TangentCapability.check(curve, ids)
		if not allowed then
			return reason
		end
	end

	local found, allWeighted = false, true

	for _, key in curve.keys do
		if ids[key.id] then
			found = true
			allWeighted = allWeighted and key.weighted == true
		end
	end

	if not found then
		return "Select a key"
	end

	local envelopeOwners = findSpans(curve, command, ids)
	local visible = readSlopes(curve)
	local straight = findStraight(curve, command, ids, visible)

	for j, key in curve.keys do
		if not ids[key.id] then
			continue
		end

		local tangent: Types.TangentMode? = command.tangent
		if command.kind == "Tangent" and key.tangent == "Auto" and not tangent then
			tangent = "User"
		end

		local wasCubic = key.interpolation == "Cubic"

		if command.kind == "Mode" then
			local problem
			tangent, problem = setMode(curve, command, j, tangent, visible)
			if problem then
				return problem
			end
		elseif command.kind == "Interpolation" then
			key.interpolation = command.interpolation or "Linear"
			if key.interpolation ~= "Cubic" then
				unweight(key)
			end
		elseif command.kind == "Weighted" then
			key.weighted = if command.weighted ~= nil then command.weighted else not allWeighted
			key.inWeight = key.inWeight or 1 / 3
			key.outWeight = key.outWeight or 1 / 3
		end

		if key.interpolation == "Cubic" and not wasCubic then
			key.inSlope, key.outSlope = visible[j].incoming, visible[j].outgoing
		end

		if tangent then
			setTangent(curve, j, tangent, wasCubic, visible)
		end

		if command.kind == "Mode" and command.mode == "Smooth" then
			easeEnds(curve, j, ids, straight, wasCubic)
		end

		if command.kind == "Tangent" and command.value then
			local problem = setSlope(curve, command, j, command.value)
			if problem then
				return problem
			end
		end
	end

	if envelope and next(envelopeOwners) then
		shapeEnvelope(curve, envelope, envelopeOwners)
	end

	return nil
end

-- Multiplies the values, for example to make the highest one 1.
local function normalize(work: Work): string?
	local doc, command = work.doc, work.command
	local factor = command.value
	local offset = command.offset or 0
	if not factor or not Curve.finite(factor) or factor <= 0 or not Curve.finite(offset) then
		return "Invalid normalization scale"
	end

	for name, c in doc.source.channels do
		for _, key in c.keys do
			key.value = (key.value - (if name == "envelope" then 0 else offset)) * factor
			key.inSlope *= factor
			key.outSlope *= factor
		end
	end

	if doc.source.constant then
		doc.source.constant = (doc.source.constant - offset) * factor
	end

	return nil
end

local function addPoint(work: Work): string?
	local doc, command, generateId, limit = work.doc, work.command, work.generateId, work.limit
	local definition, channel, curve, linked = work.definition, work.channel, work.curve, work.linked
	if #curve.keys >= limit then
		return "Author key limit reached (" .. limit .. ")"
	end

	local t = command.t
	if not t or not Curve.finite(t) or t < curve.domain.min or t > curve.domain.max then
		return "Time is outside the domain"
	end

	for _, k in curve.keys do
		if math.abs(k.t - t) < 1e-6 then
			return "A key already exists at this time"
		end
	end

	local id = generateId()

	if definition and channel == "value" and command.value == nil and command.color == nil then
		CurveInsert.onCurve(doc.source, t, id, definition, command.keyShape, command.keyTangents)
	else
		for name, c in linked do
			local k: Types.Key = {
				id = id,
				t = t,
				value = if command.color
					then (command.color :: any)[name]
					else if name == channel and command.value
						then command.value
						else Curve.evaluate(c, t),
				interpolation = "Linear",
				tangent = "Auto",
				inSlope = 0,
				outSlope = 0,
			}

			table.insert(c.keys, k)
		end
	end

	return nil
end

local function deletePoints(work: Work): string?
	local command, curve, linked = work.command, work.curve, work.linked
	local ids = command.ids or { [command.keyId or ""] = true }
	local removed = 0

	for _, key in curve.keys do
		if ids[key.id] then
			removed += 1
		end
	end

	if removed == 0 then
		return "Select a key"
	end

	if removed >= #curve.keys then
		return "The last key cannot be deleted"
	end

	for _, c in linked do
		for j = #c.keys, 1, -1 do
			if ids[c.keys[j].id] then
				table.remove(c.keys, j)
			end
		end
	end

	return nil
end

-- Gives every chosen point its own new time and value.
local function editChosen(work: Work): string?
	local command, curve, linked = work.command, work.curve, work.linked
	local edits: { [string]: { t: number?, value: number? } } = command.edits or {}
	local found = 0

	for _, c in linked do
		for _, key in c.keys do
			local edit = edits[key.id]
			if edit then
				if edit.t ~= nil then
					key.t = edit.t
				end

				if c == curve then
					found += 1

					if edit.value ~= nil then
						key.value = edit.value
					end
				end
			end
		end
	end

	local expected = 0

	for _ in edits do
		expected += 1
	end

	if found == 0 or found ~= expected then
		return "Selected keys no longer exist"
	end

	return nil
end

-- Moves all chosen points by the same distance.
local function movePoints(work: Work): string?
	local command, curve, linked = work.command, work.curve, work.linked
	local ids = command.ids or {}
	local dt = Movement.resolve(
		curve,
		ids,
		command.dt or 0,
		command.crossing ~= false,
		command.snapStep,
		command.keyId
	)

	if not dt then
		return "No free key time within the domain"
	end

	local dv = command.dv or 0

	for _, c in linked do
		for _, k in c.keys do
			if ids[k.id] then
				k.t += dt

				if c == curve then
					k.value += dv
				end
			end
		end
	end

	return nil
end

local function editPoint(work: Work, i: number): string?
	local command, curve, linked = work.command, work.curve, work.linked
	local k = curve.keys[i]

	if command.color then
		for name, c in linked do
			c.keys[i].value = (command.color :: any)[name]
		end
	end

	if command.t then
		for _, other in curve.keys do
			if other.id ~= k.id and math.abs(other.t - command.t) < 1e-6 then
				return "A key already exists at this time"
			end
		end

		for _, c in linked do
			c.keys[i].t = command.t
		end
	end

	if command.value then
		k.value = command.value
	end

	return nil
end

local handlers: { [string]: (Work) -> string? } = {
	Normalize = normalize,
	Mode = shape,
	Weighted = shape,
	Interpolation = shape,
	Tangent = shape,
	Add = addPoint,
	Delete = deletePoints,
	EditSelected = editChosen,
	Move = movePoints,
}

function Commands.apply(
	doc: Types.Document,
	command: Command,
	generateId: () -> string,
	limit: number,
	definition: Types.PropertyDefinition?
): string?
	if command.documentId and command.documentId ~= doc.id then
		return "Command belongs to another document"
	end

	if
		(command.t ~= nil and not Curve.finite(command.t))
		or (command.dt ~= nil and not Curve.finite(command.dt))
	then
		return "Invalid key time"
	end

	if command.edits then
		for _, edit in command.edits do
			if edit.t ~= nil and not Curve.finite(edit.t) then
				return "Invalid key time"
			end
		end
	end

	if command.kind == "Replace" and command.preset then
		if command.preset.property ~= doc.property then
			return "Preset belongs to another property"
		end

		doc.source = Sources.copy(command.preset.source)
		return nil
	end

	if doc.source.kind == "ColorGradient" then
		return applyColor(doc, command, generateId, limit)
	end

	local channel = command.channel or "value"
	local curve: Types.ScalarCurve? = doc.source.channels[channel]
	if channel == "envelope" and not curve then
		local changed = command.value ~= nil and command.value ~= 0

		if command.edits then
			for _, edit in command.edits do
				changed = changed or (edit.value ~= nil and edit.value ~= 0)
			end
		end

		changed = changed or (command.dv ~= nil and command.dv ~= 0)
		if not changed then
			return nil
		end

		curve = Sources.ensureEnvelope(doc.source, generateId)
	end

	if not curve then
		return "Missing channel"
	end

	local linked: { [string]: Types.ScalarCurve } = if doc.source.kind == "NativeEnvelope"
		then doc.source.channels
		else { [channel] = curve }

	local index: number? = nil

	for i, k in curve.keys do
		if k.id == command.keyId then
			index = i
		end
	end

	local work: Work = {
		doc = doc,
		command = command,
		generateId = generateId,
		limit = limit,
		definition = definition,
		channel = channel,
		curve = curve,
		linked = linked,
	}

	local handler = handlers[command.kind]
	local problem: string?

	if handler then
		problem = handler(work)
	elseif not index then
		problem = "Key no longer exists"
	elseif command.kind == "Edit" then
		problem = editPoint(work, index)
	else
		problem = "Unknown command"
	end

	if problem then
		return problem
	end

	for _, c in linked do
		table.sort(c.keys, function(a, b)
			return a.t < b.t
		end)
	end

	for _, c in doc.source.channels do
		local invalid = Curve.validate(c, limit)
		if invalid then
			return invalid
		end
	end

	return nil
end

return Commands
