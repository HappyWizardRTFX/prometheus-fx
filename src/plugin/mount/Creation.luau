--!strict
-- Creates new effects from the panel, the toolbar and the launcher.
local RunService = game:GetService("RunService")
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local ToolbarIcons = require(script.Parent.Parent.ToolbarIcons)
local Selection = game:GetService("Selection")
local EffectCreator = require(script.Parent.Parent.studio.EffectCreator)
local CreateEffectMenu = require(script.Parent.Parent.ui.CreateEffectMenu)
local SelectEmitters = require(script.Parent.Parent.ui.SelectEmitters)
local ExplorerSelect = require(script.Parent.Parent.studio.ExplorerSelect)
local EffectPresets = require(script.Parent.Parent.studio.EffectPresets)
local SourceEnabled = require(script.Parent.Parent.studio.SourceEnabled)
local SelectionEmitters = require(script.Parent.Parent.studio.SelectionEmitters)
local Context = require(script.Parent.Context)

local Creation = {}

-- Creates the effect presets and selects an effect once it is created.
function Creation.create(app: Context.Context)
	local preferences = app.preferences

	-- Solo keeps an effect created from New visible; headless creation still mutes.
	local createObjects = EffectCreator.new(nil, nil, app.isolation.includeCreated, function()
		return preferences.newEffectTexture
	end)

	local function createdEffect(result: EffectCreator.Result)
		-- Scene ownership is complete. Bind now, before any personal-settings
		-- read can yield; a late current-preset result cannot steal selection.
		app.closeOverlays()
		Selection:Set({ result.selected :: Instance })

		-- Explicit binding also works when Auto Hide is collapsed or Pin held
		-- an older target. Selection notifications can arrive later.
		if result.emitter then
			app.bind(result.emitter)
			app.setOpen(true)
		else
			app.refreshSelection()
		end
	end

	local function presetTarget(): ParticleEmitter?
		local target = app.controller.target
		if
			app.cleaned
			or not app.widget.Enabled
			or app.compact
			or not target
			or not target:IsA("ParticleEmitter")
		then
			return nil
		end

		local visible = app.modules[app.module]
		return if visible and visible.root.Visible then target else nil
	end

	app.effectPresets = EffectPresets.new(app.pluginInstance, {
		record = app.uiHistory.record,

		deleted = function(id)
			if app.quick then
				app.quick.model:forgetDeletedEffect(id)
			end
		end,

		target = presetTarget,

		context = function()
			return app.spawnBinding.epoch
		end,

		settle = function()
			app.wheel.finish(false)
			app.input:finish(false)
			return app.settleCurves() and (not app.spawnEditor or app.spawnEditor.settle())
		end,

		selection = function()
			return Selection:Get()
		end,

		insertPoint = function()
			return workspace.InsertPoint
		end,

		texture = function()
			return preferences.newEffectTexture
		end,

		create = createObjects,
		created = createdEffect,

		reader = function(emitter, property)
			return app.spawnPreview:authoredProperty(emitter, property)
		end,

		stop = function(target)
			if app.textureEditor then
				local restored, issue = app.textureEditor.controller.preview.restore({ target }, nil)
				if not restored then
					return false, issue
				end
			end

			if app.previewActions then
				app.previewActions:cancelForTarget(target)
			end

			local stopped, blocked = app.spawnPreview:releaseForApply(target)
			if stopped then
				-- Try on and a native stream mute lease the source's Enabled value.
				-- End them first so the preset plans against the authored state.
				SourceEnabled.finish(target)
			end

			return stopped, blocked
		end,

		allowed = function()
			return not app.cleaned and not RunService:IsRunning()
		end,

		changed = function()
			if app.creation then
				app.creation.refresh()
			end

			if app.launcherCreation then
				app.launcherCreation.refresh()
			end

			app.renderPending = true
		end,
	})
end

