--!strict
-- One row for every keyboard shortcut.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local Cards = require(script.Parent.Parent.SettingsCards)
local Action = require(script.Parent.Parent.ActionLease)
local Tooltip = require(script.Parent.Parent.Tooltip)
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Draft = require(script.Parent.Parent.TextDraft)
local Names = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local MouseSettings = require(script.Parent.Parent.MouseSettings)
local ShortcutRow = require(script.Parent.Parent.ShortcutRow)
local ConflictView = require(script.Parent.Parent.BindingConflictView)
local Help = require(script.Parent.Parent.HelpContent)
local HelpData = require(script.Parent.Parent.Parent.editor.UIHelpData)
local Context = require(script.Parent.Context)

local ShortcutRows = {}

-- Creates the introduction and the state of the rows.
function ShortcutRows.create(window: Context.Context)
	local prefs = window.prefs

	local shortcutIntro = window.card("Keys", "ShortcutHelp", 60)
	local help = Cards.label(shortcutIntro, "Click a shortcut to change it. Esc cancels.", 6, 48)
	window.help = help
	help.TextWrapped, help.TextSize = true, 10
	help.Size = UDim2.new(1, -100, 0, 48)

	window.keyConflictCounter = Gui.label(shortcutIntro, {
		Name = "ConflictCounter",
		Text = "0 conflicts",
		Position = UDim2.new(1, -88, 0, 2),
		Size = UDim2.fromOffset(78, 14),
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Right,
		TextColor3 = Gui.colors.muted,
		ZIndex = 94,
	})

	window.bindings = {}
	window.resetKeys = {}
	window.removeKeys = {}
	window.removeIcons = {}
	window.removeActions = {}
	window.bindingValues = {}
	window.bindingActions = {}
	window.resetActions = {}
	window.keySaving = false
	local keyRows: { [string]: Frame } = {}
	window.keyRows = keyRows

	local keyConflicts: { [string]: any } = {}
	window.keyConflicts = keyConflicts
	window.pendingKey = nil

	local function clearKeyConflicts()
		for _, view in keyConflicts do
			view.clear()
		end

		window.pendingKey = nil
	end
	window.clearKeyConflicts = clearKeyConflicts

	local function presentKeyConflict(name: string, chord: string, message: string)
		clearKeyConflicts()
		local other = Names.conflict(prefs.shortcuts, name, chord)
		if not other then
			help.Text = message
			return
		end

		window.pendingKey = {
			name = name,
			chord = chord,
			other = other,
			before = prefs.shortcuts[name],
			otherBefore = prefs.shortcuts[other],
			epoch = window.keyEpoch,
		}

		local view = keyConflicts[name]
		if not view then
			view = ConflictView.new(keyRows[name], window.scope, 34, function(mode)
				return window.resolveKeyConflict(mode)
			end)
			keyConflicts[name] = view
		end

		view.show(
			message,
			Names.labels[other]
				or (keyRows[other] and (keyRows[other]:FindFirstChild("Command") :: TextLabel).Text)
				or other,
			Names.display(prefs.shortcuts[name] or ""),
			Names.plan(prefs.shortcuts, name, chord, "Swap") ~= nil,
			true
		)
	end
	window.presentKeyConflict = presentKeyConflict
end

-- Adds the tooltips of the controls created so far.
function ShortcutRows.createHints(window: Context.Context)
	local scope = window.scope
	local prefs = window.prefs
	local input = window.input
	local pages = window.pages
	local panelSize = window.panelSize
	local brightness = window.brightness
	local gridChoices = window.gridChoices

	local hints = if input
		then Tooltip.get(
			PanelScale.panelRoot(input.root)
				or (if type(input.widget) == "table" then (input.widget :: any).container else input.widget)
		)
		else nil

	local function keyHint(button: GuiObject, text: string)
		button:SetAttribute("HintDelay", 1)

		if hints then
			hints.register(button, text, scope)
		else
			button:SetAttribute("Hint", text)
		end
	end
	window.keyHint = keyHint

	local tabHints: { [string]: string } = {
		Curve = "Curve — Change how the curve graph moves and looks.",
		Color = "Color — Change how the color gradient editor works.",
		Emitter = "Emitter — Choose how Emitter tracks are arranged and shown.",
		Texture = "Texture — Control flipbook sync and try-on labels.",
		Theme = "Theme — Pick Dark, Studio or Light mode and your highlight color.",
		Panel = "Panel — Adjust panel size, left bar buttons and game script.",
		Keys = "Keys — View or change keyboard shortcuts.",
		Mouse = "Mouse — View or change mouse clicks, drags and wheel actions.",
	}
	window.tabHints = tabHints

	for name, button in window.tabButtons do
		keyHint(button, tabHints[name] or name)
	end

	for id in HelpData.Curve do
		local row = window.buttons[id] or pages.Editor:FindFirstChild(id, true)
		if row and row:IsA("GuiObject") then
			local model = Help.card("Curve", id, prefs.mouse, prefs.shortcuts)
			if model then
				keyHint(row, Help.plain(model))
				Help.apply(row, model)
			end
		end
	end

	keyHint(gridChoices.buttons.Open, "Show only the main time and value lines.")
	keyHint(gridChoices.buttons.Rulers, "Keep ticks along the edges and a line at zero.")
	keyHint(gridChoices.buttons.Original, "Use the original grid for the current theme and highlight.")
	keyHint(brightness.buttons.Grey, "Grey: calmer, less light")
	keyHint(brightness.buttons.Soft, "Soft: default")
	keyHint(brightness.buttons.White, "White: crisp, brightest")
	keyHint(panelSize.smaller, "Decrease panel size by 5%")
	keyHint(panelSize.bigger, "Increase panel size by 5%")

	local footer = Gui.button(window.frame, "Diagnostics", {
		Name = "Diagnostics",
		AnchorPoint = Vector2.new(1, 1),
		Position = UDim2.new(1, -12, 1, -8),
		Size = UDim2.fromOffset(98, 22),
		BackgroundTransparency = 1,
		TextSize = 10,
		ZIndex = 92,
	})
	window.footer = footer

	window.mouseView = MouseSettings.new(
		pages.Mouse,
		scope,
		prefs,
		function(row, h)
			window.add("Mouse", row, h)
		end,
		window.invoke,
		window.examples,
		keyHint,
		function()
			window.render()
		end,
		input,
		footer
	)
