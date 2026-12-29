--!strict
-- Every setting that the search can find, with the words people may type for it.
local IconImage = require(script.Parent.Parent.IconImage)
local Preferences = require(script.Parent.Parent.Parent.editor.Preferences)
local Names = require(script.Parent.Parent.Parent.editor.ShortcutNames)
local Gestures = require(script.Parent.Parent.Parent.editor.MouseGestures)
local Helpers = require(script.Parent.Helpers)
local Context = require(script.Parent.Context)
local CatalogWriter = require(script.Parent.CatalogWriter)

local Catalog = {}

type Writer = CatalogWriter.Writer

local TIMES = "\u{00D7}"

local keySymbols: { [string]: string } = {
	SoloGlobal = "Solo",
	RestoreEmitters = "Eye",
	EmitSelection = "Emit",
	TogglePaths = "Paths",
	OpenQuickMenu = "FavoriteStar",
}

local keyWords: { [string]: string } = {
	OpenQuickMenu = "open quick favorites menu",
	Auto = "smooth key shape",
	Break = "broken key shape",
	Constant = "step key shape",
	Weighted = "tangents handles",
	Normalize = "fit values between 0 and 1 normalize",
	SoloGlobal = "solo all emitters isolate",
	RestoreEmitters = "restore emitters unmute show",
	EmitSelection = "emit selection play effect",
	TogglePaths = "show or hide particle paths",
}

-- Editor tab: how keys and the graph behave.
local function addCurve(writer: Writer)
	local port = writer.port
	local prefs = writer.prefs
	local invoke = writer.invoke
	local add = writer.add
	local toggle = writer.toggle
	local choice = writer.choice

	choice("Editor", "EdgeBehavior", "When a key goes past the edge", "Grow the graph, let it go, or stop", {
		{ value = "Grow", label = "Grow" },
		{ value = "Free", label = "Off-screen" },
		{ value = "Stop", label = "Stop" },
	}, function()
		return prefs.edgeBehavior
	end, function(value)
		return invoke("EdgeBehavior", value)
	end, "border limit outside grow free stop off-screen")

	toggle(
		"Editor",
		"RefitOnRelease",
		"Refit after I let go",
		"Show the curve again",
		"SettingRefit",
		"fit zoom view"
	)

	add({
		id = "GrowSpeed",
		page = "Editor",
		kind = "choice",
		title = "How fast the graph grows",
		hint = "Only for Grow the graph",
		words = "speed zoom expand grow",
		options = {
			{ value = "0.02", label = "0.02" .. TIMES },
			{ value = "0.1", label = "0.1" .. TIMES },
			{ value = "0.3", label = "0.3" .. TIMES },
			{ value = "1", label = "1" .. TIMES },
		},

		dynamicHint = function()
			return string.format(
				"Now %.2g%s %s Only for Grow the graph",
				prefs.growSpeed,
				TIMES,
				Helpers.MIDDOT
			)
		end,

		get = function()
			return string.format("%.2g", prefs.growSpeed)
		end,

		set = function(value)
			local parsed = tonumber(value)
			return parsed ~= nil and invoke("GrowSpeed", parsed)
		end,

		blocked = function(): (string?, string?, (() -> any)?)
			if prefs.edgeBehavior ~= "Grow" then
				return "Only works with Grow the graph.",
					"Use Grow",
					function()
						return invoke("EdgeBehavior", "Grow")
					end
			end

			return nil, nil, nil
		end,
	})

	toggle(
		"Editor",
		"ShapeBar",
		"Key shape bar",
		"Smooth, Broken, Linear, Step and Tangents",
		"SettingShapeBar",
		"interpolation handle tangent"
	)

	toggle(
		"Editor",
		"LifeStrip",
		"Particle life strip",
		"One particle from birth to death",
		"SettingLifeStrip",
		"preview lifetime"
	)

	add({
		id = "LifeStripTexture",
		page = "Editor",
		kind = "toggle",
		title = "Show the emitter's texture",
		hint = "Particle life strip " .. Helpers.MIDDOT .. " Use the emitter's image",
		icon = "LifeStrip",
		words = "particle life strip picture image",
		example = "LifeStripTexture",

		get = function()
			return port.toggleValue("LifeStripTexture")
		end,

		set = function()
			return invoke("LifeStripTexture")
		end,

		blocked = function(): (string?, string?, (() -> any)?)
			if not prefs.lifeStrip then
				return "Turn on Particle life strip first.",
					"Turn on",
					function()
						return invoke("LifeStrip")
					end
			end

			return nil, nil, nil
		end,
	})

	toggle(
		"Editor",
		"DragValues",
		"Show numbers while dragging",
		"A small value tag follows the key",
		"SettingDragValues",
		"value label tag"
	)
