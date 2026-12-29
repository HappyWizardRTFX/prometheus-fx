--!strict
-- Redraws the panel every frame it needs it, and takes it apart on close.
local RunService = game:GetService("RunService")
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local Selection = game:GetService("Selection")
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Draft = require(script.Parent.Parent.ui.TextDraft)
local Icons = require(script.Parent.Parent.ui.Icons)
local Context = require(script.Parent.Context)

local Lifecycle = {}

-- Opens and closes the panel with the toolbar button, and follows Undo.
function Lifecycle.create(app: Context.Context)
	local scope = app.scope
	local preferences = app.preferences
	local widget = app.widget
	local graph = app.graph
	local isolation = app.isolation

	local function togglePanel()
		app.setOpen(not preferences.panelOpen)

		if preferences.panelOpen then
			app.refreshSelection()
		end
	end
	app.togglePanel = togglePanel

	scope:track(app.toggle.Click:Connect(togglePanel))
	widget:BindToClose(function()
		app.setOpen(false)
	end)

	local function reconcileWidget()
		if not app.cleaned and widget.Parent and widget.Enabled ~= app.expectedEnabled then
			if widget.Enabled then
				app.openEditor()
			else
				app.setOpen(false)
			end
		end
	end
	app.reconcileWidget = reconcileWidget

	scope:track(widget:GetPropertyChangedSignal("Enabled"):Connect(function()
		if app.cleaned or widget.Enabled == app.expectedEnabled or app.reconcileQueued then
			return
		end

		app.reconcileQueued = true
		task.defer(function()
			app.reconcileQueued = false
			reconcileWidget()
		end)
	end))

	scope:track(Selection.SelectionChanged:Connect(app.explorerSelection.selectionChanged))
	local soloSettingsRefreshQueued = false
	local function historyChanged()
		-- Native Undo subscribers need not run in connection order. Reconcile
		-- after isolation has restored its own recorded state, once per delivery.
		if not soloSettingsRefreshQueued then
			soloSettingsRefreshQueued = true
			task.defer(function()
				soloSettingsRefreshQueued = false

				if not app.cleaned and preferences.showMutedInExplorer ~= isolation.explorerNames() then
					preferences.showMutedInExplorer = isolation.explorerNames()
					app.savePreferences()
					app.renderPending = true
				end
			end)
		end

		app.spawnBinding:refresh()
		graph:stopFeedback()
		local s = app.controller.session
		if s then
			app.input:finish(true)
		end

		if s and s:historyChanged() then
			app.pendingFit, app.pendingRefit = false, false
			app.pendingNormalize = false
			graph.editBefore = nil
			graph.editFocus = nil
		end
	end

	scope:track(ChangeHistoryService.OnUndo:Connect(historyChanged))
	scope:track(ChangeHistoryService.OnRedo:Connect(historyChanged))
end

-- Updates the preview and draws the panel when something asked for it.
function Lifecycle.connectFrame(app: Context.Context)
	local preferences = app.preferences
	local widget = app.widget
	local input = app.input
	local wheel = app.wheel
	local graph = app.graph
	local frameMetrics = app.frameMetrics
	local controller = app.controller

	local iconScale: number? = nil
	app.panelScale.onChange(function()
		if app.cleaned then
			return
		end

		-- Icons have a picture for every scale, not for every window size.
		local scale = app.panelScale.applied()
		if scale ~= iconScale then
			iconScale = scale
			Icons.refresh(app.panelRoot)
			graph.gridDirty = true
		end

		app.panelUi.requestSmall()
		app.renderPending = true
	end)

	app.scope:track(RunService.Heartbeat:Connect(function(dt)
		local callbackStart = os.clock()

		if app.paths.on() then
			app.paths.sync()
		end

		local previewProblem = app.previewActions.message
		app.previewActions:tick()

		if app.previewActions.message ~= previewProblem and app.previewActions.message ~= "" then
			app.actionMessage, app.spawnBinding.message =
				app.previewActions.message, app.previewActions.message

			if widget.Enabled then
				app.renderPending = true
			end
		end

		app.updatePreview(dt, true)
		app.groupSelection:tick()
		table.clear(app.keyboardResults)
		app.preferenceStore:tick()

		if not widget.Enabled then
			graph:cancelGeometry()
			wheel.tick()
			return
		end

		if
			app.module == "Emitter"
			and (not app.groupMode or app.groupEdit.open)
			and (preferences.effectTimer or preferences.emitterTimeline)
			and app.spawnEditor
		then
			app.spawnEditor.tickTimer(dt)
		end

		local frameStart = os.clock()
		local s = controller.session
		if s then
			s:flush()

			if app.selectionSessions.releaseDeleted() then
				app.refreshSelection()
				s = controller.session
			end
		end

		if app.pendingRefit and not input.active and (not s or not s.operation) then
			app.pendingRefit = false

			if not app.pendingFit and not app.pendingNormalize then
				graph:refitEdges()
			end
		end

		if (app.pendingFit or app.pendingNormalize) and not input.active and (not s or not s.operation) then
			local explicit = app.pendingNormalize
			app.pendingFit = false
			app.pendingNormalize = false

			if
				not s
				or not s.compiled
				or (s.compiled.status ~= "Rejected" and s.compiled.status ~= "Unsupported")
			then
				graph:fit(false, not explicit)
			else
				graph.editBefore = nil
				graph.editFocus = nil
			end
		end

		if
			app.renderPending
			or (app.module == "Curves" and graph.geometryWork ~= nil and graph.geometryWork.worker:pending())
		then
			app.render()
		end

		wheel.tick()
		frameMetrics.frames += 1
		frameMetrics.lastMs = (os.clock() - frameStart) * 1000
		local sample = (frameMetrics.frames - 1) % 256 + 1
		frameMetrics.times[sample] = frameMetrics.lastMs
		frameMetrics.callbackTimes[sample] = (os.clock() - callbackStart) * 1000
	end))
