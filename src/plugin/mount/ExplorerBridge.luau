--!strict
-- Follows the Explorer selection and finds the emitters in it.
local Selection = game:GetService("Selection")
local TemporaryPreview = require(script.Parent.Parent.studio.TemporaryPreview)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local SelectionEmitters = require(script.Parent.Parent.studio.SelectionEmitters)
local Context = require(script.Parent.Context)

local ExplorerBridge = {}

-- Creates the functions that read the Explorer selection.
function ExplorerBridge.create(app: Context.Context)
	local explorerSelection = {}
	app.explorerSelection = explorerSelection

	do
		local EffectTargets = require(script.Parent.Parent.studio.EffectTargets)

		local recent: { Instance } = {}
		local singles: { [ParticleEmitter]: number } = {}
		setmetatable(singles, { __mode = "k" })

		local singleOrder = 0
		local lastAdded: ParticleEmitter? = nil
		local previousSelection: { [Instance]: boolean } = {}
		local function observePicks(selected: { Instance }, knownMembers: { [Instance]: boolean }?)
			local present: { [Instance]: boolean } = knownMembers or {}
			local temporary = TemporaryPreview.readScope()
			local added: ParticleEmitter? = nil

			for index = #selected, 1, -1 do
				local object = selected[index]

				if not knownMembers then
					present[object] = true
				end

				if
					not added
					and not previousSelection[object]
					and object:IsA("ParticleEmitter")
					and object:IsDescendantOf(game)
					and not temporary(object)
				then
					added = object

					if knownMembers then
						break
					end
				end
			end

			lastAdded = added or lastAdded
			previousSelection = present
			local single = selected[1]
			if
				#selected == 1
				and single:IsA("ParticleEmitter")
				and single:IsDescendantOf(game)
				and not temporary(single)
			then
				singleOrder += 1
				singles[single] = singleOrder
			end
		end

		local function confirmed(selected: { Instance }): SelectionEmitters.Result?
			local result = app.groupSelection and app.groupSelection.result
			if
				result
				and not app.groupSelection.pending
				and SelectionEmitters.same(result.roots, selected)
			then
				return result
			end

			return nil
		end

		local function target(selected: { Instance }, result: SelectionEmitters.Result?): Instance?
			if result then
				local members = result.members
				if #members == 1 then
					return members[1]
				end

				if #members > 1 then
					return nil
				end
			end

			if #selected ~= 1 then
				return nil
			end

			local object = selected[1]
			if not object:IsDescendantOf(game) or TemporaryPreview.is(object) then
				return nil
			end

			if object:IsA(app.definition.className) then
				return object
			end

			if not Schema.isPartContainer(object) and not object:IsA("Attachment") then
				return nil
			end

			local found: Instance? = nil

			for _, child in object:GetDescendants() do
				if child:IsA(app.definition.className) and not TemporaryPreview.is(child) then
					if found then
						return nil
					end

					found = child
				end
			end

			return found
		end

		function explorerSelection.target(current: { Instance }?): Instance?
			local selected = current or Selection:Get()
			return target(selected, confirmed(selected))
		end

		function explorerSelection.observe(
			grouped: boolean
		): ({ Instance }, Instance?, { [Instance]: boolean }?)
			local selected = Selection:Get()
			local result = confirmed(selected)

			-- A verified prepared leaf roster uses one immutable table for
			-- both roots and areas. Its membership already describes the picks.
			local known: { [Instance]: boolean }? = if result and result.roots == result.areas
				then result.membership :: any
				else nil
			observePicks(selected, known)

			local single = if grouped then nil else target(selected, result)

			if result and #result.members > 0 then
				recent = result.areas
			elseif single then
				recent = { single }
			end

			return selected, single, known
		end

		function explorerSelection.recallSingle(): { Instance }?
			local selected = Selection:Get()
			observePicks(selected)
			local newest, order = nil, 0
			local temporary = TemporaryPreview.readScope()

			for emitter, seenAt in pairs(singles) do
				if not emitter:IsDescendantOf(game) or temporary(emitter) then
					singles[emitter] = nil
				elseif seenAt > order then
					newest, order = emitter, seenAt
				end
			end

			if newest then
				return { newest :: Instance }
			end

			return explorerSelection.recall()
		end

		function explorerSelection.recall(): { Instance }?
			local selected = Selection:Get()
			observePicks(selected)

			if #selected > 1 and lastAdded and previousSelection[lastAdded] then
				local current = EffectTargets.collect("Selection", selected, game)
				local parent = EffectTargets.collect("Parent", { lastAdded }, game)
				local expanded: { Instance } = {}

				for _, emitter in current.members do
					table.insert(expanded, emitter)
				end

				for _, emitter in parent.members do
					if not current.membership[emitter] then
						table.insert(expanded, emitter)
					end
				end

				return expanded
			end

			local result = confirmed(selected)
			local roots = recent

			if
				result
				and #result.members > 0
				and (#selected ~= 1 or not selected[1]:IsA("ParticleEmitter"))
			then
				roots = result.areas
			elseif target(selected, result) then
				-- A currently selected emitter still uses the nearby selection scope.
				return nil
			elseif
				app.groupSelection.pending and SelectionEmitters.same(app.groupSelection.roots, selected)
			then
				return {}
			end

			local live = {}
			local temporary = TemporaryPreview.readScope()

			for _, root in roots do
				if root:IsDescendantOf(game) and not temporary(root) then
					table.insert(live, root)
				end
			end

			return live
		end
	end
end

return ExplorerBridge
