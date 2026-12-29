--!strict
-- Color, Brightness and lighting of the open color curve.
local ChangeHistoryService = game:GetService("ChangeHistoryService")
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local BrightnessView = require(script.Parent.Parent.ui.BrightnessView)
local ColorLighting = require(script.Parent.Parent.studio.ColorLighting)
local GroupAuthoring = require(script.Parent.Parent.studio.GroupAuthoring)
local Context = require(script.Parent.Context)

local ColorEditing = {}

-- Fills in the color actions used by the color page and the quick menu.
function ColorEditing.create(app: Context.Context)
	local view = app.view
	local colorContext = app.colorContext
	local groupEdit = app.groupEdit
	local graph = app.graph
	local controller = app.controller
	local settleCurves = app.settleCurves

	colorContext.updatePresentation = function()
		local gradient = app.definition.id == Definitions.Color.id
		local brightness = app.definition.id == Definitions.Brightness.id
		if (gradient or brightness) and not colorContext.view then
			colorContext.view = BrightnessView.new(
				view,
				graph,
				app.scope,
				app.input,
				colorContext.choose,
				colorContext.change,
				colorContext.beginEmission,
				app.preferences
			)
		end

		view.root:SetAttribute("ColorGradient", gradient)
		view.root:SetAttribute("ColorBrightness", brightness)

		if gradient then
			app.ensureColor()
		end

		graph.root.Visible = not gradient
		local inspectorFrame = view.fields[1].box.Parent :: Frame
		inspectorFrame.Visible = not gradient

		if colorContext.gradient then
			colorContext.gradient.setVisible(gradient)
		end

		for _, button in view.templates do
			button.Visible = not gradient
		end

		view.tools[1].Visible = not gradient
		view.tools[2].Visible = not gradient
	end

	colorContext.choose = function(mode: string): boolean
		local target = controller.target
		if
			not target
			or not target:IsA("ParticleEmitter")
			or not settleCurves()
			or controller.target ~= target
		then
			return false
		end

		local shown = if app.definition.id == Definitions.Brightness.id then "Brightness" else "Gradient"
		if ColorLighting.mode(target) ~= mode or shown ~= mode then
			if ChangeHistoryService:IsRecordingInProgress() or not ColorLighting.selectMode(target, mode) then
				return false
			end

			app.switchProperty(Definitions.Color)
		end

		return true
	end

	colorContext.change = function(property: string, value: number): boolean
		local model, session = controller.colorLighting, controller.session
		if
			not model
			or not session
			or session.definition.id ~= Definitions.Brightness.id
			or not settleCurves(property == "LightEmission")
			or controller.session ~= session
		then
			return false
		end

		local ok, problem

		if groupEdit.open then
			local roster = GroupAuthoring.lightingRoster(groupEdit.order.members(), groupEdit.order.first())
			ok, problem = GroupAuthoring.applyLighting(roster, property, value, groupEdit.current)
			groupEdit.flushPending = true
			app.applySelection()
		else
			ok, problem = model.lighting(property, value)
		end

		if controller.session then
			controller.session:observe()

			if not ok or problem then
				controller.session.message = problem or "Could not change lighting"
				controller.session:emit()
			end
		end

		app.render()
		return ok
	end

	colorContext.beginEmission = function(): ColorLighting.EmissionGesture?
		local model, session = controller.colorLighting, controller.session
		if
			not model
			or not session
			or session.definition.id ~= Definitions.Brightness.id
			or not settleCurves(true)
			or controller.session ~= session
		then
			return nil
		end

		if groupEdit.open then
			local roster = GroupAuthoring.lightingRoster(groupEdit.order.members(), groupEdit.order.first())
			local grouped = GroupAuthoring.beginEmission(
				roster,
				groupEdit.current,
				groupEdit.preview,
				function(ok, problem)
					groupEdit.released()

					if not ok then
						app.actionMessage = problem or "Could not apply Light emission"
						app.renderPending = true
					end
				end
			)

			if grouped then
				groupEdit.started()
			end

			return grouped
		end

		local gesture = model.beginEmission()
		if not gesture then
			return nil
		end

		return {
			move = gesture.move,

			finish = function(cancel)
				gesture.finish(cancel)

				if not app.cleaned and controller.session == session then
					session:observe()
					app.renderPending = true
				end
			end,
		}
	end
end

return ColorEditing
