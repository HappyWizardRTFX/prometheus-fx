--!strict
-- Viewing is pure. An actual property write moves only that property's owned
-- payload, retaining other properties, unknown extensions and foreign children.
local Types = require(script.Parent.Parent.Shared.Types)
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local EditorState = require(script.Parent.Parent.Runtime.EditorState)

local Metadata = { name = Identity.authoring.name, legacyName = Identity.authoring.legacyName }
local known: { [string]: boolean } = {}
local canonical: { [string]: string } = {}

for current, legacy in Identity.authoring.attributes :: { [string]: string } do
	known[current], known[legacy], canonical[legacy] = true, true, current
end

for _, key in
	{ "PFXColorMode", "PFXBrightnessCurve", "PFXBrightnessState", Identity.authoring.brightnessPayload }
do
	known[key] = true
end

function Metadata.ownsAttribute(key: string): boolean
	return known[key] == true
end

local function keys(definition: Types.PropertyDefinition): (string, string?)
	local current = canonical[definition.attribute] or definition.attribute
	return current, (Identity.authoring.attributes :: { [string]: string })[current]
end

local function locate(instance: Instance): ({ Instance }, boolean)
	local result: { Instance } = {}

	for _, name in { Metadata.name, Metadata.legacyName } do
		local found = false

		for _, child in instance:GetChildren() do
			if child.Name == name then
				if found or not child:IsA("Configuration") or child:GetAttribute("Format") ~= 1 then
					return result, true
				end

				found = true
				table.insert(result, child)
			end
		end
	end

	return result, false
end

type Slot = { object: Instance, key: string, before: any }

local function slots(
	instance: Instance,
	containers: { Instance },
	definition: Types.PropertyDefinition
): { Slot }
	local current, legacy = keys(definition)
	local objects = table.clone(containers)
	table.insert(objects, 1, instance)

	local result = {}

	for _, object in objects do
		table.insert(result, { object = object, key = current, before = object:GetAttribute(current) })

		if legacy then
			table.insert(result, { object = object, key = legacy, before = object:GetAttribute(legacy) })
		end
	end

	return result
end

function Metadata.read(instance: Instance, definition: Types.PropertyDefinition): (string?, boolean)
	local containers, invalid = locate(instance)
	if invalid then
		return nil, true
	end

	local found: string? = nil

	for _, slot in slots(instance, containers, definition) do
		local value = slot.before
		if value ~= nil then
			if type(value) ~= "string" or (found ~= nil and value ~= found) then
				return nil, true
			end

			found = value
		end
	end

	return found, false
end

local function removeEmpty(container: Instance)
	if container:GetAttribute("Format") ~= 1 or #container:GetChildren() > 0 or #container:GetTags() > 0 then
		return
	end

	for key in container:GetAttributes() do
		if key ~= "Format" then
			return
		end
	end

	container:Destroy()
end