end

-- Editor tab: what the graph shows while you work.
local function addCurveFeedback(writer: Writer)
	local port = writer.port
	local prefs = writer.prefs
	local invoke = writer.invoke
	local add = writer.add
	local toggle = writer.toggle
	local choice = writer.choice

	toggle(
		"Editor",
		"SnapGlow",
		"Light up Snap while held",
		"Turn it off if the flicker bothers you.",
		"SettingSnapGlow",
		"glow flash"
	)

	toggle(
		"Editor",
		"Bump",
		"Bump at limits",
		"A short line flashes at the limit",
		"SettingBump",
		"edge flash"
	)

	toggle(
		"Editor",
		"ModeFeedback",
		"Ripple keys",
		"One soft ring, barely there",
		"SettingRipple",
		"ring animation feedback"
	)

	toggle("Editor", "Crossing", "Keys can pass", "Drag past neighbours", "SettingKeysPass", "order cross")
	toggle(
		"Editor",
		"KeepRange",
		"Keep in range",
		"Stop curves at limits that make sense",
		"SettingKeepRange",
		"clamp limit size transparency brightness"
	)

	choice("Editor", "NewKeyShape", "New keys start as", "Shape for keys you add", {
		{ value = "Smooth", label = "Smooth" },
		{ value = "Broken", label = "Broken" },
	}, function()
		return prefs.newKeyShape
	end, function(value)
		return invoke("NewKeyShape", value)
	end, "auto break")

	add({
		id = "NewKeyTangents",
		page = "Editor",
		kind = "flag",
		title = "New keys get tangents",
		hint = "Add tangent handles to keys you add",
		icon = "Weighted",
		words = "new key shape handle weighted",

		get = function()
			return prefs.newKeyTangents == true
		end,

		set = function()
			return invoke("NewKeyTangents", not prefs.newKeyTangents)
		end,
	})

	choice(
		"Editor",
		"BottomNumbers",
		"Number size in the bottom panel",
		"How big the Time and Value fields are",
		{
			{ value = "72", label = "Small" },
			{ value = "108", label = "Medium" },
			{ value = "144", label = "Large" },
		},
		function()
			return tostring(Preferences.inspectorSize(prefs.inspectorHeight))
		end,
		function(value)
			return invoke("InspectorHeight", tonumber(value))
		end,
		"inspector height time value"
	)

	add({
		id = "FitAccuracy",
		page = "Editor",
		kind = "choice",
		title = "Fit accuracy",
		hint = "Fewer points: lighter. More points: closer.",
		words = "in the game copy points tolerance precise loose",
		options = {
			{ value = "Loose", label = "Loose" },
			{ value = "Normal", label = "Normal" },
			{ value = "Precise", label = "Precise" },
			{ value = "Custom", label = "Custom" },
		},
		get = port.accuracyMode,

		set = function(value)
			return port.chooseAccuracy(value :: string)
		end,

		blocked = function(): (string?, string?, (() -> any)?)
			local descriptor = port.context()
			if descriptor.page ~= "Editor" then
				return "Open a curve to change this.", nil, nil
			end

			if descriptor.fitAccuracy == false then
				return "Not used for this curve.", nil, nil
			end

			return nil, nil, nil
		end,
	})
end

-- Emitter tab.
local function addEmitter(writer: Writer)
	local prefs = writer.prefs
	local invoke = writer.invoke
	local toggle = writer.toggle
	local choice = writer.choice

	choice("Emitter", "EmitterLayout", "Layout", "Same settings, different look", {
		{ value = "Cards", label = "Cards" },
		{ value = "Stack", label = "Stack" },
	}, function()
		return prefs.emitterLayout
	end, function(value)
		return invoke("EmitterLayout", value)
	end, "emitter tracks cards stack look")

	toggle(
		"Emitter",
		"ShowTimeline",
		"Show timeline",
		"A picture of when particles appear",
		"TimelineView",
		"emitter time graph"
	)

	toggle(
		"Emitter",
		"EffectTimer",
		"Show effect timer",
		"Seconds since Emit, while the preview plays",
		"Timer",
		"emitter clock seconds"
	)
end

-- Texture tab.
local function addTexture(writer: Writer)
	local toggle = writer.toggle

	toggle(
		"Texture",
		"TextureCopyLabel",
		"Label the temporary copy in the scene",
		"Show a label while trying on a texture",
		"Texture",
		"try on preview name"
	)

	toggle(
		"Texture",
		"FlipbookSync",
		"Apply grid to the emitter",
		"Grid and speed in the Texture tab also change the emitter",
		"LayoutCards",
		"flipbook sync speed frames"
	)
