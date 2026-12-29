--!strict
-- Templates, the row of curve buttons and what happens after a drag on the graph.
local Presets = require(script.Parent.Parent.editor.Presets)
local CommandRegistry = require(script.Parent.Parent.editor.CommandRegistry)
local Draft = require(script.Parent.Parent.ui.TextDraft)
local CurveRow = require(script.Parent.Parent.ui.CurveRow)
local PanelScale = require(script.Parent.Parent.ui.PanelScale)
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local Context = require(script.Parent.Context)

local CurveControls = {}

-- Finishes graph drags, applies templates and creates the row of curve buttons.
function CurveControls.create(app: Context.Context)
	local preferences = app.preferences
	local view = app.view
	local input = app.input
	local graph = app.graph
	local controller = app.controller
	local preferenceStore = app.preferenceStore
	local getSession = app.getSession
	local inspector = app.inspector
	local settings = app.settings
	local snap = app.snap
	local menu = app.menu

	graph.onEnd = function(cancel: boolean?)
		app.pendingFit = false
		app.pendingRefit = not cancel and preferences.refitOnRelease
		if not app.pendingFit and not app.pendingRefit then
			graph.editBefore, graph.editFocus = nil, nil
		end
	end

	graph.onMenu = function(position, event)
		app.templateEpoch += 1
		settings.close()
		snap.close()
		app.pathsPopup.close(false)
		view.hints.hide()
		menu.open(PanelScale.mapPoint(position, graph.plot, view.root), controller.session, event)
	end

	local function settleTemplateDrafts(): boolean
		app.wheel.finish(false)

		for _, field in inspector.fields do
			if field.box:IsFocused() or field.pending then
				if not inspector.commitDraft(field) then
					return false
				end

				field.cancel = true
				field.box:ReleaseFocus(false)
			end
		end

		return true
	end

	local function applyTemplate(preset: number | string, mirrored: boolean?): boolean
		if not settleTemplateDrafts() then
			return false
		end

		input:finish(true)
		local s = controller.session
		if not s then
			return false
		end

		if s.ending then
			s:settle()
		end

		local preserve = MouseGestures.held("preserve", input.mouseSettings, input.modifiers)
		local source = s:presetSource(preserve)
		local id = if type(preset) == "number" then "builtin:" .. preset else preset
		local doc, problem

		if Presets.describe(id) then
			doc, problem = Presets.makeId(id, app.definition, source, preserve, mirrored)
		elseif app.curveRow then
			doc, problem = app.curveRow.resolve(id, preserve, mirrored)
		end

		if not doc then
			s.message = problem or "Could not prepare curve preset"
			s:emit()
			return false
		end

		local applied = app.perform({ kind = "Replace", preset = doc })
		if applied then
			s:rememberPreset(source, preserve)
		end

		s:select({}, nil)
		return applied
	end
	app.applyTemplate = applyTemplate

	app.curveRow = CurveRow.new(view, app.overlays, input, app.scope, {
		record = function(label, before, after)
			local function patch(expected: string, desired: string): boolean
				local ok, message = preferenceStore:patchCurveLibrary(
					preferences,
					expected,
					desired,
					function()
						return not app.cleaned
					end
				)

				if ok and app.curveRow then
					app.curveRow.refresh()
				end

				app.actionMessage, app.renderPending = message or "", true
				return ok
			end

			return app.uiHistory.record(label, function()
				return patch(after, before)
			end, function()
				return patch(before, after)
			end)
		end,

		read = function()
			return preferenceStore:readCurveLibrary(preferences)
		end,

		patch = function(expected, desired, guard)
			return preferenceStore:patchCurveLibrary(preferences, expected, desired, guard)
		end,

		generation = function()
			return app.templateEpoch
		end,

		getSession = getSession,

		definition = function()
			return app.definition
		end,

		settle = settleTemplateDrafts,

		apply = function(id, mirrored)
			return applyTemplate(id, mirrored)
		end,

		message = function(message)
			app.actionMessage, app.renderPending = message, true
			local s = getSession()
			if s then
				s.message = message
				s:emit()
			end
		end,

		context = function()
			if
				app.module ~= "Curves"
				or app.definition.valueEditor == "ColorGradient"
				or settings.frame.Visible
				or snap.frame.Visible
				or menu.frame.Visible
			then
				return nil
			end

			local s = getSession()
			return if s
				then { owner = Draft.owner(s), epoch = s.epoch, revision = s.revision, keyId = s.document.id }
				else {
					owner = app.preferenceOwner,
					epoch = app.templateEpoch,
					revision = 0,
					keyId = "curve-row",
				}
		end,

		available = function()
			return app.module == "Curves"
				and app.definition.valueEditor ~= "ColorGradient"
				and not settings.frame.Visible
				and not snap.frame.Visible
				and not menu.frame.Visible
		end,
	})
end

-- Connects the template buttons and the color reset.
function CurveControls.connect(app: Context.Context)
	local scope = app.scope
	local view = app.view
	local colorContext = app.colorContext
	local modules = app.modules
	local settings = app.settings
	local snap = app.snap

	app.templateActions = app.curveRow.actions

	scope:track(view.tools[1].Activated:Connect(function()
		app.dispatch("FitAll")
	end))

	scope:track(view.tools[2].Activated:Connect(function()
		app.dispatch("FitSelection")
	end))

	local snapGesture = false
	scope:track(view.tools[3].Activated:Connect(function()
		if snapGesture then
			snapGesture = false
			return
		end

		app.setSnap(not app.preferences.snap)
	end))

	scope:track(view.tools[3].InputBegan:Connect(function(event)
		snapGesture = app.input:matches("snap", event, nil, view.tools[3])
		if snapGesture then
			app.pathsPopup.close(false)
			settings.close()
			app.menu.close()
			view.hints.hide()

			if snap.frame.Visible then
				snap.close()
			else
				app.templateEpoch += 1
				snap.open()
				snap.beginHold(event)
			end
		end
	end))

	local function resetColor()
		if not colorContext.gradient then
			return false
		end

		return colorContext.gradient.reset()
	end

	CommandRegistry.tag(view.colorReset, "Color.Reset")
	scope:track(view.colorReset.Activated:Connect(resetColor))

	scope:track(view.settings.Activated:Connect(function()
		if settings.frame.Visible then
			settings.close()
		else
			app.openSettings()
		end
	end))

	app.typing = function(): boolean
		return (modules[app.module] ~= nil and modules[app.module].typing())
			or settings.typing()
			or app.pathsPopup.picker.typing()
			or (colorContext.gradient ~= nil and colorContext.gradient.typing())
			or (colorContext.view ~= nil and colorContext.view.typing())
			or (app.creation ~= nil and app.creation.typing())
			or (app.launcherCreation ~= nil and app.launcherCreation.typing())
			or (app.quick ~= nil and app.quick.typing())
			or game:GetService("UserInputService"):GetFocusedTextBox() ~= nil
	end
end

return CurveControls
