--!strict
-- Follows changes of the emitters.
local Definitions = require(script.Parent.Parent.Parent.Shared.PropertyDefinitions)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Identity = require(script.Parent.Parent.Parent.Shared.ProductIdentity)
local Metadata = require(script.Parent.Parent.AuthoringMetadata)
local Timings = require(script.Parent.Parent.SpawnModeTimings)
local Collection = game:GetService("CollectionService")
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Watching = {}

local brightnessStorage = table.clone(Definitions.Brightness)

brightnessStorage.attribute = Identity.authoring.brightnessPayload

-- Incremental observers: a selection change only connects added members and
-- releases removed ones. Shared ancestors are reference counted.
function Watching.watcher(module: string, changed: (string?, ParticleEmitter?) -> ()): Contract.Watcher
	type Entry = { stops: { () -> () }, links: { RBXScriptConnection }, ancestors: { Instance } }

	local entries: { [ParticleEmitter]: Entry } = {}
	local ancestorLinks: { [Instance]: { count: number, links: { RBXScriptConnection } } } = {}
	local shared: { RBXScriptConnection } = {}
	local stopped = false
	local colorId, brightnessId = Definitions.Color.id, Definitions.Brightness.id
	local curves = module == "Curves" or module == "All"
	local emitterEdits = module == "Emitter" or module == "All"
	local textures = module == "Texture" or module == "All"
	local names: { [string]: { string } } = {}

	if curves then
		names = {
			Size = { Definitions.Size.id },
			Transparency = { Definitions.Transparency.id },
			Squash = { Definitions.Squash.id },
			Color = { colorId },
			Brightness = { brightnessId, colorId },
			LightInfluence = { brightnessId, Helpers.lightingKey },
			LightEmission = { Helpers.lightingKey },
		}
	end

	if emitterEdits then
		for _, property in { "Lifetime", "Rate", "Enabled" } do
			names[property] = { "Emitter" }
		end
	end

	if textures then
		for _, property in
			{
				"TextureContent",
				"Texture",
				"FlipbookLayout",
				"FlipbookSizeX",
				"FlipbookSizeY",
				"FlipbookFramerate",
				"FlipbookMode",
			}
		do
			names[property] = { "Texture" }
		end
	end

	local function structure()
		changed(nil, nil)
	end

	local function releaseAncestors(entry: Entry)
		for _, ancestor in entry.ancestors do
			local record = ancestorLinks[ancestor]
			if record then
				record.count -= 1
				if record.count == 0 then
					for _, link in record.links do
						link:Disconnect()
					end

					ancestorLinks[ancestor] = nil
				end
			end
		end

		table.clear(entry.ancestors)
	end

	local function bindAncestors(emitter: ParticleEmitter, entry: Entry)
		releaseAncestors(entry)
		local parent = emitter.Parent
		while parent and parent ~= game do
			local existing = ancestorLinks[parent]
			local record: { count: number, links: { RBXScriptConnection } }

			if existing then
				record = existing
			else
				record = { count = 0, links = {} }
				ancestorLinks[parent] = record
				table.insert(record.links, parent:GetPropertyChangedSignal("Name"):Connect(structure))

				if Schema.isPartContainer(parent) then
					table.insert(
						record.links,
						(parent :: BasePart):GetPropertyChangedSignal("Locked"):Connect(structure)
					)
				end
			end

			record.count += 1
			table.insert(entry.ancestors, parent)
			parent = parent.Parent
		end
	end

	local function add(emitter: ParticleEmitter)
		if stopped or entries[emitter] then
			return
		end

		local entry: Entry = { stops = {}, links = {}, ancestors = {} }
		entries[emitter] = entry
		local links, stops = entry.links, entry.stops
		table.insert(
			links,
			emitter.AncestryChanged:Connect(function()
				if entries[emitter] == entry then
					bindAncestors(emitter, entry)
					structure()
				end
			end)
		)

		table.insert(links, emitter:GetPropertyChangedSignal("Name"):Connect(structure))

		for property, ids in names do
			table.insert(
				links,
				emitter:GetPropertyChangedSignal(property):Connect(function()
					for _, id in ids do
						changed(id, emitter)
					end
				end)
			)
		end

		if curves then
			for _, def in Definitions.product do
				table.insert(
					stops,
					Metadata.observe(emitter, def, function()
						changed(def.id, emitter)
					end, true)
				)
			end

			local function exposureChanged()
				changed(brightnessId, emitter)
				changed(colorId, emitter)
			end

			table.insert(stops, Metadata.observe(emitter, brightnessStorage, exposureChanged, true))
			table.insert(stops, Metadata.observe(emitter, Definitions.Brightness, exposureChanged, true))

			for _, attribute in { "PFXBrightnessState", "PFXColorMode" } do
				table.insert(links, emitter:GetAttributeChangedSignal(attribute):Connect(exposureChanged))
			end
		end

		if emitterEdits then
			table.insert(
				links,
				emitter.AttributeChanged:Connect(function(key)
					if
						table.find(Schema.keys, key)
						or key == Timings.repeatMatchKey
						or key == "PFXLifeRange"
						or key == "PFXRangeOrder"
						or key == "EmitCount"
						or key == "EmitDelay"
						or key == "EmitDuration"
					then
						changed("Emitter", emitter)
					end
				end)
			)
		end

		bindAncestors(emitter, entry)
	end

	local function remove(emitter: ParticleEmitter)
		local entry = entries[emitter]
		if not entry then
			return
		end

		entries[emitter] = nil

		for _, stop in entry.stops do
			stop()
		end

		for _, link in entry.links do
			link:Disconnect()
		end

		releaseAncestors(entry)
	end

	if emitterEdits then
		local function tagChanged(instance: Instance)
			if entries[instance :: any] then
				changed("Emitter", instance :: any)
			end
		end

		for _, tag in { Schema.tag, Schema.legacyTag, Schema.burstTag, Schema.durationTag } do
			table.insert(shared, Collection:GetInstanceAddedSignal(tag):Connect(tagChanged))
			table.insert(shared, Collection:GetInstanceRemovedSignal(tag):Connect(tagChanged))
		end
	end

	return {
		add = add,
		remove = remove,

		stop = function()
			stopped = true
			local all = {}

			for emitter in entries do
				table.insert(all, emitter)
			end

			for _, emitter in all do
				remove(emitter)
			end

			for _, link in shared do
				link:Disconnect()
			end

			table.clear(shared)
		end,
	}
end

function Watching.watch(
	members: { ParticleEmitter },
	module: string,
	changed: (string?, ParticleEmitter?) -> ()
): () -> ()
	local watcher = Watching.watcher(module, changed)

	for _, emitter in members do
		watcher.add(emitter)
	end

	return watcher.stop
end

return Watching