end

-- Theme tab.
local function addTheme(writer: Writer)
	local prefs = writer.prefs
	local invoke = writer.invoke
	local add = writer.add
	local choice = writer.choice
	local open = writer.open

	choice("Theme", "ThemeMode", "Theme", "Dark, Studio or Light", {
		{ value = "Dark", label = "Dark" },
		{ value = "Studio", label = "Studio" },
		{ value = "Light", label = "Light" },
	}, function()
		return prefs.themeMode
	end, function(value)
		return invoke("ThemeMode", value)
	end, "appearance mode dark light studio colors")

	add({
		id = "LightBrightness",
		page = "Theme",
		kind = "choice",
		title = "Light brightness",
		hint = "How bright the Light theme is",
		words = "grey soft white theme",
		options = {
			{ value = "Grey", label = "Grey" },
			{ value = "Soft", label = "Soft" },
			{ value = "White", label = "White" },
		},

		get = function()
			return prefs.lightBrightness
		end,

		set = function(value)
			return invoke("LightBrightness", { value = value, commit = true })
		end,

		blocked = function(): (string?, string?, (() -> any)?)
			if prefs.themeMode ~= "Light" then
				return "Only for the Light theme.",
					"Use Light",
					function()
						return invoke("ThemeMode", "Light")
					end
			end

			return nil, nil, nil
		end,
	})

	choice("Theme", "EnvelopeFill", "Envelope fill", "How the area between curves looks", {
		{ value = "Default", label = "Default" },
		{ value = "Filled", label = "Filled" },
		{ value = "Outline", label = "Outline" },
	}, function()
		return prefs.envelopeFill
	end, function(value)
		return invoke("EnvelopeFill", value)
	end, "range between theme")

	choice("Theme", "GridStyle", "Curve grid", "Lines behind the curve", {
		{ value = "Open", label = "Open" },
		{ value = "Rulers", label = "Rulers" },
		{ value = "Original", label = "Original" },
	}, function()
		return prefs.gridStyle
	end, function(value)
		return invoke("GridStyle", value)
	end, "graph lines ticks rulers")

	open(
		"Theme",
		"AccentColor",
		"Highlight color",
		"Color for active buttons and selections",
		"accent mint blue violet pink lime custom"
	)

	open(
		"Theme",
		"PanelColor",
		"Panel color",
		"Tint the panel background",
		"tint background",
		function(): (string?, string?, (() -> any)?)
			if prefs.themeMode == "Studio" then
				return "The Studio theme uses Studio colors.", nil, nil
			end

			return nil, nil, nil
		end
	)

	open(
		"Theme",
		"NewEffects",
		"Texture for new effects",
		"New effects start with Rate 10 and this texture",
		"default picture image new effect"
	)

	open("Theme", "PathSettings", "Paths", "How effect paths look and behave", "path line route move")
end

