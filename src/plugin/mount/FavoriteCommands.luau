--!strict
-- Favorites in the quick menu: what they change and when they may run.
local RunService = game:GetService("RunService")
local Selection = game:GetService("Selection")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local TextureId = require(script.Parent.Parent.studio.TextureId)
local TemporaryPreview = require(script.Parent.Parent.studio.TemporaryPreview)
local EffectCreator = require(script.Parent.Parent.studio.EffectCreator)
local GroupAuthoring = require(script.Parent.Parent.studio.GroupAuthoring)
local FavoriteActions = require(script.Parent.Parent.studio.FavoriteActions)
local SelectionEmitters = require(script.Parent.Parent.studio.SelectionEmitters)
local Context = require(script.Parent.Context)

local FavoriteCommands = {}

-- Finds the emitters a favorite applies to and guards them during the change.
function FavoriteCommands.create(app: Context.Context)
	local widget = app.widget
	local groupEdit = app.groupEdit
	local controller = app.controller

	local function favoriteTargets(bulk: boolean): ({ ParticleEmitter }?, string?)
		if not widget.Enabled or app.cleaned then
			return nil, "The editor is closed."
		end

		if RunService:IsRunning() then
			return nil, "This action is unavailable while the game runs."
		end

		if app.input.active or app.typing() or ChangeHistoryService:IsRecordingInProgress() then
			return nil, "Finish the current edit first."
		end

		-- The native selection can change before its deferred callback rebinds
		-- the panel. Hold writes until the editor knows the current selection.
		if not app.selectionIsCurrent() then
			return nil, "The selection changed. Try again."
		end

		local result = app.groupSelection.result
		local targets: { ParticleEmitter }

		local curveRoster = if not bulk
				and groupEdit.open
				and app.module == "Curves"
			then groupEdit.roster
			else nil
		if curveRoster and curveRoster.primary then
			targets = { curveRoster.primary }

			for _, row in curveRoster.eligible do
				if row.emitter ~= curveRoster.primary then
					table.insert(targets, row.emitter)
				end
			end
		elseif app.groupMode or (result and #result.members > 1) then
			if not bulk then
				return nil, "Select one emitter to apply this favorite."
			end

			if
				app.groupSelection.pending
				or not result
				or not SelectionEmitters.same(result.roots, Selection:Get())
			then
				return nil, "The selection changed. Try again."
			end

			local picked = app.groupCard.list.selection()
			targets = if #picked > 0 then picked else result.members
		else
			local target = controller.target
			if not target or not target:IsA("ParticleEmitter") then
				return nil, "Select an emitter"
			end

			targets = { target }
		end

		local eligible: { ParticleEmitter } = {}
		local firstProblem: string? = nil

		for _, target in targets do
			local problem = GroupAuthoring.blocked(target)

			if not target:IsDescendantOf(game) or TemporaryPreview.is(target) then
				problem = "The emitter moved or is temporary."
			end

			if problem then
				firstProblem = firstProblem or problem
			else
				table.insert(eligible, target)
			end
		end

		if #eligible == 0 or (curveRoster ~= nil and firstProblem ~= nil) then
			return nil, firstProblem
		end

		return eligible,
			if firstProblem then ("%d skipped (%s)"):format(#targets - #eligible, firstProblem) else nil
	end
	app.favoriteTargets = favoriteTargets

	local function favoriteGuard(
		targets: { ParticleEmitter },
		wholeCurve: boolean?
	): (() -> boolean, () -> boolean)
		local epoch, expectedTarget, roots = app.groupSelection.epoch, controller.target, Selection:Get()
		local result = app.groupSelection.result
		local grouped = app.groupMode or groupEdit.open
		local curveDefinition = if wholeCurve and groupEdit.open then app.definition else nil
		local picked = if grouped then app.groupCard.list.selection() else {}
		local parents: { [ParticleEmitter]: Instance? } = {}

		for _, target in targets do
			parents[target] = target.Parent
		end

		local function contextCurrent(): boolean
			return not app.cleaned
				and widget.Enabled
				and not RunService:IsRunning()
				and controller.target == expectedTarget
				and app.groupSelection.epoch == epoch
				and SelectionEmitters.same(roots, Selection:Get())
				and (not groupEdit.open or groupEdit.current())
				and (
					not grouped
					or (
						app.groupSelection.result == result
						and SelectionEmitters.same(picked, app.groupCard.list.selection())
					)
				)
		end

		return function()
			if not contextCurrent() then
				return false
			end

			for _, target in targets do
				if
					target.Parent ~= parents[target]
					or not target:IsDescendantOf(game)
					or TemporaryPreview.is(target)
					or GroupAuthoring.blocked(target) ~= nil
				then
					return false
				end
			end

			if curveDefinition then
				if app.module ~= "Curves" or app.definition ~= curveDefinition or not groupEdit.open then
					return false
				end

				local current = GroupAuthoring.describe(
					groupEdit.order.members(),
					groupEdit.order.first(),
					curveDefinition
				)
				if #current.eligible ~= #targets then
					return false
				end

				for _, row in current.eligible do
					if parents[row.emitter] == nil then
						return false
					end
				end
			end

			return true
		end,
			contextCurrent
	end
	app.favoriteGuard = favoriteGuard
end

-- Creates the favorites and finds a favorite by its command name.
function FavoriteCommands.connect(app: Context.Context)
	local commands = app.commands
	local preferences = app.preferences
	local groupEdit = app.groupEdit
	local getCreationMode = app.getCreationMode
	local favoriteTargets = app.favoriteTargets
	local favoriteGuard = app.favoriteGuard

	local favorites = FavoriteActions.new({
		plugin = app.pluginInstance,
		preferences = preferences,

		curves = function()
			return app.preferenceStore:readCurveLibrary(preferences)
		end,

		definition = function(property)
			return if property == Definitions.Brightness.property
				then Definitions.Brightness
				else app.propertyTargets[property]
		end,

		session = app.getSession,
		targets = favoriteTargets,
		guard = favoriteGuard,

		groupAuthoring = function()
			return groupEdit.open
		end,

		groupSelection = function()
			return app.groupMode or groupEdit.open
		end,

		textureApplied = function(id, targets)
			for _, target in targets do
				app.acknowledgeTextureRecent(target, id)
			end

			local saved = app.textureRecent.edit(function(values)
				return TextureId.push(values, id)
			end)
			if saved and not app.cleaned and app.textureEditor then
				app.textureEditor.refreshRecent()
			end
		end,
	})
	app.favorites = favorites

	local quickCodec = require(script.Parent.Parent.editor.QuickFavoriteCodec)
	app.quickCodec = quickCodec

	commands.resolve = function(id)
		if id:match("^Texture%.Flipbook") then
			app.ensureEditor("Texture")
			return commands.commands[id]
		end

		local target = quickCodec.target(id)
		if not target or target.kind ~= "EffectPreset" then
			return favorites.resolve(id, target)
		end

		local library = app.effectPresets.view
		local record = library and library.records[target.presetId]
		local classic = target.presetId == "classic"
		local removed = not classic
			and app.effectPresets.available
			and library ~= nil
			and not library.readonly
			and not record

		local texture, tint = app.effectPresets:picture(target.presetId)
		local title = if classic then "Classic" elseif record then record.name else "Effect preset"

		return {
			id = id,
			title = title,
			icon = "PresetCustom",
			thumbnail = if texture ~= "" then texture else nil,
			thumbnailTint = tint,
			kind = "action",
			group = "New",
			removed = removed,

			poll = function()
				if
					not app.effectPresets.available
					or (not classic and (not record or record.readonly or not record.payload))
				then
					return false, "Effect preset is unavailable."
				end

				local mode = getCreationMode()
				if record and record.payload and record.payload.group and mode == "Emitter" then
					return false, "Group presets create a Part or an Attachment."
				end

				return app.availableCreation(mode)
			end,

			run = function()
				local result =
					app.effectPresets:create(getCreationMode() :: EffectCreator.Kind, target.presetId)

				return if result.ok
					then FavoriteActions.changed("Created " .. title)
					else FavoriteActions.failure(result.message)
			end,
		}
	end

	FavoriteActions.registerEmitter(commands, app.spawnBinding, favoriteTargets, favoriteGuard)
end

return FavoriteCommands
