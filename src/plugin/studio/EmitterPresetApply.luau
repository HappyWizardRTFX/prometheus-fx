--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local ActionHistory = require(script.Parent.ActionHistory)
local History = game:GetService("ChangeHistoryService")
local Http = game:GetService("HttpService")
local Snapshot = require(script.Parent.EmitterPresetSnapshot)
local Metadata = require(script.Parent.AuthoringMetadata)
local Temporary = require(script.Parent.TemporaryPreview)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Codec = require(script.Parent.ValueCodec)
local Beta = require(script.Parent.ParticleBetaProperties)
local SourceEnabled = require(script.Parent.SourceEnabled)
local Apply = {}

local function canDetach(carrier: Instance, name: string, expectedAttributes: { [string]: any }): boolean
	return carrier.Name == name
		and #carrier:GetChildren() == 0
		and #carrier:GetTags() == 0
		and Codec.nativeEqual(carrier:GetAttributes(), expectedAttributes)
end
type Operation = {
	object: Instance,
	label: string,
	read: () -> any,
	write: (any) -> (),
	before: any,
	after: any,
	wrote: boolean,
	canRemove: (() -> boolean)?,
}
export type Options = {
	guard: (() -> boolean)?,
	afterWrite: ((number, string, Instance) -> ())?,
	begin: ((string, string) -> string?)?,
	finish: ((string) -> ())?,
}
export type Result = { ok: boolean, message: string, changed: boolean?, conflicts: { string }? }
local function sortedKeys(first: { [string]: any }, second: { [string]: any }): { string }
	local result, seen = {}, {}
	for _, map in { first, second } do
		for key in map do
			if not seen[key] then
				seen[key] = true
				table.insert(result, key)
			end
		end
	end
	table.sort(result)
	return result
end
local function attrs(object: Instance, root: boolean): { [string]: any }
	local values = object:GetAttributes()
	for key in values do
		if
			if root
				then Snapshot.isTransientAttribute(key)
				else key ~= "Format" and not Metadata.ownsAttribute(key)
		then
			values[key] = nil
		end
	end
	return values
