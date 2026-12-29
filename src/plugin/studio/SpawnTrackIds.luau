--!strict
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Timings = require(script.Parent.SpawnModeTimings)
local Format = require(script.Parent.Parent.editor.NumberFormat)
local History = game:GetService("ChangeHistoryService")

local TrackIds = {}

export type Ids = { stream: string?, bursts: { string }, more: { string }? }
type State = { key: string, ids: Ids, ownedMute: Configuration? }

type Record = {
	current: Ids?,
	config: Schema.ConfigV2?,
	history: { [string]: Ids },
	pending: State?,
	operations: { [string]: { before: State, after: State? } },
}

local function copy(ids: Ids): Ids
	return {
		stream = ids.stream,
		bursts = table.clone(ids.bursts),
		more = if ids.more then table.clone(ids.more) else nil,
	}
end

local function scalar(value: any): string
	if typeof(value) == "NumberRange" then
		return Format.edit(value.Min) .. "," .. Format.edit(value.Max)
	end

	if typeof(value) == "Vector3" then
		return Format.edit(value.X) .. "," .. Format.edit(value.Y) .. "," .. Format.edit(value.Z)
	end

	return if type(value) == "number" then Format.edit(value) else tostring(value)
end

local function signature(config: Schema.ConfigV2): string
	local attrs = Schema.attributesV2(Timings.visible(config))
	local parts: { string } = {}

	for _, key in Schema.v2Keys do
		table.insert(parts, key .. "=" .. typeof(attrs[key]) .. ":" .. scalar(attrs[key]))
	end

	return table.concat(parts, "\0")
end

local function burstSignature(burst: Schema.BurstV2): string
	return signature({ version = 2, bursts = { burst }, onFinish = "Complete" })
end

function TrackIds.new()
	local records: { [Instance]: Record } = setmetatable({}, { __mode = "k" }) :: any
	local serial = 0
	local function fresh(): string
		serial += 1
		return "track-" .. tostring(serial)
	end

	local function record(emitter: Instance): Record
		local found = records[emitter]
		if not found then
			found = { history = {}, operations = {} }
			records[emitter] = found
		end

		return found
	end

	local object = {}

	local function navigate(name: string, undo: boolean)
		for _, row in records do
			local operation = row.operations[name]
			if operation then
				row.pending = if undo then operation.before else operation.after
			end
		end
	end

	local connections = {
		History.OnUndo:Connect(function(name)
			navigate(name, true)
		end),
		History.OnRedo:Connect(function(name)
			navigate(name, false)
		end),
	}

	function object.fresh(): string
		return fresh()
	end

	function object.read(
		emitter: Instance,
		config: Schema.ConfigV2,
		wanted: Ids?,
		consumeReplay: boolean?
	): (Ids, Configuration?)
		local row = record(emitter)
		local key = signature(config)
		local pending = row.pending
		local matching = if not wanted and pending and pending.key == key then pending else nil
		if consumeReplay or not matching then
			row.pending = nil
		end

		local known = wanted
			or (if matching then matching.ids else nil)
			or (if row.config and signature(row.config) == key then row.current else nil)
			or row.history[key]
		local ids: Ids = if known then copy(known) else { bursts = {} }
		local prior = row.current

		if config.stream then
			ids.stream = ids.stream or (if prior then prior.stream else nil) or fresh()
		else
			ids.stream = nil
		end

		if not known and prior and row.config then
			local used: { [number]: boolean } = {}

			for i, burst in config.bursts do
				local burstKey = burstSignature(burst)

				for j, old in row.config.bursts do
					if not used[j] and burstSignature(old) == burstKey then
						ids.bursts[i] = prior.bursts[j]
						used[j] = true
						break
					end
				end
			end

			if #config.bursts == #row.config.bursts then
				for i in config.bursts do
					if not ids.bursts[i] and not used[i] then
						ids.bursts[i] = prior.bursts[i]
						used[i] = true
					end
				end
			end
		end

		local seen: { [string]: boolean } = {}

		if ids.stream then
			seen[ids.stream] = true
		end

		if config.moreStreams and #config.moreStreams > 0 then
			local more = ids.more or (if prior and prior.more then table.clone(prior.more) else {})

			for i = 1, #config.moreStreams do
				local id = more[i]
				if not id or seen[id] then
					id = fresh()
				end

				more[i] = id
				seen[id] = true
			end

			for i = #more, #config.moreStreams + 1, -1 do
				more[i] = nil
			end

			ids.more = more
		else
			ids.more = nil
		end

		for i in config.bursts do
			local priorId = ids.bursts[i]
			local id = if not priorId or seen[priorId] then fresh() else priorId
			ids.bursts[i] = id
			seen[id] = true
		end

		for i = #ids.bursts, #config.bursts + 1, -1 do
			ids.bursts[i] = nil
		end

		row.current, row.config = copy(ids), Schema.copyV2(config)
		return ids, if consumeReplay and matching then matching.ownedMute else nil
	end

	function object.remember(emitter: Instance, config: Schema.ConfigV2, ids: Ids)
		-- Only completed recordings are cached by Binding, never each drag sample.
		record(emitter).history[signature(config)] = copy(ids)
	end

	function object.begin(
		emitter: Instance,
		name: string,
		config: Schema.ConfigV2,
		ids: Ids,
		ownedMute: Configuration?
	)
		record(emitter).operations[name] = {
			before = { key = signature(config), ids = copy(ids), ownedMute = ownedMute },
		}
	end

	function object.finish(
		emitter: Instance,
		name: string,
		config: Schema.ConfigV2,
		ids: Ids,
		cancelled: boolean,
		ownedMute: Configuration?
	)
		local row = record(emitter)
		local operation = row.operations[name]
		if operation then
			if cancelled then
				row.operations[name] = nil
			else
				operation.after = { key = signature(config), ids = copy(ids), ownedMute = ownedMute }
			end
		end
	end

	function object.pending(emitter: Instance): boolean
		local row = records[emitter]
		return row ~= nil and row.pending ~= nil
	end

	function object.clear()
		for _, connection in connections do
			connection:Disconnect()
		end

		table.clear(connections)
		table.clear(records)
	end

	return object
end

return TrackIds
