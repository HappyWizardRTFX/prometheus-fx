--!strict
-- The Settings window itself: frame, title, tabs and the pages they open.
local Gui = require(script.Parent.Parent.Gui)
local Icons = require(script.Parent.Parent.Icons)
local Cards = require(script.Parent.Parent.SettingsCards)
local PopupResize = require(script.Parent.Parent.PopupResize)
local Tokens = require(script.Parent.Parent.DesignTokens)
local Catalog = require(script.Parent.Parent.SettingsCatalog)
local PopupScale = require(script.Parent.Parent.PopupScale)
local SettingsExamples = require(script.Parent.Parent.SettingsExamples)
local Context = require(script.Parent.Context)

local WindowFrame = {}

-- Creates the frame, the title and the empty tabs.
function WindowFrame.create(window: Context.Context)
	local root = window.root
	local scope = window.scope
	local prefs = window.prefs
	local input = window.input
	local defaultTolerance = window.defaultTolerance

	local function defaultValue(): number
		return if type(defaultTolerance) == "function" then defaultTolerance() else defaultTolerance or 0.01
	end
	window.defaultValue = defaultValue

	local scaleOwner = if input then input.root else root
	window.scaleOwner = scaleOwner

	local frame = Gui.frame(root, {
		Name = "Settings",
		Active = true,
		Visible = false,
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Position = UDim2.fromOffset(12, 12),
		Size = UDim2.new(1, -24, 1, -24),
		ZIndex = 90,
		ClipsDescendants = true,
	})
	window.frame = frame

	window.examples = SettingsExamples.new(frame, scaleOwner, scope, input, prefs, function(size)
		window.action("ExampleSize", size)
	end, window.exampleHistory)

	Gui.corner(frame, 7)
	Gui.stroke(frame, Gui.tint("border", Gui.colors.border))

	local shield = Gui.button(root, "", {
		Name = "SettingsShield",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.colors.black,
		BackgroundTransparency = 0.7,
		Visible = false,
		Active = true,
		InputSink = Enum.InputSink.All,
		AutoButtonColor = false,
		ZIndex = 89,
	})
	window.shield = shield
	shield:SetAttribute("PFXControlKind", "Backdrop")

	if input then
		input:addModal(shield, frame)
	end

	local sizing = PopupResize.new(root, frame, scope, input, function()
		return Vector2.new(prefs.settingsWidth, prefs.settingsHeight)
	end, function(size, position)
		prefs.settingsWidth, prefs.settingsHeight = size.X, size.Y
		prefs.settingsX, prefs.settingsY = position.X, position.Y
		window.save()
	end, function()
		return Vector2.new(prefs.settingsX, prefs.settingsY)
	end, function()
		return window.settle()
	end, Vector2.new(344, 260))
	window.sizing = sizing

	frame:SetAttribute(PopupScale.attribute, prefs.settingsScale)
	PopupScale.attach(frame, frame, scope, sizing.reconcile, Vector2.new(344, 260), true)
	sizing.handles.Move.Position = UDim2.fromOffset(3, 7)
	sizing.handles.Move.Size = UDim2.new(1, -158, 0, 30)
	local grip = Icons.mount(sizing.handles.Move, "Grip", Tokens.colors.grip, 16)
	grip.AnchorPoint = Vector2.zero
	grip.Position = UDim2.fromOffset(0, 5)

	local windowTitle = Cards.label(sizing.handles.Move, "Settings", 0, 26)
	window.windowTitle = windowTitle

	-- Grip[16] body ends at column10; its one-alpha AA fringe ends at11.
	local titleLeft = (10 + 1) + 6
	windowTitle.Position = UDim2.fromOffset(titleLeft, 0)
	windowTitle.Size, windowTitle.TextSize = UDim2.new(1, -(titleLeft + 2), 0, 26), 13
	windowTitle.TextTruncate = Enum.TextTruncate.AtEnd

	window.tabs = Gui.frame(frame, {
		Name = "Tabs",
		BackgroundTransparency = 1,
		Position = UDim2.fromOffset(8, 38),
		Size = UDim2.new(1, -16, 0, 40),
		ZIndex = 91,
	})

	window.pages = {}
	window.tabButtons = {}
	window.page = "Editor"
	window.diagnosticsReturn = "Editor"

	local function context()
		return Catalog.context(
			(frame:GetAttribute("Module") :: string?) or "Curves",
			(frame:GetAttribute("EditorKind") :: string?) or "ScalarEnvelope"
		)
	end
	window.context = context

	window.editAction = nil
	window.searchView = nil
	local function searching(): boolean
		return window.searchView ~= nil and window.searchView.active()
	end
	window.searching = searching

	window.keyEpoch = 0
	window.toleranceDraft = nil
	window.layoutPending = nil
	window.layoutRevision = 0
	window.layoutRequested = nil
	window.bindingReveal = nil

	local function cancelLayout()
		window.layoutRevision += 1

		if window.layoutPending then
			window.layoutPending:Disconnect()
			window.layoutPending = nil
		end
	end
	window.cancelLayout = cancelLayout
end

return WindowFrame
