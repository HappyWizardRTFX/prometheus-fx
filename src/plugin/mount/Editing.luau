--!strict
-- The edited curve or emitter: its session, commands and Undo.
local Commands = require(script.Parent.Parent.editor.Commands)
local OverlaySettlementController = require(script.Parent.Parent.studio.OverlaySettlementController)
local Inspector = require(script.Parent.Parent.ui.InspectorController)
local EditorService = require(script.Parent.Parent.editor.EditorService)
local PresetService = require(script.Parent.Parent.editor.PresetService)
local SpawnBinding = require(script.Parent.Parent.studio.SpawnBinding)
local GroupAuthoring = require(script.Parent.Parent.studio.GroupAuthoring)
local Context = require(script.Parent.Context)

local Editing = {}

-- Creates the curve editing service, the inspector and the emitter binding.
function Editing.create(app: Context.Context)
	local colorContext = app.colorContext
	local groupEdit = app.groupEdit
	local input = app.input
	local wheel = app.wheel
	local graph = app.graph
	local controller = app.controller

	local function getSession()
		return controller.session
	end
	app.getSession = getSession

	local service = EditorService.new(getSession, PresetService.new(app.pluginInstance, getSession))
	app.service = service
	local function perform(command: Commands.Command): boolean
		wheel.finish(false)
		input:finish(true)
		local s = controller.session
		if not s then
			return false
		end

		graph:captureEdit()

		if s.ending then
			s:settle()
		end

		local snapshot = service.getSnapshot()
		local result = service.applyCommands({
			targetHandle = snapshot.targetHandle or "",
			propertyId = s.definition.id,
			documentId = s.document.id,
			revision = s.revision,
			epoch = s.epoch,
			commands = { command },
		})

		if result.status == "Unchanged" then
			graph.editBefore, graph.editFocus = nil, nil
			return true
		end

		if result.status == "Applied" or result.authorApplied == true then
			if command.kind == "Replace" then
				graph:fit(false)
				graph.editBefore, graph.editFocus = nil, nil
				app.pendingFit = false
			else
				app.pendingFit = command.kind == "Edit" or command.kind == "EditSelected"
				if not app.pendingFit then
					graph.editBefore, graph.editFocus = nil, nil
				end
			end

			return true
		else
			s.message = result.message or result.status
			s:emit()
			graph.editBefore = nil
			graph.editFocus = nil

			return false
		end
	end
	app.perform = perform

	local inspector = Inspector.new(
		app.view.fields,
		app.scope,
		getSession,
		function()
			input:finish(true)
		end,
		perform,
		input,
		function()
			app.pendingFit = true
		end,
		function()
			return graph.crossing
		end,
		function()
			graph:captureEdit()
		end
	)
	app.inspector = inspector

	local settlement = OverlaySettlementController.new({
		host = app.physicalHost,

		emission = function()
			return colorContext.view
		end,

		gradient = function()
			return colorContext.gradient
		end,

		inspector = inspector,

		session = function()
			return controller.session
		end,

		finishWheel = wheel.finish,

		finishInput = function(cancel)
			input:finish(cancel)
		end,

		settleSpawn = function()
			return not app.spawnEditor or app.spawnEditor.settle()
		end,
	})
	app.settlement = settlement

	local settleCurves = settlement.curves
	app.settleCurves = settleCurves
	app.spawnBinding = SpawnBinding.new({
		before = settleCurves,

		groupActive = function()
			return groupEdit.open and app.module == "Emitter" and groupEdit.roster ~= nil
		end,

		group = function(): SpawnBinding.GroupScope?
			if not groupEdit.open or app.module ~= "Emitter" or not groupEdit.roster then
				return nil
			end

			local members = {}
			local parents: { [ParticleEmitter]: Instance? } = {}

			for _, member in groupEdit.roster.eligible do
				table.insert(members, member.emitter)
				parents[member.emitter] = member.emitter.Parent
			end

			local function eligible(emitter)
				return emitter.Parent == parents[emitter] and GroupAuthoring.blocked(emitter) == nil
			end

			return {
				members = members,
				current = groupEdit.current,
				eligible = eligible,
				started = groupEdit.started,
				released = groupEdit.released,
				preview = if app.spawnBinding.target
					then GroupAuthoring.previewStage(
						members,
						app.spawnBinding.target,
						eligible,
						groupEdit.preview,
						groupEdit.roster.size > GroupAuthoring.previewLimit
					)
					else nil,
			}
		end,

		previewWritable = function(force)
			return app.runtimeController:previewWritable(force)
		end,

		committed = function()
			if app.spawnCommitted then
				app.spawnCommitted(nil)
			end
		end,

		changed = function()
			app.renderPending = true
		end,
	})
end

return Editing
