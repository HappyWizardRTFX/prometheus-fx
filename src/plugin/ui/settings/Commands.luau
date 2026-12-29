--!strict
-- Makes the controls available as commands and to the keyboard.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Shortcuts = require(script.Parent.Parent.Parent.editor.ShortcutController)
local NewEffects = require(script.Parent.Parent.Parent.editor.NewEffectDefaults)
local Context = require(script.Parent.Context)

local Commands = {}

-- Registers the commands of the window.
function Commands.create(window: Context.Context)
	local scope = window.scope
	local prefs = window.prefs
	local frame = window.frame
	local invoke = window.invoke
	local copyButton = window.copyButton
	local reload = window.reload
	local tint = window.tint
	local accent = window.accent
	local keyHint = window.keyHint
	local footer = window.footer
	local closeButton = window.closeButton

	local function acceptClose()
		if window.settle() then
			window.close()
		end
	end
	window.acceptClose = acceptClose

	keyHint(closeButton, "Close — Close Settings (Esc).")
	keyHint(footer, "Diagnostics — View build info and troubleshooting tools.")
	keyHint(window.back, "Back — Return to Settings.")
	keyHint(copyButton, "Make copy — Duplicate the selected effect without editor-only data.")
	keyHint(reload, "Re-read emitter — Reload curve and track data from the selected emitter.")
	keyHint(window.reset, "Default — Reset fit accuracy back to its default value.")
	keyHint(window.resetPreferences, "Reset all settings — Put every PFX setting back to factory defaults.")
	keyHint(window.resetAll, "Reset all shortcuts — Put every keyboard shortcut back to factory defaults.")

	Registry.control(closeButton, scope, "Settings.Close", "Close Settings", "Settings", "Close", acceptClose)
	Registry.tag(window.shield, "Settings.Close")
	Registry.control(
		footer,
		scope,
		"Settings.Diagnostics",
		"Diagnostics",
		"Settings",
		nil,
		window.toggleDiagnostics
	)

	Registry.control(copyButton, scope, "Settings.Export", copyButton.Text, "Panel", nil, function()
		return invoke("Export")
	end)

	Registry.control(reload, scope, "Settings.Refresh", reload.Text, "Settings", nil, function()
		return invoke("Refresh")
	end)

	for name, tab in window.tabButtons do
		Registry.control(tab, scope, "Settings.Page." .. name, name, "Settings", nil, function()
			if not frame.Visible then
				window.open()
			end

			return window.setPage(if name == "Editor" then window.context().page else name)
		end, function()
			return true
		end)
	end

	local function choices(
		id: string,
		titleText: string,
		map: any,
		values: { string },
		current: () -> string,
		choose: (string) -> ...any
	)
		local options = {}

		for _, v in values do
			table.insert(options, { value = v, title = v })
		end

		Registry.options(frame, "Settings.Choice." .. id, titleText, "Theme", map, options, choose, current)
	end

	choices("ThemeMode", "Theme", window.appearance.buttons, { "Dark", "Studio", "Light" }, function()
		return prefs.themeMode
	end, function(v)
		return invoke("ThemeMode", v)
	end)

	choices(
		"LightBrightness",
		"Light brightness",
		window.brightness.buttons,
		{ "Grey", "Soft", "White" },
		function()
			return prefs.lightBrightness
		end,
		function(v)
			return invoke("LightBrightness", { value = v, commit = true })
		end
	)

	choices(
		"Accent",
		"Accent color",
		accent.buttons,
		(function()
			local ids = {}

			for id in accent.buttons do
				table.insert(ids, id)
			end

			table.sort(ids)
			return ids
		end)(),
		function()
			return prefs.accent
		end,
		accent.choose
	)

	do
		local ids = {}

		for id in tint.buttons do
			table.insert(ids, id)
		end

		table.sort(ids)
		choices("ThemeTint", "Panel tint", tint.buttons, ids, function()
			return prefs.themeTint.preset
		end, tint.choose)
	end

	do
		local options = {}
		for _, option in NewEffects.options do
			table.insert(options, { value = option.texture, title = option.label })
		end

		Registry.options(
			frame,
			"Settings.Choice.NewEffectTexture",
			"Texture for new effects",
			"Theme",
			window.textureButtons,
			options,
			function(v)
				return invoke("NewEffectTexture", v)
			end,
			function()
				return prefs.newEffectTexture
			end
		)
	end

	scope:track(closeButton.Activated:Connect(acceptClose))
end

-- Handles a key press while the window is open.
function Commands.createKeys(window: Context.Context)
	local input = window.input
	local help = window.help

	local function key(keyName: string, leftShift: boolean, control: boolean, alt: boolean): boolean
		if not window.frame.Visible then
			return false
		end

		if window.page == "Mouse" and window.mouseView.key(keyName) then
			return true
		end

		if keyName == "Escape" then
			if window.examples.dismiss() then
				return true
			end

			if window.ownsCapture() and input then
				input:finish(true)
				return true
			end

			if window.editAction then
				window.clearKeyConflicts()
				window.keyEpoch += 1
				window.editAction = nil
				help.Text = "Shortcut change cancelled."
				window.render()
			elseif window.searching() then
				window.searchView.close()
			else
				window.close()
			end

			return true
		end

		if not window.editAction then
			return true
		end

		if
			keyName == "LeftShift"
			or keyName == "RightShift"
			or keyName == "LeftControl"
			or keyName == "RightControl"
			or keyName == "LeftAlt"
			or keyName == "RightAlt"
		then
			return true
		end

		if keyName == "Delete" or keyName == "Backspace" then
			help.Text = "Use a key with Ctrl, Alt or Shift. Avoid Studio shortcuts."
			return true
		end

		local chord = Shortcuts.chord(keyName, leftShift, control, alt)
		window.writeBinding(window.editAction, chord)
		return true
	end
	window.key = key
end

return Commands
