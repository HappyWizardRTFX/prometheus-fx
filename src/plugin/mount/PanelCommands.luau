--!strict
-- Quick menu commands for tabs, curve tools and the button column.
local RunService = game:GetService("RunService")
local CommandRegistry = require(script.Parent.Parent.editor.CommandRegistry)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local EffectCreator = require(script.Parent.Parent.studio.EffectCreator)
local ShapeSelection = require(script.Parent.Parent.editor.ShapeSelection)
local Context = require(script.Parent.Context)

local PanelCommands = {}

-- Adds the tabs, pages, curve shapes, Paths and New.
function PanelCommands.register(app: Context.Context)
	local commands = app.commands
	local panelUi = app.panelUi
	local controller = app.controller
	local addAction = app.addAction
	local propertyOptions = app.propertyOptions
	local propertyTargets = app.propertyTargets
	local propertyControls = app.propertyControls

	for _, def in Definitions.product do
		table.insert(
			propertyOptions,
			{ value = def.property, title = def.property, icon = panelUi.iconNames[def.property] }
		)

		propertyControls[def.property] = panelUi.buttons[def.id]
		propertyTargets[def.property] = def
	end

	CommandRegistry.options(
		app.panelRoot,
		"Curve.Property",
		"Curve",
		"Curve",
		propertyControls,
		propertyOptions,
		function(value)
			app.switchProperty(propertyTargets[value])

			return (
				app.definition.property == value
				or (app.definition.id == Definitions.Brightness.id and value == "Color")
			) and app.module == "Curves"
		end,
		function()
			return if app.definition.id == Definitions.Brightness.id then "Color" else app.definition.property
		end,
		function()
			return app.widget.Enabled
		end
	)

	for _, name in { "Curves", "Emitter", "Texture" } do
		addAction(
			"Panel." .. name,
			name,
			"Panel",
			name,
			app.rail:FindFirstChild(name) :: GuiButton,
			function()
				return app.switchModule(name, true)
			end
		)
	end

	for name, button in app.shapeBar.buttons do
		addAction(name, app.names.labels[name], "Curve", name, button, function()
			app.dispatch(name)
		end, function()
			local available, reason = app.quickCurveContext()
			if not available then
				return false, reason
			end

			if app.definition.valueEditor == "ColorGradient" then
				return false, "Not for colors"
			end

			local state = ShapeSelection.read(controller.session)
			if state.total == 0 then
				return false, "No keys selected"
			end

			return ShapeSelection.enabled(state, name), state.reason
		end)
	end

	commands:register({
		id = "Emitter.TogglePaths",
		title = "Paths",
		group = "Panel",
		kind = "toggle",
		icon = "Paths",
		shortcut = "TogglePaths",
		value = app.paths.on,

		poll = function()
			if app.paths.on() then
				return true
			end

			local available, reason = app.paths.canShow()
			if not available then
				return false, reason
			end

			if not controller.target and not app.groupMode then
				return false, "Select an emitter to see its paths."
			end

			return true
		end,

		run = app.togglePaths,
	})

	commands:bind(app.pathsButton, "Emitter.TogglePaths")
	addAction("NewEffect", "New effect", "Panel", "New", app.creation.button, function()
		app.creation.open()
	end)

	addAction(
		"SelectEmitters",
		"Select emitters",
		"Panel",
		"SelectEmitters",
		app.selectEmitters.button,
		function()
			return app.selectEmitters.request("Parent")
		end
	)
end

-- Adds Fit, Normalize and the other curve tools.
function PanelCommands.registerCurveTools(app: Context.Context)
	local commands = app.commands
	local view = app.view
	local controller = app.controller
	local getCreationMode = app.getCreationMode
	local addAction = app.addAction
	local quickCurveContext = app.quickCurveContext

	for i, id in { "FitAll", "FitSelection" } do
		addAction(id, app.names.labels[id], "Curve", id, view.tools[i], function()
			if not app.actionAllowed(id) then
				return false
			end

			app.dispatch(id)
			return true
		end, function()
			local available, reason = quickCurveContext()
			if not available then
				return false, reason
			end

			if not controller.session or controller.session.deleted then
				return false, "Select an emitter"
			end

			return view.tools[i].Active, nil
		end)
	end

	commands:register({
		id = "New.Classic",
		title = "New · Classic",
		group = "Panel",
		kind = "action",
		icon = "New",

		poll = function()
			return app.availableCreation(getCreationMode())
		end,

		run = function()
			return app.createEffect(getCreationMode() :: EffectCreator.Kind, "classic").ok
		end,
	})

	commands:register({
		id = "DeleteKeys",
		title = "Delete selected keys",
		group = "Curve",
		kind = "action",

		poll = function()
			local available, reason = quickCurveContext()
			if not available then
				return false, reason
			end

			local s = controller.session
			if not s or not next(s.selection) then
				return false, "No keys selected"
			end

			local source = s.document.source
			local curve = source.channels[if source.kind == "ColorGradient" then "r" else "value"]
			if not curve then
				return false, "No keys selected"
			end

			local count = 0

			for _, key in curve.keys do
				if s.selection[key.id] then
					count += 1
				end
			end

			if count == 0 then
				return false, "No keys selected"
			end

			if count == #curve.keys then
				return false,
					if source.kind == "ColorGradient"
						then "The last color stop cannot be deleted"
						else "The last key cannot be deleted"
			end

			return s:isEditable(), s.message
		end,

		run = function()
			local s = controller.session
			return s ~= nil and app.perform({ kind = "Delete", ids = s.selection })
		end,
	})

	addAction("OpenSettings", "Settings", "Panel", "Settings", view.settings, app.openSettings)