function Metadata.write(
	instance: Instance,
	definition: Types.PropertyDefinition,
	value: string?,
	verify: (() -> ())?
)
	local containers, invalid = locate(instance)
	local _, corrupted = Metadata.read(instance, definition)
	assert(not invalid and not corrupted, "Conflicting or invalid authoring storage; original preserved")

	local current = keys(definition)
	local original = slots(instance, containers, definition)
	local _, legacy = keys(definition)
	local target: Instance? = nil

	for _, container in containers do
		if container.Name == Metadata.name then
			target = container
			break
		end
	end

	local created = false

	if not target and value ~= nil then
		local fresh = Instance.new("Configuration")
		fresh.Name = Metadata.name
		fresh:SetAttribute("Format", 1)
		target, created = fresh, true
	end

	local retired: { [Instance]: Instance } = {}

	local function canRetire(container: Instance): boolean
		if #container:GetChildren() > 0 or #container:GetTags() > 0 then
			return false
		end

		for key in container:GetAttributes() do
			if key ~= "Format" and key ~= current and key ~= legacy then
				return false
			end
		end

		return true
	end

	local changes: { { object: Instance, key: string, before: any, written: any } } = {}
	local function set(object: Instance, key: string, requested: any)
		local previous = object:GetAttribute(key)
		if previous == requested then
			return
		end

		table.insert(changes, { object = object, key = key, before = previous, written = requested })
		object:SetAttribute(key, requested)

		assert(
			object:GetAttribute(key) == requested,
			"Authoring storage changed during writing; external data preserved"
		)
	end

	local ok, problem = pcall(function()
		for _, container in containers do
			if (container ~= target or value == nil) and canRetire(container) then
				-- CHS restores the payload snapshot at deparenting, not earlier
				-- attribute edits on that removed carrier. Keep it intact.
				retired[container] = instance
				container.Parent = nil
			end
		end

		if target and not retired[target] then
			for _, slot in original do
				if slot.object == target and slot.key == current then
					assert(
						target:GetAttribute(current) == slot.before,
						"Authoring storage changed before writing"
					)
				end
			end

			set(target, current, value)

			if created then
				target.Parent = instance
			end
		end

		for _, slot in original do
			if retired[slot.object] then
				continue
			end

			if slot.object ~= target or slot.key ~= current then
				assert(
					slot.object:GetAttribute(slot.key) == slot.before,
					"Authoring storage changed before migration; external data preserved"
				)

				set(slot.object, slot.key, nil)
			end
		end

		local observed, bad = Metadata.read(instance, definition)
		assert(not bad and observed == value, "Authoring storage write did not match readback")

		if verify then
			verify()
		end
	end)

	if not ok then
		for i = #changes, 1, -1 do
			local change = changes[i]
			pcall(function()
				if change.object:GetAttribute(change.key) == change.written then
					change.object:SetAttribute(change.key, change.before)
				end
			end)
		end

		for container, parent in retired do
			pcall(function()
				if container.Parent == nil then
					container.Parent = parent
				end
			end)
		end

		if created and target and (target.Parent == instance or target.Parent == nil) then
			pcall(removeEmpty, target)
		end

		error(problem)
	end

	-- A deferred observer of the native write may publish its document on a
	-- different carrier after Commit. Relinquish only this exact publication.
	local published = target
	if published and value ~= nil and #changes > 0 then
		task.defer(function()
			if published.Parent ~= instance or published:GetAttribute(current) ~= value then
				return
			end

			local live, invalidCarriers = locate(instance)
			if invalidCarriers then
				return
			end

			local other: string? = nil

			for _, slot in slots(instance, live, definition) do
				if (slot.object ~= published or slot.key ~= current) and slot.before ~= nil then
					if type(slot.before) ~= "string" or (other and other ~= slot.before) then
						return
					end

					other = slot.before
				end
			end

			if other and other ~= value then
				published:SetAttribute(current, nil)
				removeEmpty(published)
			end
		end)
	end

	for _, container in containers do
		removeEmpty(container)
	end

	if target and value == nil then
		removeEmpty(target)
	end
end

function Metadata.observe(
	instance: Instance,
	definition: Types.PropertyDefinition,
	changed: () -> (),
	exactProperty: boolean?
): () -> ()
	local current, legacy = keys(definition)
	local active = true

	local function relevant(child: Instance): boolean
		return child.Name == Metadata.name or child.Name == Metadata.legacyName
	end

	local children: { RBXScriptConnection } = {}
	local function wire()
		for _, connection in children do
			connection:Disconnect()
		end

		table.clear(children)

		for _, child in instance:GetChildren() do
			local wasRelevant = relevant(child)
			table.insert(
				children,
				child:GetPropertyChangedSignal("Name"):Connect(function()
					if exactProperty and not wasRelevant and not relevant(child) then
						return
					end

					changed()
					task.defer(function()
						if active then
							wire()
						end
					end)
				end)
			)

			if wasRelevant then
				table.insert(
					children,
					child.AttributeChanged:Connect(function(attribute)
						if
							not exactProperty
							or attribute == current
							or attribute == legacy
							or attribute == "Format"
						then
							changed()
						end
					end)
				)
			end
		end
	end

	local function structure(child: Instance)
		if not active then
			return
		end

		wire()

		if not exactProperty or relevant(child) then
			changed()
		end
	end

	local connections = {
		instance:GetAttributeChangedSignal(current):Connect(changed),
		instance.ChildAdded:Connect(structure),
		instance.ChildRemoved:Connect(structure),
	}

	if legacy then
		table.insert(connections, instance:GetAttributeChangedSignal(legacy):Connect(changed))
	end

	wire()

	return function()
		active = false

		for _, connection in connections do
			connection:Disconnect()
		end

		for _, connection in children do
			connection:Disconnect()
		end
	end
end

function Metadata.strip(root: Instance)
	EditorState.stripAuthoring(root)
end

return Metadata
