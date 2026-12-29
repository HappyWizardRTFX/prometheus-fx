--!strict
-- Plays effects in the viewport and shows the card of a selected group.
local Selection = game:GetService("Selection")
local SpawnPreview = require(script.Parent.Parent.studio.SpawnPreview)
local GroupSelection = require(script.Parent.Parent.studio.GroupSelection)
local GroupAuthoring = require(script.Parent.Parent.studio.GroupAuthoring)
local GroupPreviewCard = require(script.Parent.Parent.ui.GroupPreviewCard)
local Context = require(script.Parent.Context)

local Preview = {}

-- Creates the viewport preview, the group selection and the playback controls.
function Preview.create(app: Context.Context)
	local widget = app.widget
	local groupEdit = app.groupEdit
	local isolation = app.isolation

	app.spawnPreview = SpawnPreview.new({ allowed = isolation.allows }, function(emitter)
		return app.spawnBinding:previewConfig(emitter)
	end, {
		limitEditHitches = true,

		previewWritable = function(force)
			return app.runtimeController:previewWritable(force)
		end,

		muted = function(emitter)
			local config = app.spawnBinding.config
			if emitter ~= app.spawnBinding.target or not config then
				return false
			end

			if not app.spawnBinding.controlled then
				return app.spawnBinding:isMuted("stream")
			end

			local count = (
				if config.stream then 1 + (if config.moreStreams then #config.moreStreams else 0) else 0
			) + #config.bursts

			return count > 0 and app.spawnBinding:mutedCount() == count
		end,

		selection = function()
			return Selection:Get()
		end,

		changed = function(message)
			app.spawnBinding.message = message

			if widget.Enabled then
				app.renderPending = true
			end
		end,
	})

	app.spawnPreview:setLabelVisible(app.preferences.textureCopyLabel)
	app.groupSelection = GroupSelection.new({
		reader = function(emitter)
			return app.spawnBinding:previewConfig(emitter)
		end,

		allowed = isolation.allows,

		changed = function()
			if app.applySelection then
				app.applySelection()
			end
		end,
	})

	local transport = require(script.Parent.Parent.studio.PreviewTransportController).new({
		scope = app.scope,
		binding = app.spawnBinding,
		preview = app.spawnPreview,

		visible = function()
			return widget.Enabled and not app.compact
		end,

		grouped = function()
			return app.groupMode
		end,

		groupRoots = function()
			local selected = if app.groupMode and app.groupCard then app.groupCard.list.selection() else {}
			return if #selected > 0 then selected else Selection:Get()
		end,

		playbackMembers = function()
			local selected = if app.groupCard then app.groupCard.list.selection() else {}
			local result = app.groupSelection.result
			return if #selected > 0 then selected elseif result then result.members else {}
		end,

		groupMembers = function()
			local targets = {}

			if groupEdit.open and groupEdit.roster then
				for _, member in groupEdit.roster.eligible do
					table.insert(targets, member.emitter)
				end
			end

			return targets
		end,

		cancelAction = function()
			if app.previewActions and (app.previewActions.pending or app.previewActions.flushing) then
				app.previewActions:cancel(true)
			end
		end,
	})
	app.transport = transport

	-- The header and the quick commands share one answer about what can play.
	local function canPreview(): (boolean, string?)
		if not app.groupMode then
			local target = app.spawnBinding.target
			if not target then
				return false, "Select an emitter."
			end

			local info = app.spawnPreview:inspect(target)

			-- The native exclusion has its own header text.
			local roblox = info.native
				and require(script.Parent.Parent.Runtime.EditorState).authoredEnabled(target)
			return info.canEmit, if roblox then nil else info.reason
		end

		local picked = if app.groupCard then app.groupCard.list.selection() else {}
		local result = app.groupSelection.result
		local members = if #picked > 0 then picked elseif result then result.members else {}

		if #picked == 0 and not app.groupSelection.pending then
			if app.groupSelection.previewable > 0 then
				return true, nil
			end

			members = if app.spawnBinding.target then { app.spawnBinding.target } else {}
		end

		local inspect = require(script.Parent.Parent.studio.PreviewConfig).inspect

		for _, member in members do
			if
				inspect(member, app.spawnPreview.readConfig, app.spawnPreview.features, isolation.allows).canEmit
			then
				return true, nil
			end
		end

		return false, "No selected emitter has a PFX stream or burst to preview."
	end
	app.canPreview = canPreview

	app.updatePreview, app.stopPreview = transport.update, transport.stop
	app.spawnCommitted = transport.committed
end

-- Creates the card that lists the emitters of a selected group.
function Preview.createGroupCard(app: Context.Context)
	local groupEdit = app.groupEdit
	local input = app.input
	local isolation = app.isolation
	local bannerRestore = app.bannerRestore
	local transport = app.transport
	local updatePreview = app.updatePreview

	app.groupCard = GroupPreviewCard.new(app.uiHost, app.scope, input, {
		light = function()
			return app.theme.mode() == "Light"
		end,

		context = function()
			if not app.groupMode or not app.widget.Enabled then
				return nil
			end

			return {
				owner = app.preferenceOwner,
				epoch = app.groupSelection.epoch,
				revision = 0,
				keyId = "group",
			}
		end,

		generation = function()
			return app.groupSelection.epoch
		end,

		settle = function()
			app.wheel.finish(false)
			input:finish(false)
			return app.settleCurves() and (not app.spawnEditor or app.spawnEditor.settle())
		end,

		emit = function()
			app.spawnPreview:setEditFocused(true)
			updatePreview(0)
			return app.spawnPreview:emitExplicit(transport.groupRoots(), "Panel", "Selection")
		end,

		stop = function()
			app.stopPreview()
		end,

		replay = function(value)
			updatePreview(0)
			return transport.setCurrentLoop(value)
		end,

		state = function()
			local result = app.groupSelection.result
			local control = app.spawnPreview:groupController(if result then result.members else nil)
			local core = control.session
			local skipped = if control.snapshot and control.kind == "Selection"
				then core.skipped
				else app.groupSelection.skipped

			if control.snapshot and control.kind == "Selection" and #control.ignoredRoots > 0 then
				skipped = table.clone(skipped)

				for _, entry in control.ignoredRoots do
					table.insert(skipped, { name = entry.root.Name, reason = entry.reason })
				end
			end

			return {
				title = app.groupSelection:title(),
				count = if result then #result.members else 0,
				previewable = app.groupSelection.previewable,
				preparing = app.groupSelection.pending
					or app.spawnPreview.request ~= nil
					or control.resolving
					or core.state == "Preparing",
				stoppable = app.spawnPreview:canStop(),
				replay = transport.currentLoop(),
				playing = core.handle ~= nil and core.handle:isPlaying(),
				timer = app.preferences.effectTimer,
				elapsed = core.elapsed,
				phase = core.state,
				skipped = skipped,
				message = if app.groupSelection.message ~= ""
					then app.groupSelection.message
					else app.spawnPreview.message,
			}
		end,

		hint = app.view.hint,

		primary = function(member)
			return #groupEdit.order.members() > 1 and groupEdit.primaryMember() == member
		end,

		primarySpacing = function()
			return #groupEdit.order.members() > 1
		end,

		parentLabel = function(member)
			local parent = member.Parent
			return if #groupEdit.order.members() > 1 and parent then parent:GetFullName() else nil
		end,

		canUsePrimary = function(member)
			local members = groupEdit.order.members()
			return #members > 1
				and table.find(members, member) ~= nil
				and GroupAuthoring.blocked(member) == nil
		end,

		usePrimary = function(member)
			if groupEdit.gesture or #groupEdit.order.members() < 2 or GroupAuthoring.blocked(member) then
				return false
			end

			if groupEdit.order.use(member) then
				if groupEdit.open then
					app.applySelection()
				else
					app.groupCard.render()
				end

				return true
			end

			return false
		end,

		openEmitter = function(member)
			return member:IsA("ParticleEmitter") and app.switchModule("Emitter", nil, nil, member)
		end,

		members = function()
			local result = app.groupSelection.result
			return if result then result.members else {}
		end,

		committed = transport.committed,

		select = function(emitter)
			Selection:Set({ emitter })
		end,

		soloState = function(emitter)
			if not emitter:IsDescendantOf(workspace) then
				return "outside"
			end

			local issue = isolation.issueInfo()
			if issue == "Solo belongs to another Studio user." then
				return "blocked"
			end

			if isolation.soloed(emitter) then
				return "solo"
			end

			return if isolation.allows(emitter) then "normal" else "hidden"
		end,

		solo = function(emitter, selected)
			local ok, err

			if selected and #selected > 0 then
				ok, err = isolation.toggle(selected, false)
			else
				ok, err = isolation.soloOne(emitter)
			end

			app.actionMessage = if ok then "" else err
			bannerRestore.Active = isolation.active()
			app.renderPending = true

			return ok, err
		end,

		soloAll = function(emitters, on)
			local ok, err = isolation.soloAll(emitters, on)
			app.actionMessage = if ok then "" else err
			bannerRestore.Active = isolation.active()
			app.renderPending = true

			return ok, err
		end,

		soloActive = function()
			return isolation.active()
		end,

		clearSolo = function()
			local ok, err = isolation.restore()
			app.actionMessage = if ok then "" else err
			bannerRestore.Active = isolation.active()
			app.renderPending = true

			return ok, err
		end,
	})
end

return Preview