end

-- Adds Loop, Snap and the buttons of the column.
function PanelCommands.registerRail(app: Context.Context)
	local commands = app.commands
	local preferences = app.preferences
	local widget = app.widget
	local view = app.view
	local controller = app.controller
	local settleCurves = app.settleCurves
	local transport = app.transport
	local canPreview = app.canPreview
	local updatePreview = app.updatePreview
	local settings = app.settings
	local favoriteTargets = app.favoriteTargets

	commands:register({
		id = "Emitter.Transport.emit",
		title = "Emit",
		group = "Emitter",
		kind = "action",
		icon = "Emit",

		poll = function()
			local targets, reason = favoriteTargets(true)
			if not targets then
				return false, reason
			end

			local ready, why = canPreview()
			return ready, if ready then nil else why or "This stream uses Roblox Enabled and Rate."
		end,

		run = function()
			local targets = favoriteTargets(true)
			if not targets or not canPreview() then
				return false
			end

			if not settleCurves() or (app.spawnEditor and not app.spawnEditor.settle()) then
				return false
			end

			app.spawnPreview:setEditFocused(true)
			updatePreview(0)
			return if app.groupMode
				then app.spawnPreview:emitExplicit(targets, "Panel", "Selection")
				else app.spawnPreview:playExplicit(false)
		end,
	})

	commands:register({
		id = "Emitter.Transport.stop",
		title = "Stop",
		group = "Emitter",
		kind = "action",
		icon = "Stop",

		poll = function()
			return app.spawnPreview:canStop(), "No preview to stop."
		end,

		run = function()
			app.stopPreview()
			return true
		end,
	})

	-- With no Explorer selection Quick Favorites can still turn off the
	-- running Loop. The editor header always belongs to its bound layer.
	local function quickLoop(): boolean
		return (#app.groupSelection.roots == 0 and app.spawnPreview.live) or transport.currentLoop()
	end

	local function canLoop(): (boolean, string?)
		if quickLoop() then
			return true, nil
		end

		local targets, reason = favoriteTargets(true)
		if not targets then
			return false, reason
		end

		local ready, why = canPreview()
		return ready, if ready then nil else why or "This stream uses Roblox Enabled and Rate."
	end

	commands:register({
		id = "Emitter.Transport.replay",
		title = "Loop",
		group = "Emitter",
		kind = "toggle",
		icon = "Repeat",
		value = quickLoop,
		poll = canLoop,

		run = function()
			if not canLoop() or not settleCurves() or (app.spawnEditor and not app.spawnEditor.settle()) then
				return false
			end

			updatePreview(0)

			if #app.groupSelection.roots == 0 and app.spawnPreview.live then
				return app.spawnPreview:replayExplicit(false)
			end

			return transport.setCurrentLoop(not transport.currentLoop())
		end,
	})

	commands:register({
		id = "Emitter.Game.code",
		title = "Game code",
		group = "Emitter",
		kind = "action",
		icon = "GameCode",

		poll = function()
			if not widget.Enabled or app.cleaned then
				return false, "The editor is closed."
			elseif app.input.active or app.typing() then
				return false, "Finish the current edit first."
			elseif not app.selectionIsCurrent() then
				return false, "The selection changed. Try again."
			elseif
				app.groupMode or (app.groupSelection.result and #app.groupSelection.result.members > 1)
			then
				return false, "Select one emitter to see its game code."
			elseif not controller.target or not controller.target.Parent then
				return false, "Select a ParticleEmitter."
			end

			return true, nil
		end,

		run = function()
			if settings.frame.Visible then
				settings.close()
			end

			if app.module ~= "Emitter" then
				app.switchModule("Emitter")
			end

			if app.module ~= "Emitter" or not app.spawnEditor then
				return false
			end

			if app.spawnEditor.popover.frame.Visible then
				return { status = "Unchanged" }
			end

			if not app.spawnEditor.openGameCode() then
				return false
			end

			return { status = "Opened", undo = false }
		end,
	})

	commands:register({
		id = "Texture.OpenFromDisk",
		title = "Open from disk",
		group = "Texture",
		kind = "action",

		poll = function()
			return widget.Enabled and not RunService:IsRunning() and not app.typing(),
				"Finish the current edit first."
		end,

		run = function()
			return app.switchModule("Texture")
				and app.module == "Texture"
				and app.textureEditor ~= nil
				and app.textureEditor.controller.importFiles()
		end,
	})

	commands:register({
		id = "Snap",
		title = "Snap",
		group = "Curve",
		icon = "Snap",
		kind = "toggle",

		poll = function()
			return view.tools[3].Active, nil
		end,

		value = function()
			return preferences.snap
		end,

		run = function()
			app.setSnap(not preferences.snap)
			return true
		end,
	})

	commands:bind(view.tools[3], "Snap")

	local railCommands: { [string]: string } = {
		Curves = "Panel.Curves",
		Emitter = "Panel.Emitter",
		Texture = "Panel.Texture",
		Paths = "Emitter.TogglePaths",
		Solo = "SoloGlobal",
		Select = "SelectEmitters",
		New = "NewEffect",
	}

	for name, id in railCommands do
		local label = app.rail:FindFirstChild(name .. "Label")
		if label and label:IsA("TextLabel") then
			commands:bind(label, id)
			label:SetAttribute("PFXRailSlot", name)
		end
	end
end

return PanelCommands
