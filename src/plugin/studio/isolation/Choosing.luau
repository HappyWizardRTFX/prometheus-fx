--!strict
-- Turns eyes and Solo on and off.
local Temporary = require(script.Parent.Parent.TemporaryPreview)
local Targets = require(script.Parent.Parent.EffectTargets)
local Context = require(script.Parent.Context)

local Choosing = {}

local function same(a: Context.Mask?, b: Context.Mask): boolean
	if not a then
		return false
	end

	for emitter in a do
		if not b[emitter] then
			return false
		end
	end

	for emitter in b do
		if not a[emitter] then
			return false
		end
	end

	return true
end

-- Reads which emitters must play.
function Choosing.createReads(solo: Context.Context)
	local root = solo.root

	local function selected(objects: { Instance }): Context.Mask
		return Targets.collect("Selection", objects, root).membership
	end
	solo.selected = selected

	local function desired(emitter: ParticleEmitter): boolean?
		if solo.state.global == nil and next(solo.state.groups) == nil then
			return nil
		end

		if solo.state.excluded[emitter] or Temporary.marked(emitter) then
			return nil
		end

		if solo.state.global then
			return solo.state.global[emitter] == true
		end

		local effect = Targets.effectRoot(emitter, root)
		local mask = if effect then solo.state.groups[effect] else nil
		return if mask then mask[emitter] == true else nil
	end
	solo.desired = desired

	local function isSoloed(emitter: ParticleEmitter): boolean
		if solo.state.global then
			return solo.state.global[emitter] == true
		end

		local effect = if next(solo.state.groups) ~= nil then Targets.effectRoot(emitter, root) else nil
		local mask = if effect then solo.state.groups[effect] else nil

		return mask ~= nil and mask[emitter] == true
	end
	solo.isSoloed = isSoloed
end

-- Creates the functions behind the eyes and Solo.
function Choosing.create(solo: Context.Context)
	local root = solo.root
	local selected = solo.selected
	local transact = solo.transact

	-- Where Solo mutes other emitters: the effects of the chosen ones, or the whole place.
	local function areasOf(mask: Context.Mask, localOnly: boolean): { [Instance]: boolean }
		if not localOnly then
			return { [root] = true }
		end

		local areas: { [Instance]: boolean } = {}

		for emitter in mask do
			local area = Targets.effectRoot(emitter, root)
			if area then
				areas[area] = true
			end
		end

		return areas
	end

	local function hasOthers(areas: { [Instance]: boolean }, mask: Context.Mask): boolean
		for area in areas do
			for _, object in area:QueryDescendants("ParticleEmitter") do
				if object:IsA("ParticleEmitter") and not mask[object] and not Temporary.is(object) then
					return true
				end
			end
		end

		return false
	end

	-- A Solo that mutes no one would only light every eye. It turns the Solo of these
	-- effects off instead, and a local Solo of another effect stays as it is.
	local function stopPointlessSolo(
		areas: { [Instance]: boolean },
		mask: Context.Mask,
		localOnly: boolean
	): (boolean, string)
		local covers = solo.state.global ~= nil

		for area in solo.state.groups do
			covers = covers or not localOnly or areas[area] == true
		end

		if not covers then
			return false, Context.NO_OTHER_EMITTERS
		end

		return transact(if localOnly then "Solo local emitters" else "Solo emitters", function()
			solo.state.global = nil

			if localOnly then
				for area in areas do
					solo.state.groups[area] = nil
				end
			else
				solo.state.groups = {}
			end

			solo.forgetReleased(mask)
		end)
	end

	local function toggle(objects: { Instance }, localOnly: boolean, skipEmpty: boolean?): (boolean, string)
		if solo.recoveryIssue ~= "" then
			return false, solo.recoveryIssue
		end

		local mask = selected(objects)
		if not next(mask) then
			return false, "Select emitters or a world object containing emitters."
		end

		if skipEmpty then
			local areas = areasOf(mask, localOnly)
			if not hasOthers(areas, mask) then
				return stopPointlessSolo(areas, mask, localOnly)
			end
		end

		return transact(if localOnly then "Solo local emitters" else "Solo emitters", function()
			-- A new Solo applies to every emitter, including those released earlier.
			table.clear(solo.state.excluded)

			if not localOnly then
				solo.state.global = if same(solo.state.global, mask) then nil else mask
				solo.state.groups = {}
				return
			end

			local groups: { [Instance]: Context.Mask } = {}

			for emitter in mask do
				local parent = Targets.effectRoot(emitter, root)
				if parent then
					groups[parent] = groups[parent] or {}
					groups[parent][emitter] = true
				end
			end

			local identical = solo.state.global == nil

			for parent, group in groups do
				identical = identical and same(solo.state.groups[parent], group)
			end

			for parent in solo.state.groups do
				identical = identical and groups[parent] ~= nil
			end

			solo.state.global, solo.state.groups = nil, if identical then {} else groups
		end)
	end
	solo.toggle = toggle

	local function pruneMask(mask: Context.Mask?): Context.Mask?
		if not mask then
			return nil
		end

		local live: Context.Mask = {}

		for emitter in mask do
			if emitter.Parent ~= nil and emitter:IsDescendantOf(root) then
				live[emitter] = true
			end
		end

		return if next(live) then live else nil
	end

	local function mark(mask: Context.Mask, emitter: ParticleEmitter, on: boolean)
		if on then
			mask[emitter] = true
		else
			mask[emitter] = nil
		end
	end

	-- The eyes edit the Solo that is on. A local Solo keeps its scope, so other
	-- effects stay audible; otherwise the global set changes. Removing the last
	-- emitter shows every emitter again.
	local function setSoloed(chosen: Context.Mask, on: boolean)
		local effects: { [ParticleEmitter]: Instance } = {}
		local staysLocal = solo.state.global == nil and next(solo.state.groups) ~= nil

		for emitter in chosen do
			local effect = Targets.effectRoot(emitter, root)
			if effect then
				effects[emitter] = effect
			else
				staysLocal = false
			end
		end

		if staysLocal then
			for emitter, effect in effects do
				local mask: Context.Mask = pruneMask(solo.state.groups[effect]) or {}
				mark(mask, emitter, on)

				if next(mask) then
					solo.state.groups[effect] = mask
				else
					solo.state.groups[effect] = nil
				end
			end
		else
			local mask: Context.Mask = pruneMask(solo.state.global) or {}

			for emitter in chosen do
				mark(mask, emitter, on)
			end

			solo.state.global = if next(mask) then mask else nil
			solo.state.groups = {}
		end

		solo.forgetReleased(chosen)
	end

	-- One eye of the Selection card.
	local function soloOne(emitter: Instance): (boolean, string)
		if solo.recoveryIssue ~= "" then
			return false, solo.recoveryIssue
		end

		local mask = selected({ emitter })
		if not mask[emitter :: any] then
			return false, "Solo works only for emitters in Workspace."
		end

		return transact("Solo emitter", function()
			setSoloed({ [emitter :: ParticleEmitter] = true }, not solo.isSoloed(emitter :: ParticleEmitter))
		end)
	end
	solo.soloOne = soloOne

	local function soloAll(emitters: { Instance }, on: boolean): (boolean, string)
		if solo.recoveryIssue ~= "" then
			return false, solo.recoveryIssue
		end

		local mask = selected(emitters)
		if not next(mask) then
			return false, "Solo works only for emitters in Workspace."
		end

		return transact(if on then "Solo all" else "Unsolo all", function()
			setSoloed(mask, on)
		end)
	end
	solo.soloAll = soloAll
end

return Choosing