end

-- Takes the panel apart when the plugin unloads.
function Lifecycle.connectClose(app: Context.Context)
	local scope = app.scope
	local toolbar = app.toolbar
	local widget = app.widget
	local physicalHost = app.physicalHost
	local input = app.input
	local graph = app.graph
	local isolation = app.isolation
	local controller = app.controller
	local copies = app.copies
	local launcherInput = app.launcherInput

	local function dispose()
		app.cleaned, app.preferenceOwner.closed = true, true
		local problem: string? = nil

		for _, release in
			{
				function()
					Draft.finishNumbers(physicalHost)
					app.closeOverlays(nil, true)
					input:finish(true)
				end,

				function()
					app.previewActions:close()
				end,

				function()
					if app.spawnPreview then
						app.spawnPreview:close()
					end
				end,

				function()
					if app.textureEditor then
						app.textureEditor.close()
					end
				end,

				function()
					app.spawnBinding:close(true)
				end,

				app.groupEdit.clear,

				function()
					copies.finish()
				end,

				function()
					app.runtimeController:close(true)
				end,

				function()
					isolation.close(true)
				end,

				function()
					app.badgeService.destroy()
				end,

				function()
					app.groupSelection:close()
				end,

				function()
					controller:close()
					controller.target, graph.session = nil, nil
				end,

				function()
					app.effectPresets:close()
				end,

				function()
					app.preferenceStore:close()
				end,

				function()
					app.inputRouter.destroy()
				end,

				function()
					input:clearFence()
					launcherInput:finish(true)
					launcherInput:clearFence()
					graph:stopFeedback()
				end,

				function()
					scope:destroy()
				end,
			}
		do
			local released, issue = pcall(release :: () -> any)
			if not released then
				problem = problem or ErrorText.clean(issue)
			end
		end

		return {
			connections = scope:connectedCount(),
			destroyed = widget.Parent == nil and toolbar.Parent == nil,
			error = problem,
		}
	end

	local function cleanup()
		if app.cleaned then
			return {
				connections = scope:connectedCount(),
				destroyed = widget.Parent == nil and toolbar.Parent == nil,
			}
		end

		local function refused(problem: string)
			app.actionMessage = problem
			app.renderPending = true
			return { connections = scope:connectedCount(), destroyed = false, error = problem }
		end

		Draft.finishNumbers(physicalHost)
		input:finish(true)

		if not app.spawnBinding:finish(true) then
			return refused(app.spawnBinding.message)
		end

		local copied, copyError = copies.finish()
		if not copied then
			return refused(copyError or "Could not finish Place Copy history.")
		end

		if not app.runtimeController:finish() then
			return refused(app.runtimeController.message)
		end

		local isolated, isolationError = isolation.close()
		if not isolated then
			return refused(isolationError)
		end

		return dispose()
	end
	app.cleanup = cleanup

	app.unload = function()
		local ok, result = pcall(cleanup)
		local failure = if ok then result.error else ErrorText.clean(result)

		if not ok or not result.destroyed then
			failure = dispose().error or failure
		end

		if failure then
			warn(Identity.name .. ": " .. failure)
		end
	end

	if app.firstOpenForBuild then
		app.savePreferences(nil, { lastOpenedBuild = true })

		if app.cleaned then
			return
		end
	end

	app.reconcileWidget()

	if widget.Enabled then
		app.refreshSelection()
	else
		app.setOpen(false, true)
	end

	app.render()
end

return Lifecycle