-- Panel tab, and the Game Script.
local function addPanel(writer: Writer)
	local port = writer.port
	local prefs = writer.prefs
	local invoke = writer.invoke
	local add = writer.add
	local toggle = writer.toggle
	local choice = writer.choice
	local open = writer.open

	open(
		"Panel",
		"PanelSize",
		"Panel size",
		"Make the whole editor bigger or smaller",
		"scale zoom percent ui"
	)

	toggle(
		"Panel",
		"ShowTooltips",
		"Show tooltips",
		"Hover hints in the editor",
		nil,
		"hints help popup hover"
	)

	toggle(
		"Panel",
		"MutedInExplorer",
		"Show Solo in Explorer",
		"Rename muted emitters while Solo is on",
		"EyeOff",
		"solo mute explorer name"
	)

	open(
		"Panel",
		"NewButton",
		"New button",
		"What left and right clicks on New open",
		"menu list ring radial"
	)

	open(
		"Panel",
		"RailColumn",
		"Left column",
		"Show, hide or reorder the left buttons",
		"rail sidebar buttons order hide"
	)

	choice(
		"Panel",
		"SelectionPolicy",
		"When the selection isn't an emitter",
		"Nothing, a Part or a Model selected",
		{
			{ value = "Keep", label = "Keep" },
			{ value = "HideEmpty", label = "Hide if empty" },
			{ value = "Hide", label = "Hide" },
		},
		function()
			return if prefs.otherSelection == "Hide"
				then "Hide"
				elseif prefs.emptySelection == "Hide" then "HideEmpty"
				else "Keep"
		end,
		function(value)
			return invoke("SelectionPolicy", value)
		end,
		"selection part model hide keep editor"
	)

	add({
		id = "ResetAllSettings",
		page = "Panel",
		kind = "action",
		title = "Reset all settings",
		hint = "Put every setting back to default",
		words = "factory restore default",
		button = "Reset",

		set = function(_val, anchor)
			return if port.resetAllSettings
				then port.resetAllSettings(anchor)
				else port.reveal("Panel", "ResetAllSettings")
		end,
	})

	add({
		id = "GameScript",
		page = "Panel",
		kind = "action",
		title = "Game script",
		hint = "Plays bursts, delays, repeats and Either in the game",
		words = "runtime install replicatedstorage either burst play",
		button = "Open",

		dynamicHint = function()
			if not port.runtimePort then
				return "Plays bursts, delays, repeats and Either in the game"
			end

			local label, _btn, _details, _enabled, _removable, presentation = port.runtimePort.read()
			local state = if presentation then presentation.state else "Missing"
			if state == "Current" then
				return "Installed and up to date in this place"
			elseif state == "Missing" then
				return "Not in this place " .. Helpers.EMDASH .. " needed for bursts, delays and Either"
			end

			return if presentation and presentation.text ~= "" then presentation.text else label
		end,

		dynamicButton = function()
			if not port.runtimePort then
				return "Open"
			end

			local _label, btn, _details, enabled, _removable, presentation = port.runtimePort.read()
			local state = if presentation then presentation.state else "Missing"
			if state ~= "Current" and enabled then
				local actionText = if btn == "Confirm Replace" or btn == "Replace"
					then btn
					elseif presentation and presentation.action ~= "" then presentation.action
					else btn
				if actionText ~= "" then
					return actionText
				end
			end

			return "Open"
		end,

		set = function()
			if port.runtimePort then
				local _label, _btn, _details, enabled, _removable, presentation = port.runtimePort.read()
				local state = if presentation then presentation.state else "Missing"
				if state ~= "Current" and enabled and (not presentation or presentation.action ~= "") then
					port.runtimePort.activate()
					port.render()
					return true
				end
			end

			return port.reveal("Panel", "GameScript")
		end,
	})

	if port.runtimePort and port.runtimePort.auto and port.runtimePort.toggleAuto then
		add({
			id = "AutoGameScript",
			page = "Panel",
			kind = "flag",
			title = "Add and remove game script automatically",
			hint = "Adds the script when an effect needs it",
			icon = "GameScriptAuto",
			words = "runtime install automatic replicatedstorage either burst play",

			dynamicHint = function()
				local _on, why = port.runtimePort.auto()
				return if type(why) == "string" and why ~= ""
					then why
					else "Adds the script when an effect needs it"
			end,

			get = function()
				local on = port.runtimePort.auto()
				return on == true
			end,

			set = function()
				port.runtimePort.toggleAuto()
				port.render()
				return true
			end,
		})
	end

	add({
		id = "GameCopy",
		page = "Panel",
		kind = "action",
		title = "Copy for the game",
		hint = "A clean copy without editor-only data",
		words = "export ship clean make copy",
		button = "Make copy",

		set = function()
			return invoke("Export")
		end,
	})

	open(
		"Panel",
		"CommunityHelp",
		"Community & help",
		"Discord, docs and updates",
		"discord support docs store profile"
	)
end

