--!strict
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Types = require(script.Parent.Parent.Shared.Types)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local Sources = require(script.Parent.Parent.Shared.curves.ValueSource)
local Gradient = require(script.Parent.Parent.Shared.curves.ColorGradient)
local Session = require(script.Parent.Parent.editor.EditorSession)
local Store = require(script.Parent.DocumentStore)
local Metadata = require(script.Parent.AuthoringMetadata)
local ColorLighting = require(script.Parent.ColorLighting)
local ColorStorage = require(script.Parent.BrightnessStorage)
local PropertyBinding = require(script.Parent.PropertyBinding)
local Temporary = require(script.Parent.TemporaryPreview)
local Timings = require(script.Parent.SpawnModeTimings)
local Batch = require(script.Parent.BatchEdit)
local Collection = game:GetService("CollectionService")
local HttpService = game:GetService("HttpService")
local RunService = game:GetService("RunService")
local Group = {}
local brightnessStorage = table.clone(Definitions.Brightness)
brightnessStorage.attribute = Identity.authoring.brightnessPayload
Group.lightingKey = "EmitterLighting"
Group.previewLimit = 50

export type Member = {
	emitter: ParticleEmitter,
	parent: Instance?,
	label: string,
	blocked: string?,
	native: any,
	nativeDetails: string?,
	details: { [string]: string }?,
	burstCount: number?,
	streamCount: number?,
	controlled: boolean?,
	metadata: string?,
	source: Types.ValueSource?,
	lighting: ColorLighting.Controller?,
	exposure: Session.Exposure?,
	-- Comparison memo: valid while both this entry and the compared primary entry are reused.
	comparedWith: Member?,
	differs: boolean?,
}

export type Roster = {
	size: number,
	eligible: { Member },
	skipped: { Member },
	primary: ParticleEmitter?,
	target: ParticleEmitter?,
	differences: { Member },
	nativeCount: number,
	lead: Member?,
	entries: { [ParticleEmitter]: Member },
	reads: number,
}

