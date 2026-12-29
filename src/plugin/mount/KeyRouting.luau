--!strict
-- Decides which part of the panel receives a key press, a click or a wheel turn.
local Confirm = require(script.Parent.Parent.ui.ConfirmDialog)
local Context = require(script.Parent.Context)
local Input = require(script.Parent.Parent.ui.InputAdapter)
local InputRouter = require(script.Parent.Parent.ui.InputRouter)

local KeyRouting = {}

local UserInputService = game:GetService("UserInputService")

local function quickMenuKey(
	app: Context.Context,
	key: string,
	shift: boolean,
	control: boolean,
	alt: boolean
): boolean
	-- While Settings records a shortcut, the keys belong to the recording.
	local handled = not app.settings.recordingKey() and app.quick.key(key, shift, control, alt)

	if handled and app.quick.isOpen() and app.pathsPopup.frame.Visible then
		app.pathsPopup.close(false)
	end

	return handled
end

-- Undo and Redo. An edit in progress is finished first, so it is never undone by half.
local function historyKey(
	app: Context.Context,
	key: string,
	shift: boolean,
	control: boolean,
	alt: boolean
): boolean
	local input = app.input
	if not control or alt or (key ~= "Z" and key ~= "Y") or Confirm.get(input).frame.Visible then
		return false
	end

	app.wheel.finish(false)
	input:finish(false)

	local gradient = app.colorContext.gradient
	if gradient and not gradient.settlePickerHistory() then
		return true
	end

	if not app.settleCurves() or (app.spawnEditor and not app.spawnEditor.settle()) then
		return true
	end

	if key == "Y" or shift then
		app.uiHistory.redo()
	else
		app.uiHistory.undo()
	end

	gradient = app.colorContext.gradient
	if gradient and gradient.picker.frame.Visible then
		local session = app.controller.session
		if session then
			session:historyChanged()
		end

		gradient.syncPickerHistory()
	end

	app.renderPending = true
	return true
end

-- Highlights the edges that can be dragged.
local function hoverEdges(app: Context.Context, event: InputObject): boolean
	local gradient = app.colorContext.gradient
	local railEdge = app.railResize.hover(event)
	local rampEdge = gradient and gradient.controls.resize.hover(event)
	local fieldsEdge = app.panelUi.inspectorResize.hover(app.input:snapshot(event, "move").ctrl)

	app.panelUi.bodyScroll.refresh()
	return railEdge or rampEdge == true or fieldsEdge
end

local function noteActivity(app: Context.Context, event: InputObject)
	if app.groupMode then
		local input, settings = app.input, app.settings
		local preserve = Input.isPress(event.UserInputType)
			and (
				input:inside(app.rail)
				or input:inside(app.view.settings)
				or (settings.frame.Visible and input:inside(settings.frame))
				or (app.pathsPopup.frame.Visible and input:inside(app.pathsPopup.frame))
			)
		app.groupCard.activity(event, preserve)
	end

	if app.curveRow then
		app.curveRow.activity(event)
	end
end

-- The wheel in a small panel: resize it, zoom the graph or change a number.
local function smallPanelWheel(app: Context.Context, event: InputObject, sign: number): boolean
	local panelUi = app.panelUi
	if not panelUi.smallLayout then
		return false
	end

	panelUi.bodyScroll.refresh()

	if Input.eventModifiers(event) then
		app.wheel.finish(false)
		return panelUi.sizeInput.route(event, app.panelRoot)
	end

	local gradient = app.colorContext.gradient
	if app.module ~= "Curves" or gradient and gradient.root.Visible then
		return false
	end

	local kind, target = panelUi.bodyScroll.surface()
	if kind == "Graph" then
		return app.graph:zoomAt(sign, app.input:position(app.graph.plot))
	elseif kind == "Number" then
		return target ~= nil and app.wheel.route(event, target)
	end

	return false
end

local function pagePress(app: Context.Context, event: InputObject): boolean
	local groupChrome = app.groupEdit.chrome
	if groupChrome then
		groupChrome.popup.outside(app.widget:GetRelativeMousePosition())
	end

	if app.curveRow and app.curveRow.outside(event) then
		return true
	end

	local gradient = app.colorContext.gradient

	return app.module == "Curves"
		and gradient ~= nil
		and (gradient.shelf.outside(event) or gradient.picker.press(event))
