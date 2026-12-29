--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Snapshot = require(script.Parent.EmitterPresetSnapshot)
local Store = require(script.Parent.EffectPresetStore)
local Storage = require(script.Parent.EffectPresetStorage)
local Read = require(script.Parent.SettingsRead)
local Marker = require(script.Parent.IsolationMarker)
local Temporary = require(script.Parent.TemporaryPreview)
local Creator = require(script.Parent.EffectCreator)
local Apply = require(script.Parent.EmitterPresetApply)
local Defaults = require(script.Parent.Parent.editor.NewEffectDefaults)
local Names = require(script.Parent.Parent.editor.PresetNames)
local Codec = require(script.Parent.ValueCodec)
local Group = require(script.Parent.GroupPreset)
local Schema = require(script.Parent.Parent.Runtime.Schema)

local Presets = {}
Presets.__index = Presets

export type Ports = {
	target: () -> ParticleEmitter?,
	context: () -> any,
	settle: () -> boolean,
	selection: () -> { Instance },
	insertPoint: () -> Vector3,
	texture: () -> string,
	create: (Creator.Kind, { Instance }, Vector3, Creator.Preset?, (() -> boolean)?) -> Creator.Result,
	stop: (ParticleEmitter) -> (boolean, string?),
	reader: Snapshot.Reader?,
	changed: (() -> ())?,
	deleted: ((string) -> ())?,
	record: ((string, () -> boolean, () -> boolean) -> () -> boolean)?,
	allowed: (() -> boolean)?,
	created: ((Creator.Result) -> ())?,
}

export type Draft = {
	kind: string,
	name: string,
	epoch: number,
	id: string?,
	wire: string?,
	target: ParticleEmitter?,
	context: any,
	data: Snapshot.Data?,
	conflictId: string?,
	conflictWire: string?,
	conflictMessage: string?,
	-- G1: a group draft keeps the structure and the selection it came from.
	group: Group.Data?,
	selection: { Instance }?,
}

export type Result = {
	ok: boolean,
	id: string?,
	wire: string?,
	message: string?,
	conflictId: string?,
	root: Instance?,
	selected: Instance?,
	emitter: ParticleEmitter?,
	selectionSaved: boolean?,
}

export type Controller = typeof(setmetatable(
	{} :: {
		ports: Ports,
		storage: Storage.Storage,
		store: Store.Store,
		view: Store.View?,
		available: boolean,
		readSerial: number,
		draft: Draft?,
		epoch: number,
		closed: boolean,
		busy: boolean,
		message: string,
	},
	Presets
))

local function notify(self: Controller)
	if self.ports.changed and not self.closed then
		self.ports.changed()
	end
end

local function stored(result: Store.Result): Result
	return {
		ok = result.ok,
		id = result.id,
		wire = result.wire,
		message = result.message,
		conflictId = result.conflictId,
	}
end

local function sameSelection(first: { Instance }, second: { Instance }): boolean
	if #first ~= #second then
		return false
	end

	local set: { [Instance]: boolean } = {}

	for _, instance in first do
		set[instance] = true
	end

	for _, instance in second do
		if not set[instance] then
			return false
		end
	end

	return true
end

local function currentContext(self: Controller, draft: Draft): boolean
	if self.closed or self.draft ~= draft or self.epoch ~= draft.epoch then
		return false
	end

	if draft.kind == "Rename" then
		return true
	end

	if self.ports.context() ~= draft.context or (self.ports.allowed and not self.ports.allowed()) then
		return false
	end

	if draft.group then
		return draft.selection ~= nil and sameSelection(draft.selection, self.ports.selection())
	end

	local target = draft.target
	return target ~= nil and target:IsDescendantOf(game) and self.ports.target() == target
end

