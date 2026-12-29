--!strict
-- Small windows over the panel, and closing them.
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local Selection = game:GetService("Selection")
local Confirm = require(script.Parent.Parent.ui.ConfirmDialog)
local SnapPopover = require(script.Parent.Parent.ui.SnapPopover)
local KeyMenu = require(script.Parent.Parent.ui.KeyMenu)
local ShapeBar = require(script.Parent.Parent.ui.ShapeBar)
local Launcher = require(script.Parent.Parent.ui.LauncherView)
local Sources = require(script.Parent.Parent.Shared.curves.ValueSource)
local Store = require(script.Parent.Parent.studio.DocumentStore)
local Context = require(script.Parent.Context)

local Popups = {}

-- Creates the snap, key and shape menus, and the launcher of a collapsed panel.
function Popups.create(app: Context.Context)
	local scope = app.scope
	local preferences = app.preferences
	local view = app.view
	local input = app.input
	local graph = app.graph
	local lifeStrip = app.lifeStrip
	local settings = app.settings

	settings.examples.setTextureSource(function()
		if lifeStrip.textureState() ~= "Loaded" then
			return nil
		end

		for _, cell in lifeStrip.cells do
			if cell.image.IsLoaded then
				return cell.image
			end
		end

		return nil
	end)

	view.hint(settings.sizing.handles.Move, "Drag to move Settings")
	scope:track(settings.frame:GetPropertyChangedSignal("Visible"):Connect(function()
		app.renderPending = true
	end))

	app.snap = SnapPopover.new(view.root, view.tools[3], input, scope, preferences.snapStep, function(step)
		preferences.snapStep = step
		graph.snapStep = step
	end, function(step)
		preferences.snapStep = step
		graph.snapStep = step
		app.savePreferences("Snap step")
	end, function()
		return preferences.snapStep
	end)

	app.menu = KeyMenu.new(view.root, scope, function(name)
		app.dispatch(name)
	end, preferences.shortcuts)

	app.shapeBar = ShapeBar.new(view.shapeBar, scope, function(name)
		app.dispatch(name)
	end, view.hint)

	app.openedContext = nil
	local function openEditor()
		app.openedContext = Selection:Get()
		app.setOpen(true)
	end
	app.openEditor = openEditor

	app.launcherRoot, app.launcherButton, app.launcherCard =
		Launcher.new(app.uiHost, scope, openEditor, view.hint, Identity.selectionHint)

	app.launcherInput = input
end

-- Closes popups together, opens Settings and attaches the edited curve.
function Popups.connect(app: Context.Context)
	local view = app.view
	local overlays = app.overlays
	local panelUi = app.panelUi
	local colorContext = app.colorContext
	local groupEdit = app.groupEdit
	local input = app.input
	local graph = app.graph
	local controller = app.controller
	local settings = app.settings

	local function closeOverlays(
		cancelPicker: boolean?,
		releaseCurveImages: boolean?,
		settingsWindow: "Preserve"?,
		keepGroupDifferences: boolean?
	)
		Confirm.get(input).finish(false)

		if app.textureEditor then
			app.textureEditor.closeChannelMenu()
		end

		if panelUi.smallModules then
			panelUi.smallModules.close()
		end

		if groupEdit.chrome and not keepGroupDifferences then
			groupEdit.chrome.popup.close()
		end

		app.actionNotice.clear()
		app.panelNotice.clear()
		app.clearScriptToast()

		if app.railResize then
			app.railResize.closeMore()
		end

		if app.quick and not app.quick.applyingChoice() then
			app.quick.close()
		end

		view.overflow.close()
		app.templateEpoch += 1

		if app.selectEmitters then
			app.selectEmitters.close()
		end

		if app.curveRow then
			app.curveRow.close(releaseCurveImages == true)
		end

		if app.launcherCreation then
			app.launcherCreation.close()
		end

		if app.creation then
			app.creation.close()
		end

		if colorContext.gradient then
			colorContext.gradient.closePicker(cancelPicker ~= false, true)
		end

		if app.spawnEditor then
			app.spawnEditor.closePopovers()
		end

		app.snap.close()

		if app.pathsPopup then
			app.pathsPopup.close(false)
		end

		if settingsWindow ~= "Preserve" then
			settings.close()
		end

		app.menu.close()
		view.hints.hide()
	end
	app.closeOverlays = closeOverlays

	app.openSettings = function(): boolean
		if app.cleaned or not app.preferences.panelOpen then
			return false
		end

		app.templateEpoch += 1

		if colorContext.gradient and colorContext.gradient.picker.frame.Visible then
			return false
		end

		input:finish(false)

		if
			not app.settleCurves()
			or (app.module == "Emitter" and app.spawnEditor and not app.spawnEditor.settle())
		then
			return false
		end

		local focused = game:GetService("UserInputService"):GetFocusedTextBox()

		if focused and overlays.Parent and focused:IsDescendantOf(overlays.Parent) then
			focused:ReleaseFocus(false)
		end

		closeOverlays()
		settings.frame:SetAttribute("Module", app.module)
		settings.frame:SetAttribute("Property", app.definition.property)
		settings.frame:SetAttribute("EditorKind", app.definition.valueEditor)
		settings.open()

		if app.inputRouter then
			app.inputRouter.synchronize()
		end

		return true
	end

	local function saveView()
		local s = controller.session
		if s and not s.deleted then
			s:settle()
			app.cachedViews[app.definition.id] = {
				bounds = table.clone(graph.bounds),
				selection = table.clone(s.selection),
				active = s.activeId,
				document = Sources.copyDocument(s.document),
				expected = s.expected,
			}
		end
	end
	app.saveView = saveView

	local function attachSession(picking: boolean?)
		local s = controller.session
		local cached = if controller.target == app.cachedTarget
			then app.cachedViews[app.definition.id]
			else nil
		if
			s
			and cached
			and Store.sameNative(s.expected.native, cached.expected.native)
			and s.expected.metadata == cached.expected.metadata
		then
			s.document = Sources.copyDocument(cached.document)
			s.selection = table.clone(cached.selection)
			s.activeId = cached.active
			if s.initial then
				s.initial.doc = Sources.copyDocument(s.document)
			end
		end

		-- Picking another emitter always fits its curve (the old AutoFit setting
		-- is retired; its stored value is preserved but ignored). graph.autoFit
		-- stays as an internal switch for tests that need a fixed view.
		local restored = if s
				and cached
				and Store.sameNative(s.expected.native, cached.expected.native)
				and (picking == false or not graph.autoFit)
			then cached.bounds
			else nil
		graph:setSession(s, picking ~= false, restored)
	end
	app.attachSession = attachSession
end

return Popups
