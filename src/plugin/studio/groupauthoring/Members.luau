--!strict
-- Describes what the emitters have in common.
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Schema = require(script.Parent.Parent.Parent.Runtime.Schema)
local Sources = require(script.Parent.Parent.Parent.Shared.curves.ValueSource)
local Gradient = require(script.Parent.Parent.Parent.Shared.curves.ColorGradient)
local Store = require(script.Parent.Parent.DocumentStore)
local ColorLighting = require(script.Parent.Parent.ColorLighting)
local PropertyBinding = require(script.Parent.Parent.PropertyBinding)
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local Contract = require(script.Parent.Contract)
local Helpers = require(script.Parent.Helpers)

local Members = {}

-- Additions of any size retain the first clicked emitter. Selection:Get can
-- report an entire new range at once, with no click history; only then use the
-- scene path, with the native list order breaking exact ties.
function Members.order()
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

function Members.blocked(emitter: ParticleEmitter): string?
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

function Members.numeric(definition: Types.PropertyDefinition): boolean
	return definition.valueType == "Scalar" and definition.property ~= "Brightness"
end

local function describeMember(
	emitter: ParticleEmitter,
	def: Types.PropertyDefinition?,
	label: string
): Contract.Member
	local reason = Members.blocked(emitter)
	local entry: Contract.Member = {
		emitter = emitter,
		parent = emitter.Parent,
		label = label,
		blocked = reason,
		native = nil,
	}

	if not reason and def and Helpers.legacy(emitter, def) then
		entry.blocked = "legacy import"
		return entry
	end

	if not reason and def and not Members.numeric(def) then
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

function Members.describe(
	members: { ParticleEmitter },
	anchor: ParticleEmitter?,
	def: Types.PropertyDefinition?,
	inspect: ((Contract.Member) -> ())?,
	previous: Contract.Roster?,
	dirty: { [ParticleEmitter]: boolean }?
): Contract.Roster
	local roster: Contract.Roster = {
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

	local primary: Contract.Member? = nil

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

			if def and Members.numeric(def) and not entry.metadata then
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

function Members.inspectTexture(entry: Contract.Member)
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

function Members.gradientSummary(source: Types.ValueSource): string
	local stops = Gradient.points(source)
	local first, last = stops[1], stops[#stops]

	return ("%d stops · #%s → #%s"):format(
		#stops,
		Color3.new(first.r, first.g, first.b):ToHex(),
		Color3.new(last.r, last.g, last.b):ToHex()
	)
end

return Members
