--!strict
-- The dock widget, its toolbar button and the saved preferences it opens with.
local Identity = require(script.Parent.Parent.Shared.ProductIdentity)
local ToolbarIcons = require(script.Parent.Parent.ToolbarIcons)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local PreferenceStore = require(script.Parent.Parent.studio.PreferenceStore)
local ActionHistory = require(script.Parent.Parent.studio.ActionHistory)
local CommandRegistry = require(script.Parent.Parent.editor.CommandRegistry)
local Scope = require(script.Parent.Parent.ui.Scope)
local PanelScale = require(script.Parent.Parent.ui.PanelScale)
local Styles = require(script.Parent.Parent.ui.GraphStyle)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local SourceEnabled = require(script.Parent.Parent.studio.SourceEnabled)
local Context = require(script.Parent.Context)

local Window = {}

-- Creates the toolbar button, reads the saved preferences and opens the dock widget.
function Window.create(app: Context.Context)
	local pluginInstance = app.pluginInstance
	local buildId = app.buildId

	app.definition = table.clone(app.originalDefinition)
	local scope = Scope.new()
	app.scope = scope
	app.unload = function()
		scope:destroy()
	end

	scope:track(pluginInstance.Unloading:Connect(function()
		app.unload()
	end))

	scope:addCleanup(SourceEnabled.retainHistory())
	app.uiHistory = ActionHistory.new(scope)
	app.quick = nil

	local commands = CommandRegistry.new(function()
		return {}
	end)
	app.commands = commands

	scope:addCleanup(function()
		commands:close()
	end)

	local toolbar = pluginInstance:CreateToolbar(Identity.name)
	app.toolbar = toolbar
	scope:own(toolbar)

	local toggle = toolbar:CreateButton(
		Identity.idPrefix .. "Editor",
		"Show or hide the Prometheus FX editor",
		ToolbarIcons.Editor,
		"Editor"
	)
	app.toggle = toggle
	toggle.ClickableWhenViewportHidden = true

	local stored, settingsAvailable = PreferenceStore.read(pluginInstance)
	app.stored, app.settingsAvailable = stored, settingsAvailable

	if scope.destroyed then
		return
	end

	local preferences =
		Preferences.load(stored, app.definition.absoluteTolerance, app.definition.id, Styles.initial())
	app.preferences = preferences

	local firstOpenForBuild = settingsAvailable
		and preferences.lastOpenedBuild ~= buildId
		and (
			type(stored) ~= "table"
			or type(stored.behaviorVersion) ~= "number"
			or stored.behaviorVersion <= Preferences.version
		)
	app.firstOpenForBuild = firstOpenForBuild

	app.definition.keepInRange = if app.definition.valueType == "Scalar"
			and app.definition.id ~= Definitions.Brightness.id
		then preferences.keepInRange
		else nil

	app.renderedLightBrightness = preferences.lightBrightness
	local widget = pluginInstance:CreateDockWidgetPluginGuiAsync(
		Identity.idPrefix .. app.definition.id .. ".v1",
		app.widgetInfo
			or DockWidgetPluginGuiInfo.new(
				Enum.InitialDockState.Right,
				preferences.panelOpen,
				false,
				460,
				660,
				360,
				420
			)
	)
	app.widget = widget

	scope:own(widget)

	if scope.destroyed then
		return
	end

	if firstOpenForBuild then
		preferences.lastOpenedBuild = buildId
	end

	preferences.panelOpen = widget.Enabled
	widget.Title = Identity.name
	widget.ZIndexBehavior = Enum.ZIndexBehavior.Global
	local physicalHost: GuiBase2d = if type(widget) == "table" then (widget :: any).container else widget
	app.physicalHost = physicalHost
	CommandRegistry.attach(physicalHost, commands)

	local panelScale = PanelScale.attach(physicalHost, scope)
	app.panelScale = panelScale
	panelScale.set(preferences.panelScale)
	local panelRoot = panelScale.root
	app.panelRoot = panelRoot
	panelRoot.ZIndex = 0
	panelRoot.BackgroundTransparency = 0
	app.uiHost = setmetatable({
		container = panelRoot,
		WindowFocused = widget.WindowFocused,
		WindowFocusReleased = widget.WindowFocusReleased,

		GetRelativeMousePosition = function()
			return widget:GetRelativeMousePosition()
		end,

		GetPropertyChangedSignal = function(_self, property)
			return widget:GetPropertyChangedSignal(property)
		end,

		BindToClose = function(_self, callback)
			widget:BindToClose(callback)
		end,
	}, {
		__index = function(_self, key)
			return (widget :: any)[key]
		end,

		__newindex = function(_self, key, value)
			(widget :: any)[key] = value
		end,
	}) :: any
end

return Window
