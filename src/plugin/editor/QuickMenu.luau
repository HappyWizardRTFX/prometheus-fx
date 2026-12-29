--!strict
local Registry = require(script.Parent.CommandRegistry)
local Codec = require(script.Parent.QuickFavoriteCodec)

local Menu = {}
Menu.__index = Menu

export type Item = { id: string, value: any?, target: any? }
export type Data = { version: number, items: { Item } }

export type Ports = {
	read: () -> (any, string?),
	patch: (any, any) -> (boolean, string?),
	record: (string, () -> boolean, () -> boolean) -> any,
}

local function clone(value: any): any
	if type(value) ~= "table" then
		return value
	end

	local result = {}

	for key, child in value do
		result[key] = clone(child)
	end

	return result
end

function Menu.same(a: any, b: any): boolean
	if type(a) ~= type(b) then
		return false
	end

	if type(a) ~= "table" then
		return a == b
	end

	for key, value in a do
		if not Menu.same(value, b[key]) then
			return false
		end
	end

	for key in b do
		if a[key] == nil then
			return false
		end
	end

	return true
end

export type Model = typeof(setmetatable({
	registry = nil :: any,
	ports = nil :: any,
	raw = nil :: any,
	data = nil :: any,
	readOnly = false,
	message = nil :: string?,
}, Menu))

function Menu.new(registry: Registry.Registry, ports: Ports): Model
	local self: Model = setmetatable({
		registry = registry,
		ports = ports,
		raw = nil,
		data = { version = Codec.version, items = {} },
		readOnly = false,
		message = nil,
	}, Menu)
	self:refresh()

	return self
end

-- Early Quick menu entries named the layout that created a track control.
-- Normalize the editable copy only. Undo and compare-before-write keep the raw record.
local trackActions: { [string]: boolean } =
	{ Expand = true, Delete = true, Mute = true, ValueMode = true, Timing = true }

local function normalizeTrackIds(items: { any })
	local seen: { [string]: { any } } = {}
	local duplicates = {}

	for index, item in items do
		if type(item) ~= "table" or type(item.id) ~= "string" then
			continue
		end

		local layout, track, action = item.id:match("^Emitter%.(%a+)%.(%w+)%.(%a+)$")
		if
			(layout ~= "Cards" and layout ~= "Stack" and layout ~= "Track")
			or not track
			or (track ~= "Stream" and not track:match("^Burst%d+$"))
			or not action
			or not trackActions[action]
		then
			continue
		end

		local id = "Emitter.Track." .. track .. "." .. action
		item.id = id
		local prior: { any } = seen[id] or {}
		local duplicate = false

		for _, entry in prior do
			if Menu.same(entry.value, item.value) then
				duplicate = true
				break
			end
		end

		if duplicate then
			table.insert(duplicates, index)
		else
			table.insert(prior, item)
			seen[id] = prior
		end
	end

	for i = #duplicates, 1, -1 do
		table.remove(items, duplicates[i])
	end
end

local function normalizeCurveIds(items: { any })
	local byId: { [string]: { any } } = {}
	local duplicates = {}

	for index, item in items do
		local target = if type(item) == "table" and type(item.id) == "string"
			then Codec.target(item.id)
			else nil
		if
			not target
			or target.kind ~= "Curve"
			or (item.target ~= nil and not Menu.same(item.target, target))
		then
			continue
		end

		item.id = Codec.curveId(target.presetId)
		item.target = Codec.target(item.id)
		local prior: { any } = byId[item.id] or {}
		local duplicate = false

		for _, first in prior do
			if Menu.same(first, item) then
				duplicate = true
				break
			end
		end

		if duplicate then
			table.insert(duplicates, index)
		else
			table.insert(prior, item)
			byId[item.id] = prior
		end
	end

	for i = #duplicates, 1, -1 do
		table.remove(items, duplicates[i])
	end
end

function Menu.project(self: Model, raw: any, message: string?): boolean
	self.raw, self.message = clone(raw), message
	self.readOnly = message ~= nil or (raw ~= nil and not Codec.valid(raw))
	self.data = if not self.readOnly and raw ~= nil
		then clone(raw)
		else { version = Codec.version, items = {} }
	normalizeTrackIds(self.data.items)

	normalizeCurveIds(self.data.items)

	for _, item in self.data.items do
		if type(item) == "table" and type(item.id) == "string" then
			if item.id:match("^Emitter%a+%.Add%.Burst$") then
				item.id = "Emitter.AddBurst"
			elseif item.id:match("^Color%.Preset%.") then
				item.id = "Color.Gradient:" .. item.id:sub(14)
			end
		end
	end

	return not self.readOnly
end

function Menu.refresh(self: Model): boolean
	return self:project(self.ports.read())
end