-- Creates the toolbar buttons and remembers what New creates.
function Creation.createToolbar(app: Context.Context)
	local preferences = app.preferences

	app.createEffect = function(kind, id, wire)
		if app.cleaned then
			return { ok = false, message = "The editor is closed." }
		end

		local result = app.effectPresets:create(kind, id, wire)
		if not result.ok and not app.creation.isOpen() and not app.launcherCreation.isOpen() then
			app.setOpen(true)
			app.creation.open(result.message)
		end

		if result.ok and result.selectionSaved == false then
			app.actionMessage = result.message or "Current preset could not be saved."
			app.renderPending = true
		end

		return result
	end

	app.presetMenuConfig = {
		appearance = preferences,

		newMenus = function()
			return preferences.newLeftMenu, preferences.newRightMenu
		end,

		model = app.effectPresets,
		create = app.createEffect,

		apply = function(id, wire)
			local result = app.effectPresets:apply(id, wire)
			if result.ok then
				app.spawnBinding:refresh()
				app.controller:refresh()
				app.graph:fit(false)
				app.renderPending = true
			end

			return result
		end,
	}

	local toolbarCreates: { [string]: PluginToolbarButton } = {}
	app.toolbarCreates = toolbarCreates

	for _, entry in
		{
			{ kind = "Full", label = "Full effect", icon = ToolbarIcons.FullEffect },
			{ kind = "PartEmitter", label = "Part + emitter", icon = ToolbarIcons.PartEmitter },
			{
				kind = "AttachmentEmitter",
				label = "Attachment + emitter",
				icon = ToolbarIcons.AttachmentEmitter,
			},
			{ kind = "Emitter", label = "Emitter", icon = ToolbarIcons.Emitter },
		}
	do
		local button = app.toolbar:CreateButton(
			Identity.idPrefix .. "Create." .. entry.kind,
			"Create " .. entry.label,
			entry.icon,
			entry.label
		)
		button.ClickableWhenViewportHidden = true

		toolbarCreates[entry.kind] = button
		app.scope:track(button.Click:Connect(function()
			app.createEffect(entry.kind :: EffectCreator.Kind)
		end))
	end

	local function availableCreation(kind: string): (boolean, string)
		return EffectCreator.availability(kind :: EffectCreator.Kind, Selection:Get())
	end
	app.availableCreation = availableCreation

	local function activateCreation(kind: string)
		app.createEffect(kind :: EffectCreator.Kind)
	end
	app.activateCreation = activateCreation

	local function getCreationMode(): string
		return preferences.creationMode
	end
	app.getCreationMode = getCreationMode

	local function setCreationMode(kind: string)
		if preferences.creationMode == kind then
			return
		end

		preferences.creationMode = kind
		app.savePreferences("Creation mode")

		if app.creation then
			app.creation.refresh()
		end

		if app.launcherCreation then
			app.launcherCreation.refresh()
		end
	end
	app.setCreationMode = setCreationMode

	local function beforeCreationOpen()
		app.input:finish(false)
		app.closeOverlays()
	end
	app.beforeCreationOpen = beforeCreationOpen
end

-- Creates the New button and the Select button of the button column.
function Creation.createMenu(app: Context.Context)
	local scope = app.scope
	local view = app.view
	local rail = app.rail
	local input = app.input
	local frameMetrics = app.frameMetrics
	local explorerSelection = app.explorerSelection

	app.creation = CreateEffectMenu.new(
		app.uiHost,
		rail,
		scope,
		input,
		EffectCreator.options,
		view.hint,
		app.availableCreation,
		app.activateCreation,
		app.beforeCreationOpen,
		app.getCreationMode,
		app.setCreationMode,
		nil,
		app.presetMenuConfig
	)

	do
		local commandSelectionDepth = 0
		local reconciledCommandSelection: { Instance }? = nil

		local function reconcileExplorerSelection(selected: { Instance }?)
			app.refreshSelection(selected)

			if app.creation.frame.Visible then
				app.creation.refresh()
			end

			app.launcherCreation.refresh()
		end

		function explorerSelection.setCommandSelection(targets: { Instance }): number
			local before = frameMetrics.selectionHandlingMs
			commandSelectionDepth += 1
			local applied, problem = pcall(Selection.Set, Selection, targets)

			commandSelectionDepth -= 1

			if not applied then
				error(problem, 0)
			end

			if commandSelectionDepth == 0 then
				-- Immediate listeners can replace the requested selection while Set
				-- runs. Read the actual selection before committing the card, without
				-- waiting for a Deferred notification after the native Set returns.
				local started = os.clock()
				local selected = Selection:Get()
				reconciledCommandSelection = selected
				reconcileExplorerSelection(selected)
				frameMetrics.selectionHandlingMs += (os.clock() - started) * 1000
			end

			return frameMetrics.selectionHandlingMs - before
		end

		function explorerSelection.selectionChanged()
			local started = os.clock()
			frameMetrics.selectionEvents += 1

			if commandSelectionDepth == 0 then
				local completed = reconciledCommandSelection
				reconciledCommandSelection = nil

				if completed then
					local selected = Selection:Get()
					if not SelectionEmitters.same(completed, selected) then
						reconcileExplorerSelection(selected)
					end
				else
					reconcileExplorerSelection()
				end
			end

			frameMetrics.selectionHandlingMs += (os.clock() - started) * 1000
		end
	end

	app.selectEmitters = SelectEmitters.new(
		app.panelRoot,
		rail,
		scope,
		input,
		ExplorerSelect.new(
			game,
			function()
				local selected = Selection:Get()
				local target = explorerSelection.target(selected)
				return if target then { target } else selected
			end,
			explorerSelection.setCommandSelection,
			function()
				return Selection:Get()
			end,
			explorerSelection.recall,
			explorerSelection.recallSingle
		),
		function()
			input:finish(false)

			if not app.settleCurves() or (app.spawnEditor and not app.spawnEditor.settle()) then
				return false
			end

			app.closeOverlays()
			return true
		end,
		view.hint,
		app.actionNotice.show,
		function(snapshot, count)
			local releaseRows = app.groupCard.prepareRows(count)
			local releaseMembers = if snapshot.selection
				then nil
				else app.groupSelection:prepareMembers(snapshot.members)

			return function()
				if releaseRows then
					releaseRows()
				end

				if releaseMembers then
					releaseMembers()
				end
			end
		end
	)

	app.creation.button:SetAttribute("PFXLongHintDelay", true)
	app.selectEmitters.button:SetAttribute("PFXLongHintDelay", true)
end

return Creation