end
function Apply.run(emitter: ParticleEmitter, data: Snapshot.Data, name: string, options: Options?): Result
	local ports: Options = options or {}
	if Temporary.is(emitter) or not emitter:IsDescendantOf(game) or (ports.guard and not ports.guard()) then
		return { ok = false, message = "The open emitter changed. Try again." }
	end
	-- A working-copy lease owns Enabled and its recovery fields. Planning against the
	-- leased values would record them as the authored state.
	if SourceEnabled.owns(emitter) then
		return {
			ok = false,
			message = "Stop Try on or the preview mute on this emitter before applying a preset.",
		}
	end
	local valid, unsupported = Snapshot.checkAuthoring(emitter)
	if not valid then
		return { ok = false, message = unsupported or "Unsupported target authoring data." }
	end
	local prepared, invalid = Snapshot.materialize(data)
	if not prepared then
		return { ok = false, message = invalid or "Unsupported emitter preset." }
	end
	local expectedParent = emitter.Parent
	local observations: { Operation } = {}
	local created: { [Instance]: { name: string, attributes: { [string]: any } } } = {}
	local carriers: { [string]: { [string]: any } } = {}
	local desiredAttrs = attrs(prepared, true)
	local function current(): boolean
		return emitter.Parent == expectedParent
			and emitter:IsDescendantOf(game)
			and (not ports.guard or ports.guard())
	end
	local function add(
		object: Instance,
		label: string,
		get: () -> any,
		set: (any) -> (),
		value: any,
		canRemove: (() -> boolean)?
	)
		table.insert(observations, {
			object = object,
			label = label,
			read = get,
			write = set,
			before = get(),
			after = value,
			wrote = false,
			canRemove = canRemove,
		})
	end
	local function attributes(object: Instance, values: { [string]: any }, root: boolean)
		for _, key in sortedKeys(attrs(object, root), values) do
			add(object, "Attribute " .. key, function()
				return object:GetAttribute(key)
			end, function(value)
				object:SetAttribute(key, value)
			end, values[key])
		end
	end
	local planned, planningError = pcall(function()
		local target: any, source: any = emitter, prepared
		local function property(label: string, field: string, value: any)
			add(emitter, label, function()
				return target[field]
			end, function(nextValue)
				target[field] = nextValue
			end, value)
		end
		for _, key in Snapshot.properties do
			if data.properties[key] == nil then
				-- Materialization validated this legacy omission. Applying preserves the artist’s value.
				continue
			end
			-- TextureContent preserves a session-only original during rollback;
			-- a portable preset still contains only its validated URI string.
			local field = if key == "Texture" then "TextureContent" else key
			property(key, field, source[field])
		end
		for _, key in Beta.names do
			local supported, value = pcall(function()
				return source[key]
			end)
			if supported then
				property(key, key, value)
			end
		end
		if
			(data.enabled ~= nil or emitter:HasTag(Schema.durationTag) ~= (data.timedStream == true))
			and not require(script.Parent.IsolationMarker).read(emitter)
		then
			add(emitter, "Authored Enabled", function()
				return emitter.Enabled
			end, function(value)
				emitter.Enabled = value
			end, if data.enabled ~= nil then prepared.Enabled else data.timedStream ~= true)
		end
		attributes(emitter, desiredAttrs, true)
		for _, carrierName in { Metadata.name, Metadata.legacyName } do
			local existing = emitter:FindFirstChild(carrierName)
			local desired = prepared:FindFirstChild(carrierName)
			if desired then
				local values = attrs(desired, false)
				carriers[carrierName] = values
				if existing then
					attributes(existing, values, false)
				else
					local fresh = Instance.new("Configuration")
					fresh.Name = carrierName
					for key, value in values do
						fresh:SetAttribute(key, value)
					end
					created[fresh] = { name = carrierName, attributes = values }
					add(
						fresh,
						"New authoring container",
						function()
							return fresh.Parent
						end,
						function(value)
							fresh.Parent = value
						end,
						emitter,
						function()
							if canDetach(fresh, carrierName, values) then
								return true
							end
							-- An observer made the carrier its own. Roll back
							-- our values individually and keep the valid frame.
							for key, value in values do
								if key ~= "Format" and fresh:GetAttribute(key) == value then
									fresh:SetAttribute(key, nil)
								end
							end
							return false
						end
					)
				end
			elseif existing then
				local before = existing:GetAttributes()
				local retained: { [string]: any } = { Format = before.Format }
				local hasForeignAttributes = false
				for key in before do
					if key ~= "Format" and not Metadata.ownsAttribute(key) then
						hasForeignAttributes = true
					end
				end
				if hasForeignAttributes or not canDetach(existing, carrierName, before) then
					carriers[carrierName] = retained
					attributes(existing, retained, false)
				else
					-- Detach inside the recording. The native Undo buffer owns
					-- this removed instance; Destroy after Commit locks Parent
					-- and prevents Undo from restoring it (BF-E14).
					add(existing, "Removed authoring container", function()
						return existing.Parent
					end, function(value)
						if value == nil then
							assert(
								canDetach(existing, carrierName, before),
								"Authoring container acquired external changes"
							)
						end
						existing.Parent = value
						if value == nil then
							assert(
								canDetach(existing, carrierName, before),
								"Authoring container acquired external changes"
							)
						end
					end, nil)
				end
			end
		end
		for tag, enabled in
			{
				[Schema.burstTag] = data.portableBurst == true,
				[Schema.durationTag] = data.timedStream == true,
				[Schema.tag] = data.autoPlay,
				[Schema.legacyTag] = data.legacyAutoPlay,
			}
		do
			add(emitter, "Tag " .. tag, function()
				return emitter:HasTag(tag)
			end, function(value)
				if value then
					emitter:AddTag(tag)
				else
					emitter:RemoveTag(tag)
				end
			end, enabled)
		end
	end)
	local function cleanup()
		prepared:Destroy()
		for object, original in created do
			if object.Parent == nil and canDetach(object, original.name, original.attributes) then
				object:Destroy()
			end
		end
	end
	if not planned then
		cleanup()
		return { ok = false, message = "Could not prepare preset: " .. ErrorText.clean(planningError) }
	end
	if not current() then
		cleanup()
		return { ok = false, message = "The open emitter changed before applying the preset." }
	end
	local changed = false
	for _, op in observations do
		if not Codec.nativeEqual(op.before, op.after) then
			changed = true
			break
		end
	end
	if not changed then
		cleanup()
		return { ok = true, changed = false, message = "Preset already matches the open emitter." }
	end
	local recordName = "PrometheusFX.ApplyPreset." .. Http:GenerateGUID(false)
	local begin = ports.begin
		or function(key: string, display: string): string?
			return History:TryBeginRecording(key, display)
		end
	local finish = ports.finish
		or function(token: string)
			ActionHistory.finishRecording(token, Enum.FinishRecordingOperation.Commit)
		end
	local began, token = pcall(begin, recordName, "PFX: Apply " .. name)
	if not began or not token then
		cleanup()
		return {
			ok = false,
			message = "Another history recording is active. Finish it before applying a preset.",
		}
	end
	local ok, problem = pcall(function()
		local writes = 0
		for _, op in observations do
			assert(current(), "The open emitter changed before applying the preset")
			assert(Codec.nativeEqual(op.read(), op.before), "Concurrent change preserved: " .. op.label)
			if not Codec.nativeEqual(op.before, op.after) then
				op.wrote = true
				op.write(op.after)
				writes += 1
				if ports.afterWrite then
					ports.afterWrite(writes, op.label, op.object)
				end
				assert(Codec.nativeEqual(op.read(), op.after), "Preset write was not confirmed: " .. op.label)
			end
		end
		assert(current(), "The open emitter changed before confirming the preset")
		for _, op in observations do
			assert(Codec.nativeEqual(op.read(), op.after), "Concurrent change preserved: " .. op.label)
		end
		assert(
			Codec.nativeEqual(attrs(emitter, true), desiredAttrs),
			"Emitter attributes changed before confirmation"
		)
		for _, carrierName in { Metadata.name, Metadata.legacyName } do
			local carrier = emitter:FindFirstChild(carrierName)
			if carriers[carrierName] then
				assert(
					carrier and Codec.nativeEqual(attrs(carrier, false), carriers[carrierName]),
					"Authoring container changed before confirmation"
				)
			else
				assert(not carrier, "Unexpected authoring container before confirmation")
			end
		end
		local accepted, reason = Snapshot.checkAuthoring(emitter)
		assert(accepted, reason)
		finish(token :: string)
	end)
	if not ok then
		local conflicts = {}
		for index = #observations, 1, -1 do
			local op = observations[index]
			if not op.wrote then
				continue
			end
			local restored, restoreError = pcall(function()
				local value = op.read()
				if Codec.nativeEqual(value, op.before) then
					return true
				end
				assert(Codec.nativeEqual(value, op.after), "External value preserved")
				assert(
					not op.canRemove or op.canRemove(),
					"External changes preserved in the authoring container"
				)
				op.write(op.before)
				assert(Codec.nativeEqual(op.read(), op.before), "Restore write was not confirmed")
				return true
			end)
			if not restored then
				table.insert(conflicts, op.label .. ": " .. ErrorText.clean(restoreError))
			end
		end
		-- Never Cancel: it would undo unrelated callback writes too. The native
		-- history may retain a net-zero failed entry; actual data takes priority.
		local ended, endError = pcall(function()
			finish(token :: string)
			return true
		end)
		if not ended then
			table.insert(conflicts, "History: " .. ErrorText.clean(endError))
		end
		cleanup()
		return {
			ok = false,
			message = "Could not apply preset: " .. ErrorText.clean(problem) .. (if #conflicts > 0
				then "; some external changes were preserved during recovery"
				else ""),
			conflicts = conflicts,
		}
	end
	cleanup()
	return {
		ok = true,
		changed = true,
		message = "Applied " .. name .. " to " .. emitter.Name .. ". Ctrl+Z to undo.",
	}
end
return Apply