local function publicationState(self: Controller, draft: Draft?, epoch: number): any
	if
		self.closed
		or self.epoch ~= epoch
		or self.draft ~= draft
		or (draft and not currentContext(self, draft))
	then
		return nil
	end

	if not draft or draft.kind == "Rename" then
		return true
	end

	if not draft.group then
		return Snapshot.nativeState(draft.target :: ParticleEmitter)
	end

	local isGroup, root, members = Group.source(draft.selection :: { Instance })
	if not isGroup then
		return nil
	end

	local states: { [any]: any } = { members = members, root = root }

	for _, member in members do
		states[member] =
			{ name = member.Name, parent = member.Parent, emitter = Snapshot.nativeState(member) }

		local ancestor = member.Parent
		while ancestor and ancestor ~= workspace and not states[ancestor] do
			local part = if Schema.isPartContainer(ancestor) then ancestor :: BasePart else nil
			local pose = if part
				then { frame = part.CFrame, size = part.Size, pivot = part.PivotOffset }
				elseif ancestor:IsA("Attachment") then ancestor.WorldCFrame
				elseif ancestor:IsA("Model") then ancestor:GetPivot()
				else nil
			states[ancestor] = { name = ancestor.Name, parent = ancestor.Parent, pose = pose }

			if ancestor == root then
				break
			end

			ancestor = ancestor.Parent
		end
	end

	return states
end

function Presets.new(plugin: Plugin, ports: Ports): Controller
	local storage = Storage.new(plugin)
	local self: Controller
	self = setmetatable({
		ports = ports,
		storage = storage,
		store = Store.new(storage :: any, function(key, desired, guard)
			local draft, epoch = self.draft, self.epoch
			storage:SetSetting(key, desired, guard, function()
				return publicationState(self, draft, epoch)
			end)
		end),
		view = nil,
		available = false,
		readSerial = 0,
		draft = nil,
		epoch = 0,
		closed = false,
		busy = false,
		message = "",
	}, Presets)

	return self
end

function Presets.refresh(self: Controller): boolean
	if self.closed then
		return false
	end

	self.readSerial += 1
	local serial, epoch = self.readSerial, self.epoch
	local view, problem = self.store:read()

	if self.closed or self.epoch ~= epoch or self.readSerial ~= serial then
		return false
	end

	self.available = view ~= nil

	if view then
		self.view = view
	else
		self.message = self.storage.readIssue or problem or "Effect presets are unavailable."
	end

	return view ~= nil
end

function Presets.open(self: Controller): boolean
	self.epoch += 1
	self.draft, self.message = nil, ""
	return self:refresh()
end

function Presets.dismiss(self: Controller)
	self.epoch += 1
	self.draft, self.message = nil, ""
end

function Presets.pointCurrent(self: Controller, id: string, expected: string?): boolean
	local view = self.view
	if self.closed or self.busy or self.draft or not self.available or not view then
		return false
	end

	if id ~= "classic" then
		local item = view.records[id]
		if not item or item.readonly or not item.payload or (expected and item.wire ~= expected) then
			return false
		end
	end

	if view.current ~= id then
		-- A pointer choice is transient personal state, shared by both menus.
		-- Successful creation persists it through the existing store transaction.
		self.store.memoryCurrent = id
		local projected = table.clone(view)
		projected.current = id
		self.view = table.freeze(projected)
		notify(self)
	end

	return true
end