local function commit(self: Model, desired: any, silent: boolean?): boolean
	if self.readOnly or Menu.same(self.raw, desired) then
		return false
	end

	local before, after = clone(self.raw), clone(desired)
	after.version = Codec.version
	local ok, message = self.ports.patch(before, after)
	self.message = message

	if not ok then
		self:refresh()
		self.message = message
		return false
	end

	self.raw, self.data = clone(after), clone(after)

	if silent then
		return true
	end

	local function patch(expected: any, wanted: any): boolean
		local applied, failure = self.ports.patch(expected, wanted)
		self.message = failure

		if applied then
			self:refresh()
		end

		return applied
	end

	self.ports.record("Change Quick Favorites", function()
		return patch(after, before)
	end, function()
		return patch(before, after)
	end)

	return true
end

function Menu.contains(self: Model, id: string, value: any?): number?
	id = Codec.canonicalId(id)

	for index, item in self.data.items do
		if type(item) == "table" and item.id == id and Menu.same(item.value, value) then
			return index
		end
	end

	return nil
end

function Menu.add(self: Model, id: string, value: any?): boolean
	id = Codec.canonicalId(id)
	local command = self.registry:lookup(id)
	if
		not command
		or not Registry.quickEligible(id)
		or command.removed
		or Codec.retired(id)
		or not Codec.value(value)
		or self:contains(id, value)
	then
		return false
	end

	if command.kind == "choice" and value ~= nil then
		local known = false

		for _, option in command.options or {} do
			if Menu.same(option.value, value) then
				known = true
				break
			end
		end

		if not known then
			return false
		end
	end

	local data = clone(self.data)
	table.insert(data.items, { id = id, value = value, target = Codec.target(id) })
	return commit(self, data)
end

function Menu.forgetDeletedEffect(self: Model, presetId: string): boolean
	if not self:refresh() then
		return false
	end

	local id = Codec.effectId(presetId)
	local data = clone(self.data)
	for index = #data.items, 1, -1 do
		local item = data.items[index]
		if
			type(item) == "table"
			and item.id == id
			and (item.target == nil or Menu.same(item.target, Codec.target(id)))
		then
			table.remove(data.items, index)
		end
	end

	return #data.items < #self.data.items and commit(self, data, true)
end

function Menu.remove(self: Model, index: number): boolean
	if index < 1 or index > #self.data.items then
		return false
	end

	local data = clone(self.data)
	local removed = table.remove(data.items, index)
	local target = if type(removed) == "table" and type(removed.id) == "string"
		then Codec.target(removed.id)
		else nil
	if target and target.kind == "Curve" and (removed.target == nil or Menu.same(removed.target, target)) then
		for other = #data.items, 1, -1 do
			local item = data.items[other]
			if
				type(item) == "table"
				and item.id == removed.id
				and (item.target == nil or Menu.same(item.target, target))
				and Menu.same(item.value, removed.value)
			then
				table.remove(data.items, other)
			end
		end
	end

	return commit(self, data)
end

function Menu.move(self: Model, from: number, to: number): boolean
	if from == to or from < 1 or to < 1 or from > #self.data.items or to > #self.data.items then
		return false
	end

	local data = clone(self.data)
	table.insert(data.items, to, table.remove(data.items, from))
	return commit(self, data)
end

function Menu.rows(self: Model, _query: string?): { any }
	local rows = {}
	local shownCurves: { [string]: boolean } = {}
	local context = self.registry.context()

	for index, item in self.data.items do
		local id = if type(item) == "table" and type(item.id) == "string" then item.id else ""
		local value = if id ~= "" then item.value else nil
		local command = if id ~= "" then self.registry:lookup(id) else nil
		local title = Registry.titleResolved(command, value)
			or (if id ~= "" then id else "Unavailable favorite")

		local target = Codec.target(id)
		if command and command.removed and (item.target == nil or Menu.same(item.target, target)) then
			continue
		end

		local reason = Codec.retired(id)

		if not Registry.quickEligible(id) then
			reason = "This action is unavailable in Quick Favorites."
		end

		if type(item) == "table" and item.target ~= nil and not Menu.same(item.target, target) then
			reason = "The saved target is unavailable."
		end

		local allowed = false

		if not reason and command and Codec.value(value) then
			allowed, reason = self.registry:pollResolved(context, command, value)
		elseif not reason then
			reason = "This saved action is unavailable."
		end

		if
			target
			and target.kind == "Curve"
			and target.property == nil
			and value == nil
			and (item.target == nil or Menu.same(item.target, target))
		then
			if shownCurves[id] then
				continue
			end

			shownCurves[id] = true
		end

		local optionIcon

		if command and command.kind == "choice" and value ~= nil then
			for _, option in command.options or {} do
				if option.value == value then
					optionIcon = option.icon
					break
				end
			end
		end

		table.insert(rows, {
			index = index,
			id = id,
			value = value,
			target = target,
			title = title,
			command = command,
			icon = optionIcon or (if command then command.icon else nil),
			thumbnail = if command then command.thumbnail else nil,
			thumbnailTint = if command then command.thumbnailTint else nil,
			gradientThumbnail = if command then command.gradientThumbnail else nil,
			current = allowed
				and command ~= nil
				and command.kind == "choice"
				and value ~= nil
				and command.value ~= nil
				and command.value(context) == value,
			allowed = allowed,
			reason = reason,
			submenu = command ~= nil and command.kind == "choice" and value == nil,
		})
	end

	return rows
end

return Menu
