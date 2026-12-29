--!strict
-- Edits several selected emitters as one.
local Selection = game:GetService("Selection")
local Types = require(script.Parent.Parent.Shared.Types)
local SelectionSessionCoordinator = require(script.Parent.Parent.studio.SelectionSessionCoordinator)
local Draft = require(script.Parent.Parent.ui.TextDraft)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Session = require(script.Parent.Parent.editor.EditorSession)
local ColorLighting = require(script.Parent.Parent.studio.ColorLighting)
local GroupAuthoring = require(script.Parent.Parent.studio.GroupAuthoring)
local GroupDifferences = require(script.Parent.Parent.studio.GroupDifferences)
local SelectionEmitters = require(script.Parent.Parent.studio.SelectionEmitters)
local Context = require(script.Parent.Context)

local GroupEditing = {}

-- Collects the edited group and opens or closes group editing.
function GroupEditing.create(app: Context.Context)
	local groupEdit = app.groupEdit

	app.colorContext.setDefinition = function(nextDefinition: Types.PropertyDefinition)
		app.originalDefinition = nextDefinition
		app.definition = table.clone(nextDefinition)
		app.definition.keepInRange = if app.definition.valueType == "Scalar"
				and app.definition.id ~= Definitions.Brightness.id
			then app.preferences.keepInRange
			else nil

		app.resolveAccuracy()
		app.controller.definition = app.definition
	end

	groupEdit.primaryMember = function()
		local members, first = groupEdit.order.members(), groupEdit.order.first()
		if first and not GroupAuthoring.blocked(first) then
			return first
		end

		for _, member in members do
			if not GroupAuthoring.blocked(member) then
				return member
			end
		end

		return nil
	end

	groupEdit.clear = function()
		groupEdit.open = false
		groupEdit.gesture, groupEdit.previewRows = false, nil
		groupEdit.roster, groupEdit.models, groupEdit.targets = nil, nil, nil
		if groupEdit.chrome then
			groupEdit.chrome.hide()
		end

		groupEdit.cache = nil
		groupEdit.flushPending = false
		if groupEdit.unwatch then
			groupEdit.unwatch()
			groupEdit.unwatch = nil
		end

		if groupEdit.refreshJob then
			task.cancel(groupEdit.refreshJob)
			groupEdit.refreshJob = nil
		end
	end

	groupEdit.inspectSpawn = function(member)
		local config, key, reason, details, controlled = app.spawnBinding:groupInfo(member.emitter)
		member.native, member.blocked, member.details = key, reason, details
		member.burstCount = if config then #config.bursts else 0
		member.streamCount = if config and config.stream
			then 1 + (if config.moreStreams then #config.moreStreams else 0)
			else 0
		member.controlled = controlled
	end

	groupEdit.prepare = function(name, requested)
		local members, anchor = groupEdit.order.members(), requested or groupEdit.order.first()
		local key = if name == "Curves" then app.definition.id else name
		local cache = groupEdit.cache
		if cache and not groupEdit.flushPending and cache.members == members and cache.anchor == anchor then
			return cache.reports[key]
		end

		return GroupAuthoring.describe(
			members,
			anchor,
			if name == "Curves" then app.definition else nil,
			if name == "Texture"
				then GroupAuthoring.inspectTexture
				elseif name == "Emitter" then groupEdit.inspectSpawn
				else nil
		)
	end

	groupEdit.refresh = function(rewire, prepared)
		local members, anchor = groupEdit.order.members(), groupEdit.order.first()
		local active = if app.module == "Curves" then app.definition.id else app.module
		local cache = groupEdit.cache
		local flush = groupEdit.flushPending

		groupEdit.flushPending = false
		local rebuild = rewire or not cache or (flush and cache.rebuild)

		-- A changed member list or anchor reuses every unchanged description and observer.
		local reshaped = not rebuild and (cache.members ~= members or cache.anchor ~= anchor)
		if not rebuild and not reshaped and not flush then
			groupEdit.roster = cache.reports[active]
			return groupEdit.roster.target
		end

		local started = os.clock()

		if reshaped then
			local present: { [ParticleEmitter]: boolean } = {}

			for _, member in members do
				present[member] = true

				if not cache.present[member] then
					cache.watcher.add(member)
				end
			end

			for member in cache.present do
				if not present[member] then
					cache.watcher.remove(member)
				end
			end

			cache.present, cache.members, cache.anchor = present, members, anchor
		end

		if rebuild then
			if groupEdit.unwatch then
				groupEdit.unwatch()
			end

			cache = {
				members = members,
				anchor = anchor,
				reports = {},
				dirty = {},
				present = {},
			}

			for _, member in members do
				cache.present[member] = true
			end

			groupEdit.cache = cache
			local watcher = GroupAuthoring.watcher("All", function(id, member)
				if cache ~= groupEdit.cache or not groupEdit.open then
					return
				end

				if id and member then
					local pending = cache.dirty[id]
					if not pending then
						pending = {}
						cache.dirty[id] = pending
					end

					pending[member] = true
				else
					cache.rebuild = true
				end

				if groupEdit.refreshJob or groupEdit.gesture then
					return
				end

				groupEdit.refreshJob = task.delay(0.075, function()
					groupEdit.refreshJob = nil
					if not app.cleaned and groupEdit.open and not groupEdit.gesture then
						groupEdit.flushPending = true
						app.applySelection()
					end
				end)
			end)

			for _, member in members do
				watcher.add(member)
			end

			cache.watcher = watcher
			groupEdit.unwatch = watcher.stop
		end

		local function report(
			id: string,
			property: Types.PropertyDefinition?,
			inspect: ((GroupAuthoring.Member) -> ())?
		)
			local previous, dirty = cache.reports[id], cache.dirty[id]
			if not previous or dirty or reshaped then
				local current = if id == active and prepared
					then prepared
					else GroupAuthoring.describe(members, anchor, property, inspect, previous, dirty)
				groupEdit.metrics.reads[id] = (groupEdit.metrics.reads[id] or 0) + current.reads
				cache.reports[id] = current
			end
		end

		for _, property in Definitions.product do
			report(property.id, property)
		end

		report(Definitions.Brightness.id, Definitions.Brightness)
		report(GroupAuthoring.lightingKey, nil, function(member)
			local emitter = member.emitter
			local influence = string.format("%.12g", emitter.LightInfluence)
			local emission = string.format("%.12g", emitter.LightEmission)
			member.details = { LightInfluence = influence, LightEmission = emission }
			member.native = influence .. "|" .. emission
		end)

		report("Texture", nil, GroupAuthoring.inspectTexture)
		report("Emitter", nil, groupEdit.inspectSpawn)
		local snapshot = table.clone(cache.reports)
		groupEdit.models = {
			Curves = GroupDifferences.compute("Curves", snapshot),
			Emitter = GroupDifferences.compute("Emitter", snapshot),
			Texture = GroupDifferences.compute("Texture", snapshot),
		}

		table.clear(cache.dirty)
		groupEdit.roster = cache.reports[active]
		groupEdit.metrics.updates += 1
		groupEdit.metrics.elapsedMs = (os.clock() - started) * 1000

		return groupEdit.roster.target
	end
end

-- Keeps the group current during an edit and binds the selection sessions.
function GroupEditing.connect(app: Context.Context)
	local widget = app.widget
	local colorContext = app.colorContext
	local groupEdit = app.groupEdit
	local controller = app.controller

	groupEdit.current = function()
		return groupEdit.open
			and not app.cleaned
			and widget.Enabled
			and (groupEdit.gesture or SelectionEmitters.same(app.groupSelection.roots, Selection:Get()))
	end

	groupEdit.preview = function(member)
		-- A gesture may update a running layer, never start an idle neighbor.
		if not app.spawnPreview:loopingMember(member) or not app.isolation.allows(member) then
			return false
		end

		local picked = groupEdit.previewRows
		return not picked or next(picked) == nil or picked[member] == true
	end

	groupEdit.started = function()
		groupEdit.gesture = true
		local picked = {}

		for _, member in app.groupCard.list.selection() do
			picked[member] = true
		end

		groupEdit.previewRows = picked
	end

	groupEdit.released = function()
		groupEdit.gesture = false
		groupEdit.previewRows = nil
		task.defer(function()
			if not app.cleaned and groupEdit.open then
				groupEdit.flushPending = true
				app.applySelection()
			end
		end)
	end

	groupEdit.wrap = function(
		instance: ParticleEmitter,
		property: Types.PropertyDefinition,
		binding: Session.PropertyBinding
	): (Session.PropertyBinding, Session.History?)
		if app.module ~= "Curves" then
			local viewing = table.clone(binding)
			viewing.writable = function()
				return false
			end

			return viewing, nil
		end

		return GroupAuthoring.curveBinding(instance, binding, property, {
			current = groupEdit.current,

			capture = function()
				return GroupAuthoring.describe(groupEdit.order.members(), groupEdit.order.first(), property)
			end,

			preview = groupEdit.preview,
			started = groupEdit.started,
			released = groupEdit.released,
		})
	end

	local selectionSessions = SelectionSessionCoordinator.new({
		target = controller,
		spawn = app.spawnBinding,

		prepare = function()
			Draft.finishNumbers(app.physicalHost)
			app.wheel.finish(false)
			app.input:finish(true)

			if app.spawnEditor then
				app.spawnEditor.cancelDrafts()
			end
		end,

		apply = function(instance, picking)
			if app.paths then
				app.paths.invalidate()
			end

			if app.textureEditor then
				app.textureEditor.setContext(
					instance,
					app.module == "Texture" and widget.Enabled and not app.compact
				)
			end

			app.actionMessage = ""
			app.closeOverlays()
			app.bindTextureRecent(instance)

			if instance == app.cachedTarget then
				app.saveView()
			else
				app.cachedViews = {}
				app.cachedTarget = instance
			end

			if
				picking
				and not groupEdit.open
				and (
					app.definition.id == Definitions.Color.id
					or app.definition.id == Definitions.Brightness.id
				)
			then
				colorContext.setDefinition(
					if ColorLighting.mode(instance) == "Brightness"
						then Definitions.Brightness
						else Definitions.Color
				)

				colorContext.updatePresentation()
			end

			controller:bind(instance, if groupEdit.open then groupEdit.wrap else nil)
			app.attachSession(picking)
			app.pendingFit, app.pendingNormalize, app.pendingRefit = false, false, false
			app.render()
		end,
	})
	app.selectionSessions = selectionSessions

	app.bind = selectionSessions.bind
end

return GroupEditing