function Presets.canSave(self: Controller): (boolean, string)
	if self.closed or self.busy then
		return false, "Effect presets are saving; try again."
	end

	local view = self.view
	if not view or not self.available then
		return false, self.message
	end

	if view.readonly then
		return false, view.problem or "Effect preset library is read-only."
	end

	if view.count >= Store.limit then
		return false, "Preset limit reached (100). Delete a preset to save a new one."
	end

	-- G1: an emitter open in the editor keeps the one-emitter save; the group
	-- save applies when the selection card shows instead (no open emitter).
	local open = self.ports.target()
	local editing = open ~= nil and not Temporary.is(open) and open:IsDescendantOf(game)
	local isGroup, _, members, tooMany = Group.source(if editing then {} else self.ports.selection())
	if isGroup then
		if tooMany then
			return false, tooMany
		end

		if self.ports.allowed and not self.ports.allowed() then
			return false, "Stop Play before saving a group preset."
		end

		return true, string.format("Save the selection as a group preset (%d emitters)", #members)
	end

	local target = self.ports.target()
	if not target or Temporary.is(target) or not target:IsDescendantOf(game) then
		return false, "Open an emitter in the editor to save it."
	end

	if self.ports.allowed and not self.ports.allowed() then
		return false, "Stop Play before saving an emitter preset."
	end

	return true, "Save this emitter as preset"
end

local function action(self: Controller, work: () -> Result, label: string?): Result
	if self.closed or self.busy then
		return { ok = false, message = "A preset operation is already active or the editor is closed." }
	end

	local epoch = self.epoch
	self.busy, self.message = true, label or "Saving"
	notify(self)

	local ok, result = pcall(work)
	self.busy = false

	local outcome: Result = if ok
		then result
		else { ok = false, message = "Could not complete preset action: " .. ErrorText.clean(result) }

	if self.epoch == epoch then
		self.message = outcome.message or ""
	end

	notify(self)
	return outcome
end

function Presets.beginSave(self: Controller): boolean
	if self.closed or self.busy then
		return false
	end

	local target, context, epoch = self.ports.target(), self.ports.context(), self.epoch

	if self.draft then
		if self.draft.kind == "Save" then
			return self.draft.epoch == epoch and self.draft.target == target and self.draft.context == context
		end

		if not self:commit().ok then
			return false
		end
	end

	if self.closed or self.busy or not self:refresh() then
		return false
	end

	local enabled, reason = self:canSave()
	if not enabled then
		self.message = reason
		notify(self)
		return false
	end

	if not self.ports.settle() then
		self.message = "Finish or cancel the current edit before saving a preset."
		notify(self)
		return false
	end

	if self.closed or self.epoch ~= epoch then
		return false
	end

	enabled, reason = self:canSave()
	if not enabled then
		self.message = reason
		notify(self)
		return false
	end

	target, context = self.ports.target(), self.ports.context()
	local selection = table.clone(self.ports.selection())
	local isGroup, root, members = Group.source(selection)
	if isGroup and not target then
		local group, invalid = Group.capture(root, members, self.ports.reader)
		if not group or self.closed or self.epoch ~= epoch then
			self.message = invalid or "Could not capture the selected group."
			notify(self)
			return false
		end

		self.draft = {
			kind = "Save",
			name = if root then Names.suggest(Marker.authoredName(root), "Group") else "Group",
			epoch = epoch,
			target = nil,
			context = context,
			data = group.emitters[1],
			group = group,
			selection = selection,
		}
		self.message = ""

		notify(self)
		return true
	end

	if
		not target
		or self.closed
		or self.epoch ~= epoch
		or self.ports.target() ~= target
		or self.ports.context() ~= context
	then
		return false
	end

	local data, invalid = Snapshot.capture(target, self.ports.reader)
	if not data then
		self.message = invalid or "Could not capture the authored emitter."
		notify(self)
		return false
	end

	if
		self.closed
		or self.epoch ~= epoch
		or self.ports.target() ~= target
		or self.ports.context() ~= context
	then
		self.message = "The open emitter changed before its preset was captured."
		notify(self)
		return false
	end

	local name = Names.suggest(Marker.authoredName(target), "Effect")
	self.draft =
		{ kind = "Save", name = name, epoch = epoch, target = target, context = context, data = data }
	self.message = ""
	notify(self)

	return true
end

function Presets.beginRename(self: Controller, id: string): boolean
	if self.closed or self.busy then
		return false
	end

	local epoch = self.epoch

	if self.draft then
		if self.draft.kind == "Rename" and self.draft.id == id then
			return true
		end

		if not self:commit().ok then
			return false
		end
	end

	if self.closed or self.busy or not self:refresh() then
		return false
	end

	if self.closed or self.epoch ~= epoch then
		return false
	end

	local record = self.view and self.view.records[id]
	if not record or record.readonly then
		self.message = "This preset cannot be renamed."
		notify(self)
		return false
	end

	self.draft = {
		kind = "Rename",
		name = record.name,
		epoch = self.epoch,
		id = id,
		wire = record.wire,
		context = nil,
	}
	self.message = ""

	notify(self)
	return true
end

function Presets.setName(self: Controller, name: string)
	if self.draft and not self.busy then
		if self.draft.name ~= name then
			self.draft.conflictId, self.draft.conflictWire, self.draft.conflictMessage = nil, nil, nil
		end

		self.draft.name = name
	end
end

function Presets.cancel(self: Controller)
	self.draft, self.message = nil, ""
	notify(self)
end

local function draftValid(self: Controller, draft: Draft): boolean
	if not currentContext(self, draft) then
		return false
	end

	if draft.kind == "Rename" then
		return true
	end

	if draft.group then
		local isGroup, root, members = Group.source(self.ports.selection())
		local again = if isGroup then Group.capture(root, members, self.ports.reader) else nil
		local before = draft.group
		if not again or #again.emitters ~= #before.emitters or not Read.equal(again.root, before.root) then
			return false
		end

		for index, emitter in before.emitters do
			if not Snapshot.sameAuthored(emitter, again.emitters[index]) then
				return false
			end
		end

		return true
	end

	local target, before = draft.target, draft.data
	if not target or not before then
		return false
	end

	local data = Snapshot.capture(target, self.ports.reader)
	return data ~= nil and Snapshot.sameAuthored(before, data)
end

function Presets.commit(self: Controller, replace: boolean?): Result
	local draft = self.draft
	if not draft then
		return { ok = true }
	end

	return action(self, function(): Result
		if not draftValid(self, draft) then
			return { ok = false, message = "Preset edit was not saved because its source or context changed." }
		end

		-- Blur is not a new confirmation. Keep the revision that the user
		-- actually saw when Replace appeared, even if another Studio changes it.
		if draft.kind == "Save" and not replace and draft.conflictId then
			return {
				ok = false,
				conflictId = draft.conflictId,
				message = draft.conflictMessage or "An existing preset needs explicit replacement.",
			}
		end

		local result

		local guard = function()
			return draftValid(self, draft)
		end

		if draft.kind == "Rename" then
			result = self.store:rename(draft.id :: string, draft.name, draft.wire :: string, guard)
		elseif replace then
			if not draft.conflictId or not draft.conflictWire then
				return { ok = false, message = "Choose an existing preset to replace first." }
			end

			local accepted, key = Names.validate(draft.name)
			local current = self.store:read()
			local conflict = current and current.records[draft.conflictId]
			if not accepted or not conflict or key ~= conflict.key then
				draft.conflictId, draft.conflictWire, draft.conflictMessage = nil, nil, nil
				return { ok = false, message = "The replacement name changed. Save it again." }
			end

			result = self.store:replace(
				draft.conflictId,
				draft.data :: Snapshot.Data,
				draft.conflictWire,
				guard,
				draft.group,
				key
			)
		else
			result = self.store:add(draft.name, draft.data :: Snapshot.Data, guard, draft.group)
		end

		if result.ok then
			if self.draft == draft then
				self.draft = nil
			end

			local remember = self.ports.record
			local presetId, before, after = draft.id, draft.wire, result.wire
			if remember and draft.kind == "Rename" and presetId and before and after and before ~= after then
				local previousPeers = result.renamePeers
				local function replay(expected: string, restored: string): boolean
					return action(self, function()
						local outcome = self.store:restoreRename(presetId, expected, restored, function()
							return not self.closed and self.draft == nil
						end, previousPeers)

						self:refresh()
						return stored(outcome)
					end).ok
				end

				remember("Rename effect preset", function()
					return replay(after, before)
				end, function()
					return replay(before, after)
				end)
			end

			self:refresh()
		elseif result.conflictId then
			local current = self.store:read()
			local conflict = current and current.records[result.conflictId]
			draft.conflictId, draft.conflictWire = result.conflictId, if conflict then conflict.wire else nil
			draft.conflictMessage = result.message
		elseif replace and draft.conflictId then
			local current = self.store:read()
			local conflict = current and current.records[draft.conflictId]
			local nameIssue = if current
					and conflict
					and conflict.key
				then Store.confirmName(current, conflict.key, draft.conflictId)
				else nil

			if nameIssue then
				result.message = nameIssue
			end

			if current and (not conflict or conflict.wire ~= draft.conflictWire or nameIssue) then
				draft.conflictId, draft.conflictWire, draft.conflictMessage = nil, nil, nil
			end
		end

		return stored(result)
	end)
end

function Presets.delete(self: Controller, id: string, wire: string): Result
	if self.draft then
		local committed = self:commit()
		if not committed.ok then
			return committed
		end
	end

	local epoch = self.epoch

	return action(self, function(): Result
		local result = self.store:delete(id, wire, function()
			return not self.closed and self.epoch == epoch
		end)
		if result.ok then
			self:refresh()

			if self.ports.deleted then
				self.ports.deleted(id)
			end
		end

		return stored(result)
	end)
end

-- True when the last read of the library already has this preset as the current one.
local function isSavedChoice(self: Controller, id: string): boolean
	local view = self.view
	return view ~= nil
		and self.available
		and not view.readonly
		and view.current == id
		and view.raw.current == id
end

local function record(self: Controller, id: string?, expected: string?): (Creator.Preset?, string?, string?)
	-- The built-in effect takes nothing from the library, so there is nothing to wait for.
	if id == "classic" and isSavedChoice(self, id) then
		return nil, "classic", nil
	end

	if not self:refresh() then
		return nil,
			nil,
			if self.message ~= "" then self.message else "Preset operation context changed. Try again."
	end

	local view = self.view :: Store.View
	local selected = id or view.current
	if selected == "classic" then
		return nil, "classic", nil
	end

	local item = view.records[selected]
	if not item or item.readonly or not item.payload or (expected and item.wire ~= expected) then
		return nil,
			nil,
			if item and item.problem
				then item.problem
				else "Preset changed or is unavailable. Reopen the list and try again."
	end

	return { name = item.name, data = item.payload.emitter, group = item.payload.group }, selected, nil
end

-- Makes the created preset the current one. The library was read just before the
-- creation, so an unchanged choice needs no further reading: on a library that was
-- never saved every read waits for Studio, and presses on New were lost meanwhile.
local function keepChoice(self: Controller, selected: string): { ok: boolean, message: string? }
	if isSavedChoice(self, selected) then
		self.store.memoryCurrent = selected
		return { ok = true }
	end

	local saved = self.store:select(selected)
	self:refresh()
	return { ok = saved.ok, message = saved.message }
end

function Presets.create(self: Controller, kind: Creator.Kind, id: string?, expected: string?): Result
	if self.closed or self.busy then
		return { ok = false, message = "A preset operation is already active or the editor is closed." }
	end

	local selection, epoch, point = table.clone(self.ports.selection()), self.epoch, self.ports.insertPoint()
	local available, unavailable = Creator.availability(kind, selection)
	if not available then
		return { ok = false, message = unavailable }
	end

	local function current(): boolean
		return not self.closed
			and self.epoch == epoch
			and (not self.ports.allowed or self.ports.allowed())
			and sameSelection(selection, self.ports.selection())
	end

	if self.draft then
		local committed = self:commit()
		if not committed.ok then
			return committed
		end
	end

	return action(self, function(): Result
		if not current() then
			return { ok = false, message = "The creation context changed. Try again." }
		end

		if not self.ports.settle() then
			return { ok = false, message = "Finish or cancel the current edit before creating an effect." }
		end

		local preset, selected, invalid = record(self, id, expected)
		if not selected then
			return { ok = false, message = invalid }
		end

		if not current() then
			return { ok = false, message = "The creation context changed while reading the preset." }
		end

		local result = self.ports.create(kind, selection, point, preset, current)
		if not result.ok then
			return { ok = false, message = result.message }
		end

		-- Bind/select the created scene before a personal-settings read can
		-- yield. A late preference result must never steal a newer selection.
		local focused, focusProblem = true, nil
		local onCreated = self.ports.created
		if onCreated then
			focused, focusProblem = pcall(function()
				onCreated(result)
				return true
			end)
		end

		local saved = keepChoice(self, selected)

		return {
			ok = true,
			root = result.root,
			selected = result.selected,
			emitter = result.emitter,
			selectionSaved = saved.ok,
			message = (if saved.ok
				then result.message
				else result.message
					.. " Current preset could not be saved: "
					.. (saved.message or "settings unavailable")) .. (if focused
				then ""
				else " Editor focus could not be updated: " .. ErrorText.clean(focusProblem)),
		}
	end, "Creating")
end

function Presets.apply(self: Controller, id: string, expected: string?): Result
	if self.closed or self.busy then
		return { ok = false, message = "A preset operation is already active or the editor is closed." }
	end

	local target, context, epoch = self.ports.target(), self.ports.context(), self.epoch
	if not target then
		return { ok = false, message = "Open an emitter in the editor first." }
	end

	local function current(): boolean
		return not self.closed
			and self.epoch == epoch
			and self.ports.target() == target
			and self.ports.context() == context
			and (not self.ports.allowed or self.ports.allowed())
	end

	if self.draft then
		local committed = self:commit()
		if not committed.ok then
			return committed
		end
	end

	return action(self, function(): Result
		if not current() then
			return { ok = false, message = "The open emitter changed. Try again." }
		end

		if not self.ports.settle() then
			return { ok = false, message = "Finish or cancel the current edit before applying a preset." }
		end

		local preset, selected, invalid = record(self, id, expected)
		if not selected then
			return { ok = false, message = invalid }
		end

		if not current() then
			return { ok = false, message = "The open emitter changed while reading the preset." }
		end

		if preset and preset.group then
			return {
				ok = false,
				message = "Group presets create new effects; they cannot be applied to one emitter.",
			}
		end

		local stopped, blocked = self.ports.stop(target)
		if not stopped then
			return { ok = false, message = blocked or "Stop preview before applying a preset." }
		end

		if not preset then
			local classic = Instance.new("ParticleEmitter")
			classic.Rate, classic.Lifetime, classic.Texture =
				10, NumberRange.new(2), Defaults.normalizeTexture(self.ports.texture())
			local data, problem = Snapshot.capture(classic)

			classic:Destroy()

			if not data then
				return { ok = false, message = problem }
			end

			preset = { name = "Classic", data = data }
		end

		local chosen = assert(preset, "Classic emitter snapshot was not prepared")
		local applied = Apply.run(target, chosen.data, chosen.name, { guard = current })
		return { ok = applied.ok, message = applied.message }
	end, "Applying")
end

function Presets.picture(self: Controller, id: string): (string, Color3)
	if self.closed then
		return "", Color3.new(1, 1, 1)
	end

	if id == "classic" then
		return Defaults.normalizeTexture(self.ports.texture()), Color3.new(1, 1, 1)
	end

	local item = self.view and self.view.records[id]
	if not item or not item.payload or item.readonly then
		return "", Color3.new(1, 1, 1)
	end

	local texture, badTexture = Codec.decode(item.payload.emitter.properties.Texture)
	local color, badColor = Codec.decode(item.payload.emitter.properties.Color)
	if badTexture or badColor then
		return "", Color3.new(1, 1, 1)
	end

	return texture, color.Keypoints[1].Value
end

function Presets.close(self: Controller)
	self.closed, self.draft = true, nil
	self.epoch += 1
	self.store:close()
	self.storage:close()
	self.view = nil
end

return Presets