-- Additions of any size retain the first clicked emitter. Selection:Get can
-- report an entire new range at once, with no click history; only then use the
-- scene path, with the native list order breaking exact ties.
function Group.order()
	local samples: { ParticleEmitter } = {}
	local membership: { [Instance]: boolean } = {}
	local primary: ParticleEmitter? = nil
	local manual: ParticleEmitter? = nil
	local function set(roots: { Instance }, verified: { [Instance]: boolean }?): boolean
		local current: { [Instance]: boolean } = verified or {}
		local selected: { ParticleEmitter }
		if verified then
			-- The resolver verified that every selected root is an emitter.
			selected = roots :: any
		else
			selected = {}
			for _, instance in roots do
				if instance:IsA("ParticleEmitter") and not current[instance] then
					current[instance] = true
					table.insert(selected, instance)
				end
			end
		end
		local retained: { ParticleEmitter } = table.create(#selected)
		for _, instance in samples do
			if current[instance] then
				table.insert(retained, instance)
			end
		end
		local added = #selected - #retained
		if added == 0 and #retained == #samples then
			return false
		end
		local kept = #retained
		for _, instance in selected do
			if not membership[instance] then
				table.insert(retained, instance)
			end
		end
		samples, membership = retained, current
		if manual and not current[manual] then
			manual = nil
		end
		-- Owner rule (P-274/R-1007): the first clicked emitter stays primary while
		-- selected, even when a range is added. A departed primary passes to the next
		-- one in selection order. Only an entirely new selection uses the scene path.
		if not primary or not current[primary] then
			local best = samples[1]
			if kept == 0 and best then
				local path = best:GetFullName()
				for i = 2, #samples do
					local name = samples[i]:GetFullName()
					if name < path then
						best, path = samples[i], name
					end
				end
			end
			primary = best
		end
		return true
	end
	return {
		set = set,
		members = function(): { ParticleEmitter }
			return samples
		end,
		first = function(): ParticleEmitter?
			return manual or primary
		end,
		use = function(emitter: ParticleEmitter): boolean
			if not table.find(samples, emitter) then
				return false
			end
			manual = emitter
			return true
		end,
	}
end

function Group.blocked(emitter: ParticleEmitter): string?
	if not emitter:IsDescendantOf(game) or Temporary.is(emitter) then
		return "unavailable"
	end
	local ancestor = emitter.Parent
	while ancestor and ancestor ~= game do
		if Schema.isPartContainer(ancestor) and (ancestor :: BasePart).Locked then
			return "locked"
		end
		ancestor = ancestor.Parent
	end
	return nil
end

local function legacy(emitter: ParticleEmitter, def: Types.PropertyDefinition): boolean
	local old = (Identity.authoring.attributes :: { [string]: string })[def.attribute]
	if old and emitter:GetAttribute(old) ~= nil then
		return true
	end
	for _, child in emitter:GetChildren() do
		if child.Name == Metadata.legacyName then
			if child:GetAttribute(def.attribute) ~= nil or (old and child:GetAttribute(old) ~= nil) then
				return true
			end
		elseif child.Name == Metadata.name and old and child:GetAttribute(old) ~= nil then
			return true
		end
	end
	return false
end

function Group.numeric(definition: Types.PropertyDefinition): boolean
	return definition.valueType == "Scalar" and definition.property ~= "Brightness"
end

local function describeMember(emitter: ParticleEmitter, def: Types.PropertyDefinition?, label: string): Member
	local reason = Group.blocked(emitter)
	local entry: Member = {
		emitter = emitter,
		parent = emitter.Parent,
		label = label,
		blocked = reason,
		native = nil,
	}
	if not reason and def and legacy(emitter, def) then
		entry.blocked = "legacy import"
		return entry
	end
	if not reason and def and not Group.numeric(def) then
		local lighting = ColorLighting.new(emitter)
		local document, exposure, problem = lighting.groupDocument(def)
		if not document or not exposure then
			entry.blocked = problem or "unsupported data"
			return entry
		end
		entry.source, entry.exposure, entry.lighting = document.source, exposure, lighting
	elseif not reason and def then
		local binding = PropertyBinding.new(emitter, def)
		local data = binding.read()
		local doc: Types.Document?
		if not data.invalidMetadata then
			local issue
			if data.metadata then
				doc, issue = Store.effectiveAuthoring(data.metadata, def, data.native)
			end
			if not doc and not issue then
				doc = binding.importNative(data.native)
			end
		end
		if
			not doc
			or not doc.source.channels.value
			or doc.source.kind == "Channels"
			or not Store.validate(doc, def)
		then
			entry.blocked = "unsupported data"
			return entry
		end
		entry.native, entry.metadata, entry.source = (emitter :: any)[def.property], data.metadata, doc.source
	end
	return entry
end

local function sameDetails(a: { [string]: string }?, b: { [string]: string }?): boolean
	if a == b then
		return true
	end
	if not a or not b then
		return false
	end
	for key, value in a do
		if b[key] ~= value then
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

function Group.describe(
	members: { ParticleEmitter },
	anchor: ParticleEmitter?,
	def: Types.PropertyDefinition?,
	inspect: ((Member) -> ())?,
	previous: Roster?,
	dirty: { [ParticleEmitter]: boolean }?
): Roster
	local roster: Roster = {
		size = #members,
		eligible = {},
		skipped = {},
		differences = {},
		nativeCount = 0,
		entries = {},
		reads = 0,
	}
	local counts: { [string]: number } = {}
	for _, emitter in members do
		counts[emitter.Name] = (counts[emitter.Name] or 0) + 1
	end
	local primary: Member? = nil
	for _, emitter in members do
		local old = if previous then previous.entries[emitter] else nil
		local entry = old
		local name, parent = emitter.Name, emitter.Parent
		local label = if (counts[name] or 0) > 1 and parent
			then name .. " · " .. parent:GetFullName()
			else name
		if not entry or (dirty and dirty[emitter]) then
			local updated = describeMember(emitter, def, label)
			roster.reads += 1
			if inspect and not updated.blocked then
				inspect(updated)
			end
			entry = updated
		elseif entry.label ~= label then
			entry = table.clone(entry)
			entry.label = label
		end
		entry = assert(entry, "Missing group comparison member")
		roster.entries[emitter] = entry
		if not roster.target and emitter:IsDescendantOf(game) then
			roster.target = emitter
		end
		if entry.blocked then
			table.insert(roster.skipped, entry)
		else
			table.insert(roster.eligible, entry)
			if not primary or emitter == anchor then
				primary = entry
			end
			if def and Group.numeric(def) and not entry.metadata then
				roster.nativeCount += 1
			end
		end
	end
	if primary then
		roster.primary, roster.target, roster.lead = primary.emitter, primary.emitter, primary
		for _, entry in roster.eligible do
			if entry ~= primary then
				-- Entries are immutable once described, so a pair compared before is still valid.
				if entry.comparedWith ~= primary then
					entry.comparedWith = primary
					entry.differs = entry.native ~= primary.native
						or entry.nativeDetails ~= primary.nativeDetails
						or not sameDetails(entry.details, primary.details)
						or (
							entry.source ~= nil
							and primary.source ~= nil
							and not Sources.sameShape(entry.source, primary.source)
						)
				end
				if entry.differs then
					table.insert(roster.differences, entry)
				end
			end
		end
	end
	return roster
end

function Group.inspectTexture(entry: Member)
	local emitter = entry.emitter
	local rate = emitter.FlipbookFramerate
	entry.native = emitter.TextureContent
	local custom = emitter.FlipbookLayout == Enum.ParticleFlipbookLayout.Custom
	entry.details = {
		Texture = if emitter.TextureContent.SourceType == Enum.ContentSourceType.Object
			then "From Disk"
			else emitter.TextureContent.Uri,
		FlipbookLayout = emitter.FlipbookLayout.Name,
		FlipbookSizeX = if custom then tostring(emitter.FlipbookSizeX) else nil,
		FlipbookSizeY = if custom then tostring(emitter.FlipbookSizeY) else nil,
		FlipbookFramerate = if rate.Min == rate.Max
			then tostring(rate.Min)
			else ("%g–%g"):format(rate.Min, rate.Max),
		FlipbookMode = emitter.FlipbookMode.Name,
	}
	entry.nativeDetails = string.format(
		"%s/%d/%d/%.17g/%.17g/%s",
		emitter.FlipbookLayout.Name,
		if custom then emitter.FlipbookSizeX else 0,
		if custom then emitter.FlipbookSizeY else 0,
		rate.Min,
		rate.Max,
		emitter.FlipbookMode.Name
	)
end

function Group.gradientSummary(source: Types.ValueSource): string
	local stops = Gradient.points(source)
	local first, last = stops[1], stops[#stops]
	return ("%d stops · #%s → #%s"):format(
		#stops,
		Color3.new(first.r, first.g, first.b):ToHex(),
		Color3.new(last.r, last.g, last.b):ToHex()
	)
end

export type Watcher = {
	add: (ParticleEmitter) -> (),
	remove: (ParticleEmitter) -> (),
	stop: () -> (),
}

-- Incremental observers: a selection change only connects added members and
-- releases removed ones. Shared ancestors are reference counted.
function Group.watcher(module: string, changed: (string?, ParticleEmitter?) -> ()): Watcher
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
			LightInfluence = { brightnessId, Group.lightingKey },
			LightEmission = { Group.lightingKey },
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

function Group.watch(
	members: { ParticleEmitter },
	module: string,
	changed: (string?, ParticleEmitter?) -> ()
): () -> ()
	local watcher = Group.watcher(module, changed)
	for _, emitter in members do
		watcher.add(emitter)
	end
	return watcher.stop
end

local Overrides = require(script.Parent.TextureOverrides)

local function previewCopy(source: ParticleEmitter, owned: Temporary.Owned): ParticleEmitter?
	local parent = source.Parent
	if
		not source:IsDescendantOf(workspace)
		or not parent
		or not (Schema.isPartContainer(parent) or parent:IsA("Attachment"))
	then
		return nil
	end
	local emitter = Instance.fromExisting(source) :: ParticleEmitter
	Overrides.appearance(source, emitter)
	emitter.Name = "Prometheus FX Group Preview"
	emitter.Archivable = false
	emitter.Enabled, emitter.Rate = false, 0
	for key in emitter:GetAttributes() do
		emitter:SetAttribute(key, nil)
	end
	for _, tag in emitter:GetTags() do
		emitter:RemoveTag(tag)
	end
	emitter:SetAttribute(Identity.temporary.attribute, true)
	owned[emitter] = true
	emitter.Parent = parent
	return emitter
end

local function silencePreview(copy: ParticleEmitter)
	pcall(function()
		copy.Enabled, copy.Rate = false, 0
		copy:Clear()
	end)
end

local function retirePreviews(owned: Temporary.Owned)
	if not Temporary.retireAll(owned) then
		-- Preserve foreign children when inline callbacks prevent safe retirement.
		for copy in owned do
			silencePreview(copy :: ParticleEmitter)
		end
	end
end

-- Scene-only gesture copies keep the real emitters outside the preview and
-- native Undo. Selection and ownership are checked before every draw.
function Group.previewStage(
	members: { ParticleEmitter },
	primary: ParticleEmitter,
	eligible: (ParticleEmitter) -> boolean,
	allowed: (ParticleEmitter) -> boolean,
	primaryOnly: boolean
)
	local copies: { [ParticleEmitter]: ParticleEmitter } = {}
	local owned: Temporary.Owned = {}
	local targets: { ParticleEmitter } = if primaryOnly then { primary } else members
	local function draw(apply: (ParticleEmitter, ParticleEmitter) -> ())
		for _, source in targets do
			if eligible(source) and allowed(source) then
				local copy = copies[source]
				if not copy then
					local ok, fresh = pcall(previewCopy, source, owned)
					if ok and fresh then
						copy, copies[source] = fresh, fresh
					end
				end
				if copy then
					Overrides.appearance(source, copy)
					apply(source, copy)
				end
			elseif copies[source] then
				local copy = copies[source]
				if owned[copy] and not Temporary.retire(owned, copy) then
					silencePreview(copy)
				end
				copies[source] = nil
			end
		end
	end
	return {
		draw = draw,
		close = function()
			retirePreviews(owned)
			table.clear(copies)
		end,
	}
end

export type CurvePorts = {
	current: () -> boolean,
	capture: () -> Roster,
	preview: (ParticleEmitter) -> boolean,
	started: () -> (),
	released: () -> (),
}

type Operation = {
	handle: string,
	label: string,
	roster: Roster,
	current: Session.Snapshot,
	value: NumberSequence?,
	artifact: Types.CompiledArtifact?,
	previewArtifacts: { [ParticleEmitter]: Types.CompiledArtifact },
	previewMembers: { Member },
	copies: { [ParticleEmitter]: ParticleEmitter },
	owned: Temporary.Owned,
	nextEmit: number,
	skipped: { string },
	primarySkipped: boolean?,
}

local function skippedMember(member: Member, def: Types.PropertyDefinition?): string?
	if member.emitter.Parent ~= member.parent then
		return "reparented"
	end
	return Group.blocked(member.emitter)
		or (if def and legacy(member.emitter, def) then "legacy import" else nil)
end

local function skippedNotice(skips: { string }): string?
	if #skips == 0 then
		return nil
	end
	local first = table.concat(skips, ", ", 1, math.min(3, #skips))
	return "Skipped " .. first .. (if #skips > 3 then (" and %d more"):format(#skips - 3) else "") .. "."
end

function Group.curveBinding(
	primary: ParticleEmitter,
	base: Session.PropertyBinding,
	def: Types.PropertyDefinition,
	ports: CurvePorts
): (Session.PropertyBinding, Session.History)
	local active: Operation? = nil
	local reconcile, notice = false, nil :: string?
	local binding = table.clone(base)
	binding.afterHistory = function()
		local force, message = reconcile, notice
		reconcile, notice = false, nil
		return force, message
	end
	local function skip(op: Operation, member: Member, reason: string)
		table.insert(op.skipped, member.label .. " (" .. reason .. ")")
		if member.emitter == primary then
			op.primarySkipped = true
		end
	end
	-- Keep in range and fit quality are settings. Only an edit gives members the primary curve.
	binding.preferenceOnly = true
	local numeric = Group.numeric(def)
	local function numberPlans(op: Operation, metadata: string, doc: Types.Document): { Batch.Plan }
		local value = assert(op.value, "The group edit has no compiled curve")
		local plans: { Batch.Plan } = {}
		local property = def.property
		for _, member in op.roster.eligible do
			local emitter = member.emitter
			local target = emitter :: any
			local blocked = skippedMember(member, def)
			if blocked then
				skip(op, member, blocked)
				continue
			end
			local before = member.metadata
			local latest, carrierInvalid = Metadata.read(emitter, def)
			if carrierInvalid or (latest ~= before and latest and not Store.decode(latest, def)) then
				skip(op, member, "invalid authoring storage")
				continue
			end
			local function unchanged(expected: string?): boolean
				local live, corrupt = Metadata.read(emitter, def)
				return not corrupt and live == expected
			end
			local fields: { Batch.Field } = {}
			if target[property] ~= value or member.native ~= value then
				table.insert(fields, {
					before = member.native,
					after = value,
					read = function()
						return target[property]
					end,
					write = function(nextValue)
						target[property] = nextValue
					end,
				})
			end
			local shape = member.source
			local replaceMetadata = not before
				or not shape
				or not Sources.sameShape(shape, doc.source)
				or (member.native ~= value and latest ~= nil)
			if replaceMetadata then
				table.insert(fields, {
					before = before,
					after = metadata,
					read = function()
						local live, invalid = Metadata.read(emitter, def)
						assert(not invalid, "Authoring storage changed during the edit.")
						return live
					end,
					write = function(nextValue)
						Metadata.write(emitter, def, nextValue)
					end,
				})
			end
			if #fields > 0 then
				table.insert(plans, {
					fields = fields,
					guard = function()
						return emitter.Parent == member.parent
							and Group.blocked(emitter) == nil
							and not legacy(emitter, def)
					end,
					preflight = function()
						return unchanged(before)
					end,
					verify = function()
						assert(
							unchanged(if replaceMetadata then metadata else before),
							"Authoring storage changed during the edit."
						)
					end,
				})
			end
		end
		return plans
	end
	local function colorPlans(op: Operation, doc: Types.Document): { Batch.Plan }
		local plans: { Batch.Plan } = {}
		local artifact = assert(op.artifact, "Missing compiled Color curve")
		for _, member in op.roster.eligible do
			local emitter = member.emitter
			local blocked = skippedMember(member, def)
			if blocked or not ColorLighting.validBrightnessStorage(emitter) then
				skip(op, member, blocked or "invalid authoring storage")
				continue
			end
			local lighting = assert(member.lighting, "Missing member Color controller")
			local before = assert(member.exposure, "Missing member Color exposure")
			local result = if emitter == primary
				then artifact
				else op.previewArtifacts[emitter] or lighting.groupArtifact(
					def,
					before,
					doc,
					artifact.revision
				)
			local plan = lighting.groupPlan(def, before, doc, result)
			local guard = plan.guard
			plan.guard = function()
				return guard() and not Group.blocked(emitter) and not legacy(emitter, def)
			end
			table.insert(plans, plan)
		end
		return plans
	end
	local function authored(op: Operation, metadata: string)
		local doc = assert(Store.decode(metadata, def), "The group edit has no authored curve")
		local plans = if numeric then numberPlans(op, metadata, doc) else colorPlans(op, doc)
		local count, problem = Batch.apply(plans, op.label, ports.current)
		assert(count, problem)
		if primary:IsDescendantOf(game) then
			op.current = base.read()
		end
	end
	binding.read = function()
		local op = active
		return if op then op.current else base.read()
	end
	binding.alive = function()
		return active ~= nil or base.alive()
	end
	binding.writable = function()
		return active ~= nil
			or (
				ports.current()
				and Group.blocked(primary) == nil
				and not legacy(primary, def)
				and (not base.writable or base.writable())
			)
	end
	binding.observe = function(callback)
		return base.observe(function()
			if not active then
				callback()
			end
		end)
	end
	binding.repeatEdit = function()
		local op = active
		return #(if op then op.roster else ports.capture()).differences > 0
	end
	binding.writeArtifact = function(artifact, document)
		local op = assert(active, "The group gesture has ended")
		op.artifact = artifact
		table.clear(op.previewArtifacts)
		if numeric then
			local points = assert(artifact.points, "The group edit needs native scalar keys")
			local keys: { NumberSequenceKeypoint } = {}
			for _, point in points do
				table.insert(keys, NumberSequenceKeypoint.new(point.t, point.value, point.envelope))
			end
			op.value = NumberSequence.new(keys)
			op.current.native = Store.native(points)
		else
			local points = assert(artifact.colorPoints, "Missing compiled Color keys")
			local after = table.clone(assert(op.current.exposure, "Missing primary Color exposure"))
			after.color = ColorStorage.sequence(points)
			after.brightness = artifact.brightness or after.brightness
			op.current.exposure = after
			op.current.native = if def.valueType == "Color"
				then Store.colorNative(points)
				else Store.native({
					{ t = 0, value = after.brightness, envelope = 0 },
					{ t = 1, value = after.brightness, envelope = 0 },
				})
		end
		local now = os.clock()
		local emit = now >= op.nextEmit
		if emit then
			op.nextEmit = now + 0.12
		end
		for _, member in op.previewMembers do
			local emitter = member.emitter
			if not ports.preview(emitter) or emitter.Parent ~= member.parent then
				continue
			end
			local copy = op.copies[emitter]
			if not copy then
				local ok, fresh = pcall(previewCopy, emitter, op.owned)
				if ok and fresh then
					op.copies[emitter] = fresh
					copy = fresh
				end
			end
			if copy then
				Overrides.appearance(emitter, copy)
				if numeric then
					(copy :: any)[def.property] = op.value
				else
					local result = artifact
					if emitter ~= primary then
						local lighting = assert(member.lighting, "Missing member Color controller")
						local before = assert(member.exposure, "Missing member Color exposure")
						result = lighting.groupArtifact(
							def,
							before,
							assert(document, "Missing Color document"),
							artifact.revision
						)
						op.previewArtifacts[emitter] = result
					end
					if result.colorPoints then
						copy.Color = ColorStorage.sequence(result.colorPoints)
						if result.brightness then
							copy.Brightness = result.brightness
						end
					end
				end
				if emit then
					copy:Emit(1)
				end
			end
		end
	end
	binding.writeCompoundMetadata = function(encoded, _before, _after, _artifact, pending)
		assert(not pending, "The group did not change because the curve exceeds native accuracy")
		authored(assert(active, "The group gesture has ended"), encoded)
	end
	binding.rollback = function() end
	return binding,
		{
			begin = function(label)
				if not ports.current() or active then
					return nil
				end
				local roster = ports.capture()
				if roster.primary ~= primary then
					return nil
				end
				local handle = "PFX.Group." .. HttpService:GenerateGUID(false)
				active = {
					handle = handle,
					label = label or ("Edit " .. def.property),
					roster = roster,
					current = table.clone(base.read()),
					copies = {},
					owned = {},
					previewArtifacts = {},
					previewMembers = if roster.size > Group.previewLimit
						then { roster.entries[primary] }
						else roster.eligible,
					nextEmit = 0,
					skipped = {},
				}
				ports.started()
				return handle
			end,
			finish = function(handle)
				local op = active
				if not op or op.handle ~= handle then
					return
				end
				active = nil
				reconcile, notice = op.primarySkipped == true, skippedNotice(op.skipped)
				retirePreviews(op.owned)
				ports.released()
			end,
		}
end

function Group.lightingRoster(members: { ParticleEmitter }, primary: ParticleEmitter?): Roster
	return Group.describe(members, primary, nil, function(entry)
		local model = ColorLighting.new(entry.emitter)
		local _, exposure, reason = model.groupDocument(Definitions.Color)
		entry.lighting, entry.exposure, entry.blocked = model, exposure, reason
	end)
end

function Group.applyLighting(
	roster: Roster,
	name: string,
	value: number,
	current: () -> boolean,
	label: string?
): (boolean, string?)
	local ok, problem = pcall(function()
		local plans: { Batch.Plan } = {}
		local skipped: { string } = {}
		for _, member in roster.eligible do
			local emitter = member.emitter
			local blocked = skippedMember(member, nil)
			if blocked or not ColorLighting.validBrightnessStorage(emitter) then
				table.insert(skipped, member.label .. " (" .. (blocked or "invalid authoring storage") .. ")")
				continue
			end
			local model = assert(member.lighting, "Missing group lighting target")
			local before = assert(member.exposure, "Missing group lighting exposure")
			local plan = model.groupLighting(before, name, value)
			local guard = plan.guard
			plan.guard = function()
				return guard() and Group.blocked(emitter) == nil
			end
			table.insert(plans, plan)
		end
		local count, failure = Batch.apply(
			plans,
			label or (if name == "LightEmission" then "Light emission" else "Light influence"),
			current
		)
		assert(count, failure)
		return skippedNotice(skipped)
	end)
	return ok, if ok then problem else ErrorText.clean(problem)
end

function Group.beginEmission(
	roster: Roster,
	current: () -> boolean,
	preview: (ParticleEmitter) -> boolean,
	completed: (boolean, string?) -> ()
): ColorLighting.EmissionGesture?
	if not current() or #roster.eligible == 0 then
		return nil
	end
	local value: number? = nil
	local dirty, active = false, true
	local copies: { [ParticleEmitter]: ParticleEmitter } = {}
	local owned: Temporary.Owned = {}
	local nextEmit = 0
	local candidates: { Member } = if roster.size > Group.previewLimit
		then (if roster.lead then { roster.lead } else {})
		else roster.eligible
	local heartbeat = RunService.Heartbeat:Connect(function()
		local latest = value
		if not active or not dirty or latest == nil or not current() then
			return
		end
		dirty = false
		local now = os.clock()
		local emit = now >= nextEmit
		if emit then
			nextEmit = now + 0.12
		end
		for _, member in candidates do
			local emitter = member.emitter
			if emitter.Parent == member.parent and preview(emitter) then
				local copy = copies[emitter]
				if not copy then
					local ok, made = pcall(previewCopy, emitter, owned)
					if ok and made then
						copies[emitter], copy = made, made
					end
				end
				if copy then
					Overrides.appearance(emitter, copy)
					copy.LightEmission = latest
					if emit then
						copy:Emit(1)
					end
				end
			end
		end
	end)
	return {
		move = function(valueToApply)
			if not active or not (valueToApply >= 0 and valueToApply <= 1) then
				return false
			end
			value, dirty = valueToApply, true
			return true
		end,
		finish = function(cancel)
			if not active then
				return
			end
			active = false
			heartbeat:Disconnect()
			retirePreviews(owned)
			local ok, problem = true, nil
			local latest = value
			if not cancel and current() and latest ~= nil then
				ok, problem = Group.applyLighting(roster, "LightEmission", latest, current)
			end
			completed(ok, problem)
		end,
	}
end

return Group