end

-- Creates the row of an action.
function ShortcutRows.createRows(window: Context.Context)
	local scope = window.scope
	local prefs = window.prefs
	local input = window.input
	local frame = window.frame
	local resetKeys = window.resetKeys
	local removeKeys = window.removeKeys
	local keyHint = window.keyHint
	local actionLabels = window.actionLabels
	local beginBinding = window.beginBinding
	local writeBinding = window.writeBinding

	local function resetBinding(name: string): boolean
		if
			not resetKeys[name]
			or not frame.Visible
			or (window.page ~= "Keys" and not window.searching())
			or window.keySaving
			or (prefs.shortcuts[name] or "") == (Preferences.defaults[name] or "")
		then
			return false
		end

		window.editAction = nil
		window.keyEpoch += 1
		return writeBinding(name, Preferences.defaults[name] or "")
	end
	window.resetBinding = resetBinding

	local function removeBinding(name: string): boolean
		if not removeKeys[name] or (prefs.shortcuts[name] or "") == "" then
			return false
		end

		return writeBinding(name, "")
	end
	window.removeBinding = removeBinding

	local function ensureKeyRow(name: string)
		local entry = ShortcutRow.new(window.pages.Keys, name, actionLabels[name])
		window.examples.register("Keys_" .. name, entry.row, false)
		local command = entry.row:FindFirstChild("Command") :: TextLabel
		local example = entry.row:FindFirstChild("Example")
		if example and example:IsA("GuiButton") then
			local right = example.Position.X.Offset - example.Size.X.Offset - 4
			command.Size = UDim2.new(1, right - command.Position.X.Offset, 0, 34)
		end

		window.keyRows[name] = entry.row
		local button, resetKey, remove = entry.bind, entry.reset, entry.remove
		window.bindings[name], window.bindingValues[name], resetKeys[name], removeKeys[name], window.removeIcons[name] =
			button, entry.value, resetKey, remove, entry.closeIcon

		window.add("Keys", entry.row, 34)
		local registry = Registry.of(entry.row)
		if registry then
			for _, control in { button, resetKey, remove } do
				registry:exclude(control, actionLabels[name], "Helper")
			end
		end

		keyHint(entry.row, "")
		keyHint(button, "")
		resetKey:SetAttribute("PFXCenterHint", true)

		keyHint(
			resetKey,
			"Back to "
				.. (
					if (Preferences.defaults[name] or "") == ""
						then "unbound"
						else Names.display(Preferences.defaults[name])
				)
		)

		keyHint(remove, "Remove shortcut")

		if input then
			local function keyContext(): Draft.Context?
				if not frame.Visible or window.page ~= "Keys" then
					return nil
				end

				return { owner = window.keyOwner, epoch = window.keyEpoch, revision = 0, keyId = name }
			end

			window.bindingActions[name] = Action.bind(button, scope, input, keyContext, function()
				return window.keyEpoch
			end, function()
				return not window.keySaving
			end, function()
				return beginBinding(name)
			end)

			window.removeActions[name] = Action.bind(remove, scope, input, keyContext, function()
				return window.keyEpoch
			end, function()
				return not window.keySaving and (prefs.shortcuts[name] or "") ~= ""
			end, function()
				return removeBinding(name)
			end)

			window.resetActions[name] = Action.bind(resetKey, scope, input, keyContext, function()
				return window.keyEpoch
			end, function()
				return not window.keySaving
			end, function()
				return resetBinding(name)
			end)
		else
			scope:track(button.Activated:Connect(function()
				beginBinding(name)
			end))

			scope:track(remove.Activated:Connect(function()
				removeBinding(name)
			end))

			scope:track(resetKey.Activated:Connect(function()
				resetBinding(name)
			end))
		end
	end

	for _, name in Names.actions do
		ensureKeyRow(name)
	end
end

return ShortcutRows