-- Keyboard shortcuts.
local function addKeys(writer: Writer)
	local port = writer.port
	local prefs = writer.prefs
	local add = writer.add
	local open = writer.open

	open(
		"Keys",
		"TypingTricks",
		"Typing tricks",
		"Type +2, *2 or -x in number fields",
		"math arithmetic expression"
	)

	add({
		id = "ResetAllShortcuts",
		page = "Keys",
		kind = "action",
		title = "Reset all shortcuts",
		hint = "Put every shortcut back to default",
		words = "factory restore keyboard",
		button = "Reset",

		enabled = function()
			return port.canResetShortcuts == nil or port.canResetShortcuts()
		end,

		set = function(_val, anchor)
			return if port.resetAllShortcuts
				then port.resetAllShortcuts(anchor)
				else port.reveal("Keys", "ResetAllShortcuts")
		end,
	})

	for _, name in Names.actions do
		local label = Names.labels[name] or name
		local symbol = keySymbols[name] or name
		add({
			id = "Key." .. name,
			page = "Keys",
			kind = "key",
			keyName = name,
			title = label,
			hint = "Keyboard shortcut",
			icon = if IconImage.has(symbol, 16) then symbol else "Keys",
			words = "shortcut keyboard hotkey bind " .. name .. " " .. (keyWords[name] or ""),
			example = "Keys_" .. name,

			dynamicHint = function()
				if port.recordingAction and port.recordingAction() == name then
					return "Press a key " .. Helpers.MIDDOT .. " Esc cancels"
				end

				local defaultChord = Preferences.defaults[name] or ""
				local currentChord = prefs.shortcuts[name] or ""
				if currentChord ~= defaultChord then
					local shownDefault = if defaultChord == "" then "none" else Names.display(defaultChord)
					return "Custom shortcut " .. Helpers.MIDDOT .. " Default: " .. shownDefault
				end

				return "Keyboard shortcut"
			end,

			dynamicButton = function()
				if port.recordingAction and port.recordingAction() == name then
					return "Press key..."
				end

				local chord = prefs.shortcuts[name] or ""
				return if chord == "" then "Set" else Names.display(chord)
			end,

			set = function()
				return port.beginBinding(name)
			end,
		})
	end
end

-- Mouse gestures.
local function addMouse(writer: Writer)
	local port = writer.port
	local prefs = writer.prefs
	local add = writer.add

	add({
		id = "ResetMouse",
		page = "Mouse",
		kind = "action",
		title = "Reset all mouse settings",
		hint = "Put every mouse action back to default",
		words = "factory restore",
		button = "Reset",

		enabled = function()
			return Gestures.changed(prefs.mouse)
		end,

		set = function(_val, anchor)
			return if port.resetMouse then port.resetMouse(anchor) else port.reveal("Mouse", "ResetMouse")
		end,
	})

	for _, spec in Gestures.rows do
		local id = spec.id

		if spec.kind == "builtin" then
			add({
				id = "Mouse." .. id,
				page = "Mouse",
				kind = "open",
				title = spec.title,
				hint = "Built in " .. Helpers.MIDDOT .. " " .. spec.group,
				words = "mouse gesture " .. spec.hint .. " " .. spec.zone,
				example = "Mouse_" .. id,
				button = "Open",

				set = function()
					return port.reveal("Mouse", "Builtin" .. id, function()
						local view = port.mouseView
						local builtins = view.builtins()
						if builtins and not builtins.expanded then
							view.setBuiltinExpanded(true)
						end
					end)
				end,
			})
		else
			add({
				id = "Mouse." .. id,
				page = "Mouse",
				kind = "mouse",
				title = spec.title,
				hint = spec.group,
				words = "mouse gesture click drag wheel " .. spec.hint .. " " .. spec.zone,
				example = "Mouse_" .. id,
				button = "Change",

				dynamicHint = function()
					local value = Gestures.value(id, prefs.mouse)
					local ok, text = pcall(Gestures.label, value)
					local shown = if ok and type(text) == "string" then text else tostring(value)

					return (if spec.kind == "modifier" then "Hold " else "")
						.. shown
						.. " "
						.. Helpers.MIDDOT
						.. " "
						.. spec.group
				end,

				set = function()
					if not port.reveal("Mouse", "Gesture" .. id) then
						return false
					end

					if spec.kind == "gesture" then
						port.mouseView.beginRecording(id)
					end

					return true
				end,
			})
		end
	end
end

-- Diagnostics tab.
local function addDiagnostics(writer: Writer)
	local invoke = writer.invoke
	local add = writer.add
	local toggle = writer.toggle
	local open = writer.open

	add({
		id = "Refresh",
		page = "Diagnostics",
		kind = "action",
		title = "Re-read the selected emitter",
		hint = "Reload curve and track data",
		words = "reload refresh sync",
		button = "Re-read",

		set = function()
			return invoke("Refresh")
		end,
	})

	toggle(
		"Diagnostics",
		"LogWheelEvents",
		"Log wheel events",
		"Prints each wheel event to Output for a bug report",
		nil,
		"debug scroll output"
	)

	open(
		"Diagnostics",
		"BuildDiagnostics",
		"Build info",
		"Version and troubleshooting details",
		"version build debug"
	)
end

-- The order here is the order of the results.
function Catalog.list(port: Context.Port): { Context.Entry }
	local writer = CatalogWriter.new(port)

	addCurve(writer)
	addCurveFeedback(writer)
	addEmitter(writer)
	addTexture(writer)
	addTheme(writer)
	addPanel(writer)
	addKeys(writer)
	addMouse(writer)
	addDiagnostics(writer)

	return writer.list
end

return Catalog