end

local function pageKey(app: Context.Context, key: string, event: InputObject): boolean
	if key == "Escape" and app.panelUi.smallModules.close() then
		return true
	end

	local flipbook = app.textureEditor and app.textureEditor.flipbook
	if app.module == "Texture" and flipbook and flipbook.key(key) then
		return true
	end

	local gradient = app.colorContext.gradient
	if
		app.module == "Curves"
		and gradient
		and (gradient.shelf.nameKey(event) or gradient.picker.key(event))
	then
		return true
	end

	if app.curveRow and app.curveRow.key(key) then
		return true
	end

	return app.spawnEditor ~= nil and app.spawnEditor.key(key)
end

local function settingsTyping(app: Context.Context): boolean
	local box = UserInputService:GetFocusedTextBox()

	return app.settings.typing() or (box ~= nil and box:IsDescendantOf(app.settings.frame))
end

function KeyRouting.create(app: Context.Context)
	local view = app.view
	local panelUi = app.panelUi
	local colorContext = app.colorContext
	local groupEdit = app.groupEdit
	local input = app.input
	local settings = app.settings
	local snap = app.snap
	local menu = app.menu
	local widget = app.widget

	input.priorityPress = function(event, hit)
		if Input.isPress(event.UserInputType) and app.quick.press(event, hit) then
			return true
		end

		return panelUi.inspectorResize.press(event)
			or app.railResize.press(event)
			or (not input:modalBlocked() and panelUi.sizeInput.press(event))
	end

	app.inputRouter = InputRouter.new(
		view.root,
		input,
		app.scope,
		app.shortcuts,
		app.typing,
		app.dispatch,
		{
			quickKey = function(key, shift, control, alt)
				return quickMenuKey(app, key, shift, control, alt)
			end,

			historyKey = function(key, shift, control, alt)
				return historyKey(app, key, shift, control, alt)
			end,

			railMove = function(event)
				return hoverEdges(app, event)
			end,

			activity = function(event)
				noteActivity(app, event)
			end,

			creation = app.creation,

			moduleWheel = function(surface, sign)
				return colorContext.gradient ~= nil
					and colorContext.gradient.root.Visible
					and colorContext.gradient.scrollStops(surface, sign)
			end,

			smallWheel = function(event, _surface, sign)
				return smallPanelWheel(app, event, sign)
			end,

			snap = snap.frame,
			snapAnchor = view.tools[3],
			closeSnap = snap.close,
			snapKey = snap.key,

			paths = {
				frame = app.pathsPopup.frame :: GuiObject,
				anchor = app.pathsButton :: GuiObject,
				close = app.pathsPopup.close,
				key = app.pathsPopup.key,
			},

			settings = settings.frame,
			settingsContains = settings.contains,
			settingsScaleInput = settings.scaleControls.route,
			panelScaleInput = panelUi.sizeInput.route,

			settingsExamplePress = function(event, receiver)
				return app.pathsPopup.picker.press(event)
					or app.pathsPopup.outside(event)
					or settings.examples.outside(event, receiver)
					or settings.mouseView.route(event)
			end,

			settingsControl = function(held)
				settings.scaleControls.control(held)
				panelUi.inspectorResize.hover(held)
				panelUi.bodyScroll.refresh()
			end,

			settingsAnchor = view.settings,

			settingsTyping = function()
				return settingsTyping(app)
			end,

			settingsKey = settings.key,
			settingsSearchKey = settings.searchKey,
			closeSettings = settings.acceptClose,
			menu = menu.frame,

			closeMenu = function()
				if not menu.justOpened() then
					menu.close()
				end
			end,

			closeAll = app.closeOverlays,

			topEscape = function()
				if app.textureEditor and app.textureEditor.closeChannelMenu() then
					return true
				end

				return groupEdit.chrome ~= nil and groupEdit.chrome.popup.close()
			end,

			modulePress = function(event)
				return pagePress(app, event)
			end,

			moduleKey = function(key, event)
				return pageKey(app, key, event)
			end,
		},
		function()
			app.renderPending = true
		end,
		if type(widget) == "table" then (widget :: any).container else widget,
		function()
			return app.frameMetrics.frames
		end
	)

	app.keyDiagnostics = app.inputRouter.describe
end

return KeyRouting
