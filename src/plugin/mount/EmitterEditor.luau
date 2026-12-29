--!strict
-- Creates the Emitter page.
local Selection = game:GetService("Selection")
local SpawnView = require(script.Parent.Parent.ui.SpawnView)
local Context = require(script.Parent.Context)

local EmitterEditor = {}

-- Defines how the Emitter page is created.
function EmitterEditor.create(app: Context.Context)
	local preferences = app.preferences
	local groupEdit = app.groupEdit
	local savePreferences = app.savePreferences
	local transport = app.transport
	local updatePreview = app.updatePreview

	-- Remembers where the in-game preview window stood and how large it was.
	local function inGameGeometry()
		return {
			requested = function()
				return Vector2.new(preferences.inGameWidth, preferences.inGameHeight)
			end,

			position = function()
				return Vector2.new(preferences.inGameX, preferences.inGameY)
			end,

			save = function(size, pos)
				preferences.inGameWidth, preferences.inGameHeight = size.X, size.Y
				preferences.inGameX, preferences.inGameY = pos.X, pos.Y
				savePreferences("In-game window")
			end,

			reset = function()
				preferences.inGameWidth, preferences.inGameHeight = 0, 0
				preferences.inGameX, preferences.inGameY = -1, -1
				savePreferences("Reset in-game window")
			end,
		}
	end

	local function createEmitterEditor()
		app.spawnEditor = SpawnView.new(app.uiHost, app.scope, app.input, app.spawnBinding, {
			inGameGeometry = inGameGeometry(),

			light = function()
				return app.theme.mode() == "Light"
			end,

			hint = app.view.hint,

			requestRender = function()
				app.renderPending = true
			end,

			play = function(group)
				app.spawnPreview:setEditFocused(true)
				updatePreview(0)

				if groupEdit.open then
					app.spawnPreview:emitExplicit(transport.groupRoots(), "Panel", "Selection")
				else
					app.spawnPreview:playExplicit(group)
				end
			end,

			stop = function(_clear)
				app.stopPreview()
			end,

			live = transport.currentLoop,

			setLive = function(value)
				updatePreview(0)
				transport.setCurrentLoop(value)
				app.renderPending = true
			end,

			replaying = transport.currentLoop,

			toggleReplay = function()
				updatePreview(0)
				transport.setCurrentLoop(not transport.currentLoop())
				app.renderPending = true
			end,

			layout = function()
				return preferences.emitterLayout
			end,

			timeline = function()
				return preferences.emitterTimeline
			end,

			settings = app.openSettings,

			timer = function()
				local info = app.spawnPreview:snapshot()

				if app.spawnPreview.observation.target ~= app.spawnBinding.target then
					return preferences.effectTimer, 0, "Before", false
				end

				return preferences.effectTimer, info.elapsed, info.state, info.scheduleRunning
			end,

			canPreview = app.canPreview,

			playing = function()
				local handle = app.spawnPreview:handleFor(app.spawnBinding.target, app.groupMode)
				return handle ~= nil and handle:isPlaying()
			end,

			emitting = function()
				local handle = app.spawnPreview:handleFor(app.spawnBinding.target, app.groupMode)
				return handle ~= nil and not handle.emissionFinished.fired
			end,

			canStop = function()
				return app.spawnPreview:canStop()
			end,

			placeCopy = function()
				if groupEdit.open then
					return
				end

				local target = app.spawnBinding.target
				if not target or not app.settleCurves() then
					return
				end

				local result = app.copies.place(target, workspace.InsertPoint)
				if result.ok and result.emitter then
					Selection:Set({ result.emitter })
					app.bind(result.emitter)
				end

				app.spawnBinding.message = result.message
				app.renderPending = true
			end,

			runtime = function()
				return app.runtimeController:label()
			end,

			autoAdded = app.autoScript.added,

			runtimeState = function()
				return app.runtimeController:displayStatus()
			end,

			revealConflict = function()
				local blocking = app.runtimeController.conflict
				if blocking and blocking.Parent then
					Selection:Set({ blocking })
				end
			end,

			review = function()
				return app.runtimeController.review, app.runtimeController.diff, app.runtimeController.message
			end,

			install = function()
				app.runtimeController:activate()
				app.spawnBinding.message = app.runtimeController.message

				if app.runtimeController.review then
					app.spawnEditor.showReview()
				end

				app.renderPending = true
			end,

			grouped = function()
				return groupEdit.open
			end,

			groupAutoPlayDiffers = function()
				local report = groupEdit.models and groupEdit.models.Emitter
				for _, row in if report then report.rows else {} do
					if row.key == "AutoPlay" then
						return true
					end
				end

				return false
			end,

			code = function()
				return app.runtimeController:gameCode(app.spawnBinding.target)
			end,

			import = function()
				if not groupEdit.open then
					app.spawnBinding:importLegacy(app.spawnBinding.importDraft ~= nil)
				end
			end,

			importHint = function()
				return if groupEdit.open then "Select one emitter" else app.spawnBinding:importHint()
			end,
		})

		app.modules.Emitter =
			{ root = app.spawnEditor.root, render = app.spawnEditor.render, typing = app.spawnEditor.typing }
	end
	app.createEmitterEditor = createEmitterEditor
end

return EmitterEditor
