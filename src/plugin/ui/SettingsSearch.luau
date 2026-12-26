--!strict
-- Settings search (Concept 1: header loupe). Result rows call the same
-- Settings handlers as the cards in each tab, so every change keeps the
-- canonical validation, confirmation dialogs and Undo history.
local Gui = require(script.Parent.Gui)
local Icons = require(script.Parent.Icons)
local IconImage = require(script.Parent.IconImage)
local Cards = require(script.Parent.SettingsCards)
local Tooltip = require(script.Parent.Tooltip)
local Scope = require(script.Parent.Scope)
local Theme = require(script.Parent.ThemeRegistry)
local Tokens = require(script.Parent.DesignTokens)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local Names = require(script.Parent.Parent.editor.ShortcutNames)
local Gestures = require(script.Parent.Parent.editor.MouseGestures)
local Fold = require(script.Parent.Parent.editor.PresetNames)
local TextService = game:GetService("TextService")

local Search = {}

export type Context = { label: string?, page: string, icon: string?, fitAccuracy: boolean? }
export type Port = {
	frame: Frame,
	tabs: Frame,
	tabButtons: { [string]: TextButton },
	windowTitle: TextLabel,
	controls: any,
	scope: Scope.Scope,
	input: any?,
	prefs: any,
	examples: any,
	mouseView: any,
	invoke: (string, any?) -> boolean,
	chooseAccuracy: (string) -> boolean,
	accuracyMode: () -> string,
	toggleValue: (string) -> boolean,
	context: () -> Context,
	currentPage: () -> string,
	prepare: () -> boolean,
	busy: () -> boolean,
	render: () -> (),
	reveal: (string, string?, (() -> ())?) -> boolean,
	beginBinding: (string) -> boolean,
	removeBinding: ((string) -> boolean)?,
	recordingAction: (() -> string?)?,
	keySaving: (() -> boolean)?,
	resetAllSettings: ((TextButton?) -> boolean)?,
	resetAllShortcuts: ((TextButton?) -> boolean)?,
	canResetShortcuts: (() -> boolean)?,
	resetMouse: ((TextButton?) -> boolean)?,
	runtimePort: any?,
}

type Option = { value: string, label: string }
type Entry = {
	id: string,
	page: string,
	kind: string,
	title: string,
	hint: string,
	words: string?,
	icon: string?,
	keyName: string?,
	example: string?,
	options: { Option }?,
	button: string?,
	order: number,
	folded: string,
	get: (() -> any)?,
	set: ((any?, TextButton?) -> any)?,
	enabled: (() -> boolean)?,
	blocked: (() -> (string?, string?, (() -> any)?))?,
	dynamicHint: (() -> string)?,
	dynamicButton: (() -> string)?,
}
type MarkPool = {
	holder: Frame,
	plates: { Frame },
}
type Row = {
	entry: Entry,
	root: Frame,
	hit: TextButton,
	icon: Frame?,
	title: TextLabel,
	marks: MarkPool,
	hint: TextLabel,
	switch: any?,
	choiceBox: Frame?,
	choices: { [string]: TextButton },
	strokes: { [string]: UIStroke },
	button: TextButton?,
	remove: TextButton?,
	removeIcon: Frame?,
	fix: TextButton?,
	example: TextButton?,
	left: number,
}
type SectionView = {
	root: Frame,
	icon: Frame,
	label: TextLabel,
	marks: MarkPool,
	chip: Frame,
	chipText: TextLabel,
}

local MIDDOT = "\u{00B7}"
local EMDASH = "\u{2014}"
local TIMES = "\u{00D7}"

local sectionLabel: { [string]: string } = {
	Editor = "Curve",
	Emitter = "Emitter",
	Texture = "Texture",
	Theme = "Theme",
	Panel = "Panel",
	Keys = "Keys",
	Mouse = "Mouse",
	Diagnostics = "Diagnostics",
}
local sectionIcon: { [string]: string } = {
	Editor = "CurveTab",
	Emitter = "EmitterTab",
	Texture = "Texture",
	Theme = "ThemeTab",
	Panel = "Panel",
	Keys = "Keys",
	Mouse = "Mouse",
	Diagnostics = "Settings",
}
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
local contextPages = { "Editor", "Emitter", "Texture" }
local visiblePages = { "Theme", "Panel", "Keys", "Mouse", "Diagnostics" }

local function textWidth(text: string, size: number, font: Enum.Font): number
	return math.ceil(TextService:GetTextSize(text, size, font, Vector2.new(4096, 40)).X)
end

local function tokenize(query: string): { string }
	local tokens = {}
	for token in string.gmatch(Fold.key(query), "%S+") do
		if #tokens >= 8 then
			break
		end
		table.insert(tokens, token)
	end
	return tokens
end

local function makeMarkPool(parent: Instance, position: UDim2, size: UDim2, zIndex: number): MarkPool
	local holder = Gui.frame(parent, {
		Name = "TitleMarks",
		Position = position,
		Size = size,
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Interactable = false,
		ZIndex = zIndex,
	})
	return { holder = holder, plates = {} }
end

-- Positions rounded accent highlight plates behind matched substrings via
-- TextService:GetTextSize (using endWidth - pieceWidth so leading spaces keep
-- exact kerning without RichText <mark> dependencies).
local function renderMarks(pool: MarkPool, label: TextLabel, title: string, tokens: { string })
	pool.holder.Position = label.Position
	pool.holder.Size = label.Size
	local spans: { { first: number, last: number } } = {}
	if #tokens > 0 and #title > 0 then
		if not string.find(title, "[\128-\255]") then
			local lower = string.lower(title)
			local marks: { boolean } = table.create(#title, false)
			for _, token in tokens do
				if not string.find(token, "[\128-\255]") then
					local start = 1
					while true do
						local first, last = string.find(lower, token, start, true)
						if not first or not last then
							break
						end
						for i = first, last do
							marks[i] = true
						end
						start = last + 1
					end
				end
			end
			local i = 1
			while i <= #title and #spans < 5 do
				if marks[i] then
					local j = i
					while j < #title and marks[j + 1] do
						j += 1
					end
					table.insert(spans, { first = i, last = j })
					i = j + 1
				else
					i += 1
				end
			end
		else
			local byteStarts: { number } = {}
			local byteEnds: { number } = {}
			local foldedChars: { string } = {}
			for at, code in utf8.codes(title) do
				table.insert(byteStarts, at)
				table.insert(foldedChars, Fold.key(utf8.char(code)))
			end
			for i = 1, #byteStarts do
				byteEnds[i] = (byteStarts[i + 1] or (#title + 1)) - 1
			end
			local joined = table.concat(foldedChars)
			local charMarks: { boolean } = table.create(#byteStarts, false)
			for _, token in tokens do
				local start = 1
				while true do
					local f, l = string.find(joined, token, start, true)
					if not f or not l then
						break
					end
					local cursor = 1
					for idx, fc in foldedChars do
						local nextCursor = cursor + #fc - 1
						if nextCursor >= f and cursor <= l then
							charMarks[idx] = true
						end
						cursor = nextCursor + 1
					end
					start = l + 1
				end
			end
			local i = 1
			while i <= #byteStarts and #spans < 5 do
				if charMarks[i] then
					local j = i
					while j < #byteStarts and charMarks[j + 1] do
						j += 1
					end
					table.insert(spans, { first = byteStarts[i], last = byteEnds[j] })
					i = j + 1
				else
					i += 1
				end
			end
		end
	end
	local font = label.Font
	local textSize = label.TextSize
	local bounds = Vector2.new(4096, 40)
	for index, span in spans do
		local existing = pool.plates[index]
		local plate: Frame
		if existing then
			plate = existing
		else
			local created = Gui.frame(pool.holder, {
				Name = "Mark" .. index,
				AnchorPoint = Vector2.new(0, 0.5),
				BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
				BackgroundTransparency = 0.74,
				Interactable = false,
				ZIndex = pool.holder.ZIndex,
			})
			Gui.corner(created, 2)
			local stroke = Gui.stroke(created, Gui.tint("accent", Gui.colors.accent), 1)
			stroke.Transparency = 0.76
			pool.plates[index] = created
			plate = created
		end
		local upToEnd = string.sub(title, 1, span.last)
		local piece = string.sub(title, span.first, span.last)
		local endX = TextService:GetTextSize(upToEnd, textSize, font, bounds).X
		local pieceW = TextService:GetTextSize(piece, textSize, font, bounds).X
		local x0 = math.max(0, math.floor(endX - pieceW - 1))
		local w = math.max(4, math.ceil(pieceW + 2))
		plate.Position = UDim2.new(0, x0, 0.5, 0)
		plate.Size = UDim2.fromOffset(w, textSize + 3)
		plate.Visible = true
	end
	for i = #spans + 1, #pool.plates do
		pool.plates[i].Visible = false
	end
end

local function catalog(port: Port): { Entry }
	local prefs = port.prefs
	local invoke = port.invoke
	local list: { Entry } = {}
	local function add(entry: any)
		entry.order = #list + 1
		entry.folded = Fold.key(
			(sectionLabel[entry.page] or entry.page)
				.. " "
				.. entry.title
				.. " "
				.. entry.hint
				.. " "
				.. (entry.words or "")
		)
		table.insert(list, entry :: Entry)
	end
	local function toggle(
		page: string,
		id: string,
		title: string,
		hint: string,
		icon: string?,
		words: string?
	)
		add({
			id = id,
			page = page,
			kind = "toggle",
			title = title,
			hint = hint,
			icon = icon,
			words = words,
			example = id,
			get = function()
				return port.toggleValue(id)
			end,
			set = function()
				return invoke(id)
			end,
		})
	end
	local function choice(
		page: string,
		id: string,
		title: string,
		hint: string,
		options: { Option },
		get: () -> string,
		set: (string) -> any,
		words: string?
	)
		add({
			id = id,
			page = page,
			kind = "choice",
			title = title,
			hint = hint,
			options = options,
			words = words,
			example = id,
			get = get,
			set = set,
		})
	end
	local function open(page: string, id: string, title: string, hint: string, words: string?, blocked: any?)
		add({
			id = id,
			page = page,
			kind = "open",
			title = title,
			hint = hint,
			words = words,
			button = "Open",
			blocked = blocked,
			set = function()
				return port.reveal(page, id)
			end,
		})
	end

	-- Curve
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
			return string.format("Now %.2g%s %s Only for Grow the graph", prefs.growSpeed, TIMES, MIDDOT)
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
		hint = "Particle life strip " .. MIDDOT .. " Use the emitter's image",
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

	-- Emitter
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

	-- Texture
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

	-- Theme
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

	-- Panel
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
				return "Not in this place " .. EMDASH .. " needed for bursts, delays and Either"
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

	-- Keys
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
					return "Press a key " .. MIDDOT .. " Esc cancels"
				end
				local defaultChord = Preferences.defaults[name] or ""
				local currentChord = prefs.shortcuts[name] or ""
				if currentChord ~= defaultChord then
					local shownDefault = if defaultChord == "" then "none" else Names.display(defaultChord)
					return "Custom shortcut " .. MIDDOT .. " Default: " .. shownDefault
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

	-- Mouse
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
				hint = "Built in " .. MIDDOT .. " " .. spec.group,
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
						.. MIDDOT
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

	-- Diagnostics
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
	return list
end

function Search.new(port: Port)
	local frame, scope, prefs = port.frame, port.scope, port.prefs
	local entries = catalog(port)
	local active = false
	local headerHovered = false
	local escapeStamp = -1
	local pageY, pageHeight, lightPage = 96, 300, false

	-- Header: the field replaces the title, loupe and size buttons.
	local header = Gui.frame(frame, {
		Name = "SearchBox",
		Position = UDim2.fromOffset(26, 7),
		Size = UDim2.new(1, -92, 0, 26),
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		Visible = false,
		ZIndex = 98,
	})
	Gui.corner(header, 5)
	local outline = Gui.stroke(header, Gui.tint("chipStroke", Tokens.colors.chipStroke))
	local glass = Icons.mount(header, "Search", Gui.colors.accent, 14)
	glass.Position = UDim2.new(0, 15, 0.5, 0)
	local box = Gui.textbox(header, {
		Name = "Query",
		Position = UDim2.fromOffset(26, 0),
		Size = UDim2.new(1, -78, 1, 0),
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		BackgroundTransparency = 1,
		Font = Enum.Font.Gotham,
		TextSize = 12,
		TextXAlignment = Enum.TextXAlignment.Left,
		PlaceholderText = "Search all settings",
		PlaceholderColor3 = Gui.colors.dim,
		ZIndex = 99,
	})
	local function syncHeaderOutline()
		local lit = box:IsFocused() or headerHovered
		Gui.paint(
			outline,
			"Color",
			if lit
				then Gui.tint("selectedStroke", Gui.colors.accent)
				else Gui.tint("chipStroke", Tokens.colors.chipStroke)
		)
	end
	scope:track(header.MouseEnter:Connect(function()
		headerHovered = true
		syncHeaderOutline()
	end))
	scope:track(header.MouseLeave:Connect(function()
		headerHovered = false
		syncHeaderOutline()
	end))
	local count = Gui.label(header, {
		Name = "Count",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -28, 0.5, 0),
		Size = UDim2.fromOffset(40, 16),
		Text = "",
		TextSize = 10,
		Font = Enum.Font.GothamMedium,
		TextColor3 = Gui.colors.muted,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 99,
	})
	local clear = Gui.button(header, "", {
		Name = "Clear",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(18, 18),
		BackgroundTransparency = 0.25,
		ZIndex = 100,
	})
	Gui.corner(clear, 4)
	local clearIcon = Icons.mount(clear, "Close", Gui.colors.muted, 12)
	clearIcon.Position = UDim2.fromScale(0.5, 0.5)
	clear:SetAttribute("PFXCompactHint", true)
	Tooltip.attach(clear, "Clear " .. EMDASH .. " Empty the search. When it is empty, close search.", scope)

	-- Tabs stay visible but quiet; dots mark tabs that have matches.
	local overlay = Gui.frame(port.tabs, {
		Name = "SearchDim",
		Size = UDim2.fromScale(1, 1),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		BackgroundTransparency = 0.42,
		Interactable = false,
		Visible = false,
		ZIndex = 95,
	})
	local dots: { [string]: Frame } = {}
	for name in port.tabButtons do
		local dot = Gui.frame(overlay, {
			Name = "MatchDot" .. name,
			Size = UDim2.fromOffset(5, 5),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			Interactable = false,
			Visible = false,
			ZIndex = 96,
		})
		Gui.corner(dot, 3)
		dots[name] = dot
	end

	local subBar = Gui.frame(frame, {
		Name = "SearchStatus",
		BackgroundTransparency = 1,
		Visible = false,
		ZIndex = 92,
	})
	Gui.label(subBar, {
		Name = "Caption",
		Text = "Searching all sections " .. MIDDOT .. " edit live",
		Position = UDim2.fromOffset(2, 0),
		Size = UDim2.new(1, -40, 1, 0),
		TextSize = 10,
		TextColor3 = Gui.colors.dim,
		ZIndex = 93,
	})
	local escPill = Gui.label(subBar, {
		Name = "Esc",
		Text = "Esc",
		AnchorPoint = Vector2.new(1, 0.5),
		Position = UDim2.new(1, -4, 0.5, 0),
		Size = UDim2.fromOffset(28, 15),
		TextSize = 10,
		Font = Enum.Font.RobotoMono,
		TextColor3 = Gui.colors.dim,
		TextXAlignment = Enum.TextXAlignment.Center,
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		BackgroundTransparency = 0,
		ZIndex = 93,
	})
	Gui.corner(escPill, 3)
	Gui.stroke(escPill, Gui.tint("chipStroke", Tokens.colors.chipStroke))

	local results = Gui.scroller(frame, {
		Name = "Search",
		CanvasSize = UDim2.new(),
		Visible = false,
		ZIndex = 91,
	})
	results.AutomaticCanvasSize = Enum.AutomaticSize.Y
	do
		local inset = Instance.new("UIPadding")
		inset.PaddingTop, inset.PaddingBottom = UDim.new(0, 2), UDim.new(0, 2)
		inset.PaddingLeft, inset.PaddingRight = UDim.new(0, 2), UDim.new(0, 2)
		inset.Parent = results
		local flow = Instance.new("UIListLayout")
		flow.Name, flow.SortOrder, flow.Padding = "Rows", Enum.SortOrder.LayoutOrder, UDim.new(0, 5)
		flow.Parent = results
	end
	local message = Gui.frame(results, {
		Name = "SearchMessage",
		Size = UDim2.new(1, -6, 0, 46),
		BackgroundTransparency = 1,
		LayoutOrder = 0,
		ZIndex = 92,
	})
	local messageTitle = Gui.label(message, {
		Name = "Title",
		Position = UDim2.fromOffset(4, 6),
		Size = UDim2.new(1, -8, 0, 18),
		TextSize = 13,
		Font = Enum.Font.GothamMedium,
		ZIndex = 93,
	})
	local messageHint = Gui.label(message, {
		Name = "Hint",
		Position = UDim2.fromOffset(4, 25),
		Size = UDim2.new(1, -8, 0, 14),
		TextSize = 11,
		TextColor3 = Gui.colors.muted,
		ZIndex = 93,
	})
	local footnote = Gui.label(frame, {
		Name = "SearchFootnote",
		AnchorPoint = Vector2.new(0, 1),
		Position = UDim2.new(0, 12, 1, -8),
		Size = UDim2.new(1, -130, 0, 22),
		TextSize = 10,
		TextColor3 = Gui.colors.dim,
		Visible = false,
		ZIndex = 92,
	})

	local headers: { [string]: SectionView } = {}
	local function sectionHeader(page: string): SectionView
		local existing = headers[page]
		if existing then
			return existing
		end
		local root = Gui.frame(results, {
			Name = "Section" .. page,
			Size = UDim2.new(1, -6, 0, 24),
			BackgroundTransparency = 1,
			Visible = false,
			ZIndex = 92,
		})
		local kind = sectionIcon[page]
		local icon = if kind == "Mouse"
			then Icons.mount(root, kind, Gui.colors.muted, 16)
			else Icons.mount(root, kind, Gui.colors.muted, 12)
		if kind == "Mouse" then
			Icons.scale(icon, 12 / 16)
		end
		icon.Position = UDim2.fromOffset(8, 13)
		local text = sectionLabel[page]
		local labelPos = UDim2.fromOffset(20, 3)
		local labelSize = UDim2.fromOffset(textWidth(text, 12, Enum.Font.GothamMedium) + 2, 20)
		local marks = makeMarkPool(root, labelPos, labelSize, 92)
		local label = Gui.label(root, {
			Name = "Label",
			Text = text,
			Position = labelPos,
			Size = labelSize,
			TextSize = 12,
			Font = Enum.Font.GothamMedium,
			TextColor3 = Gui.colors.muted,
			ZIndex = 93,
		})
		local chip = Gui.frame(root, {
			Name = "Chip",
			AnchorPoint = Vector2.new(0, 0.5),
			Position = UDim2.new(0, 26 + textWidth(text, 12, Enum.Font.GothamMedium), 0.5, 1),
			Size = UDim2.fromOffset(60, 16),
			Visible = false,
			ZIndex = 93,
		})
		Gui.corner(chip, 4)
		local chipStroke = Gui.stroke(chip, Gui.tint("chipStroke", Tokens.colors.chipStroke))
		chipStroke.Name = "ChipStroke"
		local chipText = Gui.label(chip, {
			Name = "Text",
			Size = UDim2.fromScale(1, 1),
			TextSize = 10,
			Font = Enum.Font.GothamMedium,
			TextXAlignment = Enum.TextXAlignment.Center,
			ZIndex = 94,
		})
		local made: SectionView = {
			root = root,
			icon = icon,
			label = label,
			marks = marks,
			chip = chip,
			chipText = chipText,
		}
		headers[page] = made
		return made
	end
	local function paintSectionHeader(page: string, mode: string, text: string, tokens: { string })
		local made = sectionHeader(page)
		local light = prefs.themeMode == "Light"
		renderMarks(made.marks, made.label, sectionLabel[page], tokens)
		if mode == "current" then
			Icons.color(made.icon, Gui.colors.accent)
		elseif mode == "hidden" then
			Icons.color(made.icon, if light then Gui.colors.muted else Tokens.colors.nativeText)
		else
			Icons.color(made.icon, Gui.colors.muted)
		end
		made.chip.Visible = mode ~= "none"
		if mode == "none" then
			return
		end
		made.chipText.Text = text
		made.chip.Size = UDim2.fromOffset(textWidth(text, 10, Enum.Font.GothamMedium) + 12, 16)
		local stroke = made.chip:FindFirstChild("ChipStroke") :: UIStroke
		if mode == "current" then
			Gui.paint(made.chip, "BackgroundColor3", Gui.tint("selection", Tokens.colors.chipOkBg))
			Gui.paint(stroke, "Color", Gui.tint("selStroke", Tokens.colors.chipOkStroke))
			made.chipText.TextColor3 = if light then Gui.colors.text else Tokens.colors.chipOkText
		else
			Gui.paint(made.chip, "BackgroundColor3", Gui.tint("panel", Tokens.colors.nativeFill))
			Gui.paint(stroke, "Color", Gui.tint("chipStroke", Tokens.colors.nativeStroke))
			made.chipText.TextColor3 = if light then Gui.colors.text else Tokens.colors.nativeText
		end
	end

	local rows: { [string]: Row } = {}
	local function smallButton(parent: Instance, text: string, name: string): TextButton
		return Gui.button(parent, text, {
			Name = name,
			AnchorPoint = Vector2.new(1, 0.5),
			Position = UDim2.new(1, -10, 0, 20),
			Size = UDim2.fromOffset(math.max(52, textWidth(text, 10, Enum.Font.GothamMedium) + 20), 22),
			TextSize = 10,
			ZIndex = 95,
		})
	end
	local function onChildControl(row: Row): boolean
		if not port.input then
			return false
		end
		for _, control: GuiObject? in { row.example, row.remove, row.button, row.fix } do
			if control and control.Visible and port.input:inside(control) then
				return true
			end
		end
		return false
	end
	local function makeRow(entry: Entry): Row
		local root = Gui.frame(results, {
			Name = "Result" .. entry.id,
			Size = UDim2.new(1, -6, 0, 40),
			BackgroundColor3 = Gui.tint("cardBg", Tokens.colors.cardBg),
			Visible = false,
			ZIndex = 92,
		})
		Gui.corner(root, 6)
		local hit = Gui.button(root, "", {
			Name = "Hit",
			Size = UDim2.fromScale(1, 1),
			BackgroundTransparency = 1,
			AutoButtonColor = false,
			ZIndex = 93,
		})
		local left = 10
		local icon: Frame? = nil
		if entry.icon then
			local glyph = Icons.mount(root, entry.icon, Gui.colors.muted, 16)
			glyph.Position = UDim2.fromOffset(18, 20)
			icon = glyph
			left = 34
		end
		local titlePos = UDim2.fromOffset(left, 4)
		local titleSize = UDim2.new(1, -(left + 10), 0, 18)
		local marks = makeMarkPool(root, titlePos, titleSize, 93)
		local title = Gui.label(root, {
			Name = "Title",
			Text = entry.title,
			Position = titlePos,
			Size = titleSize,
			Font = Enum.Font.GothamMedium,
			ZIndex = 94,
		})
		Cards.masterTextSize(title, 13)
		local hint = Gui.label(root, {
			Name = "Hint",
			Position = UDim2.fromOffset(left, 22),
			Size = UDim2.new(1, -(left + 10), 0, 13),
			TextColor3 = Gui.colors.muted,
			ZIndex = 94,
		})
		Cards.masterTextSize(hint, 11)
		local row: Row = {
			entry = entry,
			root = root,
			hit = hit,
			icon = icon,
			title = title,
			marks = marks,
			hint = hint,
			choices = {},
			strokes = {},
			left = left,
		}
		if entry.kind == "toggle" or entry.kind == "flag" then
			local switch = Cards.switch(root, true)
			switch.frame.Position = UDim2.new(1, -10, 0, 20)
			row.switch = switch
		elseif entry.kind == "choice" and entry.options then
			local holder = Gui.frame(root, {
				Name = "Choices",
				Position = UDim2.fromOffset(left, 42),
				Size = UDim2.new(1, -(left + 10), 0, 24),
				BackgroundTransparency = 1,
				ZIndex = 94,
			})
			row.choiceBox = holder
			local total = #entry.options
			for index, option in entry.options do
				local button = Gui.button(holder, option.label, {
					Name = option.value,
					Position = UDim2.new((index - 1) / total, 2, 0, 0),
					Size = UDim2.new(1 / total, -4, 1, 0),
					TextSize = 11,
					ZIndex = 95,
				})
				Gui.corner(button, 5)
				local stroke = Gui.stroke(button, Gui.tint("selStroke", Tokens.colors.selStroke), 1.5)
				stroke.Enabled = false
				row.choices[option.value], row.strokes[option.value] = button, stroke
				scope:track(button.Activated:Connect(function()
					if active and entry.set then
						entry.set(option.value)
					end
				end))
			end
		elseif entry.button or entry.dynamicButton then
			local button = smallButton(root, entry.button or "Set", "Action")
			if entry.kind == "key" and entry.keyName then
				local keyName = entry.keyName
				button.Font = Enum.Font.RobotoMono
				Tooltip.attach(
					button,
					"Change shortcut " .. EMDASH .. " Click, then press the new keys.",
					scope
				)
				local remove = Gui.button(root, "", {
					Name = "Remove",
					AnchorPoint = Vector2.new(1, 0.5),
					Position = UDim2.new(1, -8, 0, 20),
					Size = UDim2.fromOffset(22, 24),
					ZIndex = 95,
				})
				Gui.corner(remove, 5)
				local removeIcon = Icons.mount(remove, "Close", Gui.colors.text, 12)
				removeIcon.Position = UDim2.fromScale(0.5, 0.5)
				remove:SetAttribute("PFXCompactHint", true)
				Tooltip.attach(
					remove,
					"Remove shortcut " .. EMDASH .. " Clear this keyboard shortcut.",
					scope
				)
				row.remove = remove
				row.removeIcon = removeIcon
				scope:track(remove.Activated:Connect(function()
					if active and remove.Active and port.removeBinding then
						port.removeBinding(keyName)
					end
				end))
			elseif entry.kind == "mouse" then
				Tooltip.attach(
					button,
					"Change " .. EMDASH .. " Go to this mouse action and set a new one.",
					scope
				)
			elseif entry.kind == "action" then
				Tooltip.attach(
					button,
					(entry.button or "Run") .. " " .. EMDASH .. " " .. entry.hint .. ".",
					scope
				)
			else
				Tooltip.attach(button, "Open " .. EMDASH .. " Go to this setting in its tab.", scope)
			end
			row.button = button
			scope:track(button.Activated:Connect(function()
				if active and button.Active and entry.set then
					entry.set(nil, button)
				end
			end))
		end
		local fix = smallButton(root, "Turn on", "Fix")
		fix.Visible = false
		Tooltip.attach(fix, "Fix " .. EMDASH .. " Turn on what this setting needs first.", scope)
		row.fix = fix
		scope:track(fix.Activated:Connect(function()
			if not active or not entry.blocked then
				return
			end
			local _, _, repair = entry.blocked()
			if repair then
				repair()
			end
		end))
		if entry.example and port.examples.available(entry.example) then
			local example = Gui.button(root, "", {
				Name = "Example",
				AnchorPoint = Vector2.new(1, 0.5),
				Size = UDim2.fromOffset(28, 28),
				BackgroundTransparency = 1,
				ZIndex = 99,
			})
			local picture = Icons.mount(example, "Example", Gui.colors.muted, 20)
			Icons.scale(picture, 18 / 20)
			picture.AnchorPoint, picture.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
			example:SetAttribute("HintOnly", true)
			Tooltip.attach(example, "Example " .. EMDASH .. " See how this setting works.", scope)
			row.example = example
			local exampleId = entry.example
			scope:track(example.Activated:Connect(function()
				if active then
					port.examples.open(exampleId, example)
				end
			end))
		end
		scope:track(hit.Activated:Connect(function()
			if not active or onChildControl(row) or not entry.set then
				return
			end
			if entry.blocked and (entry.blocked()) ~= nil then
				return
			end
			-- Choice rows and one-off actions need their own button; other rows
			-- act on a click anywhere in the row.
			if entry.kind ~= "choice" and entry.kind ~= "action" then
				entry.set(nil, row.button)
			end
		end))
		rows[entry.id] = row
		return row
	end

	local function paintRow(row: Row, tokens: { string })
		local entry = row.entry
		local note, fixLabel, repair = nil, nil, nil
		if entry.blocked then
			note, fixLabel, repair = entry.blocked()
		end
		row.title.Text = entry.title
		row.hint.Text = note or (if entry.dynamicHint then entry.dynamicHint() else entry.hint)
		local recordingThis = entry.keyName ~= nil
			and port.recordingAction ~= nil
			and port.recordingAction() == entry.keyName
		row.hint.TextColor3 = if note
			then Tokens.colors.statusText
			elseif recordingThis then Gui.colors.accent
			else Gui.colors.muted
		local right = 10
		local showFix = note ~= nil and repair ~= nil and fixLabel ~= nil
		local fix = row.fix :: TextButton
		fix.Visible = showFix
		if showFix then
			fix.Text = fixLabel :: string
			fix.Size = UDim2.fromOffset(
				math.max(52, textWidth(fixLabel :: string, 10, Enum.Font.GothamMedium) + 20),
				22
			)
			right = fix.Size.X.Offset + 18
		end
		if row.switch then
			row.switch.frame.Visible = note == nil
			if note == nil then
				row.switch.render(entry.get ~= nil and entry.get() == true)
				right = 44
			end
		end
		if row.remove and entry.keyName then
			local saving = port.keySaving ~= nil and port.keySaving()
			local hasChord = (prefs.shortcuts[entry.keyName] or "") ~= ""
			row.remove.Visible = note == nil
			row.remove.Active = not saving and hasChord
			if row.removeIcon then
				Icons.color(row.removeIcon, if row.remove.Active then Gui.colors.text else Gui.colors.dim)
			end
		end
		if row.button then
			local button = row.button
			button.Visible = note == nil
			local allowed = entry.enabled == nil or entry.enabled()
			if entry.keyName and port.keySaving and port.keySaving() then
				allowed = false
			end
			button.Active = allowed
			button.TextTransparency = if allowed then 0 else 0.45
			if entry.kind == "key" then
				Gui.paint(
					button,
					"BackgroundColor3",
					if recordingThis
						then Gui.tint("selection", Tokens.colors.selFill)
						else Gui.tint("buttonFill", Gui.colors.button)
				)
			end
			if entry.dynamicButton then
				button.Text = entry.dynamicButton()
				local measureFont = if entry.kind == "key"
					then Enum.Font.RobotoMono
					else Enum.Font.GothamMedium
				button.Size = UDim2.fromOffset(
					math.clamp(textWidth(button.Text, 10, measureFont) + 18, 52, 140),
					if entry.kind == "key" then 24 else 22
				)
			end
			if note == nil then
				local buttonRight = if row.remove then 36 else 10
				button.Position = UDim2.new(1, -buttonRight, 0, 20)
				right = buttonRight + button.Size.X.Offset + 8
			end
		end
		local height = 40
		if row.choiceBox then
			local shown = note == nil
			row.choiceBox.Visible = shown
			if shown then
				height = 72
				local current = if entry.get then tostring(entry.get()) else ""
				for value, button in row.choices do
					local selected = value == current
					row.strokes[value].Enabled = selected
					Gui.paint(
						button,
						"BackgroundColor3",
						if selected
							then Gui.tint("selection", Tokens.colors.selFill)
							else Gui.tint("panel", Gui.colors.panel)
					)
					button.TextColor3 = if selected then Gui.colors.text else Gui.colors.muted
				end
			end
		end
		if row.example then
			row.example.Position = UDim2.new(1, -(right - 2), 0, 20)
			right += 28
		end
		row.title.Size = UDim2.new(1, -(row.left + right), 0, 18)
		row.hint.Size = UDim2.new(1, -(row.left + right), 0, 13)
		row.root.Size = UDim2.new(1, -6, 0, height)
		renderMarks(row.marks, row.title, entry.title, tokens)
	end

	local lastCounts: { [string]: number } = {}
	local function placeDots(counts: { [string]: number })
		local descriptor = port.context()
		for name, dot in dots do
			local button: TextButton? = port.tabButtons[name]
			local key = if name == "Editor" then descriptor.page else name
			if not active or not button or not button.Visible or (counts[key] or 0) == 0 then
				dot.Visible = false
				continue
			end
			dot.Visible = true
			dot.Position = button.Position + UDim2.fromOffset(button.Size.X.Offset - 10, 5)
		end
	end

	local function refresh()
		if not active then
			return
		end
		local tokens = tokenize(box.Text)
		local descriptor = port.context()
		local current = port.currentPage()
		local groups = { current }
		local hidden: { [string]: boolean } = {}
		for _, name in contextPages do
			if name ~= descriptor.page then
				hidden[name] = true
				if name ~= current then
					table.insert(groups, name)
				end
			end
		end
		for _, name in { descriptor.page, table.unpack(visiblePages) } do
			if not table.find(groups, name) and not hidden[name] then
				table.insert(groups, name)
			end
		end
		local rank: { [string]: number } = {}
		for index, name in groups do
			rank[name] = index
		end
		local counts: { [string]: number } = {}
		local total = 0
		local matched: { [Entry]: boolean } = {}
		if #tokens > 0 then
			for _, entry in entries do
				local haystack = entry.folded
				if entry.keyName then
					local chord = prefs.shortcuts[entry.keyName] or ""
					if chord ~= "" then
						haystack ..= " " .. Fold.key(chord .. " " .. Names.display(chord))
					end
				end
				if entry.dynamicHint or entry.dynamicButton then
					haystack ..= " " .. Fold.key(
						(if entry.dynamicHint then entry.dynamicHint() else "")
							.. " "
							.. (if entry.dynamicButton then entry.dynamicButton() else "")
					)
				end
				local recordingEntry = entry.keyName ~= nil
					and port.recordingAction ~= nil
					and port.recordingAction() == entry.keyName
				local ok = rank[entry.page] ~= nil
				if not recordingEntry then
					for _, token in tokens do
						if not ok then
							break
						end
						ok = string.find(haystack, token, 1, true) ~= nil
					end
				end
				if ok then
					matched[entry] = true
					counts[entry.page] = (counts[entry.page] or 0) + 1
					total += 1
				end
			end
		end
		for _, entry in entries do
			local row = rows[entry.id]
			if matched[entry] then
				row = row or makeRow(entry)
				local titleHit = false
				local foldedTitle = Fold.key(entry.title)
				for _, token in tokens do
					if string.find(foldedTitle, token, 1, true) then
						titleHit = true
						break
					end
				end
				row.root.LayoutOrder = rank[entry.page] * 10000 + (if titleHit then 0 else 5000) + entry.order
				paintRow(row, tokens)
				row.root.Visible = true
			elseif row then
				row.root.Visible = false
			end
		end
		local hiddenNames = {}
		for _, made in headers do
			made.root.Visible = false
		end
		for index, page in groups do
			if (counts[page] or 0) == 0 then
				continue
			end
			local made = sectionHeader(page)
			made.root.LayoutOrder = index * 10000 - 1
			made.root.Size = UDim2.new(1, -6, 0, if index == 1 then 24 else 30)
			if page == current then
				paintSectionHeader(page, "current", "Current tab", tokens)
			elseif hidden[page] then
				paintSectionHeader(page, "hidden", "Hidden in " .. (descriptor.label or "this view"), tokens)
				table.insert(hiddenNames, sectionLabel[page])
			else
				paintSectionHeader(page, "none", "", tokens)
			end
			made.root.Visible = true
		end
		message.Visible = total == 0
		if #tokens == 0 then
			messageTitle.Text = "Type to search every setting"
			messageHint.Text = "Try size, theme, emitter or shortcut."
		else
			messageTitle.Text = "No matching settings"
			messageHint.Text = "Try another word, like size, theme or key."
		end
		count.Text = if #tokens == 0 then "" else tostring(total)
		footnote.Text = if #hiddenNames > 0
			then "Includes " .. table.concat(hiddenNames, " & ") .. " settings"
			else ""
		footnote.Visible = active and footnote.Text ~= ""
		lastCounts = counts
		placeDots(counts)
	end

	local function place(y: number, height: number, light: boolean)
		pageY, pageHeight, lightPage = y, height, light
		subBar.Position = UDim2.fromOffset(10, y)
		subBar.Size = UDim2.new(1, -20, 0, 18)
		results.Position = UDim2.fromOffset(8, y + 22)
		results.Size = UDim2.new(1, -16, 0, math.max(0, height - 22))
		Gui.paint(results, "BackgroundColor3", Gui.tint("background", Gui.colors.background))
		results.BackgroundTransparency = if light then 0 else 1
		placeDots(lastCounts)
	end

	local function selectAll()
		box:CaptureFocus()
		task.defer(function()
			if active and box:IsFocused() then
				box.CursorPosition = #box.Text + 1
				box.SelectionStart = 1
			end
		end)
	end
	local function setVisible(on: boolean)
		header.Visible, subBar.Visible, results.Visible, overlay.Visible = on, on, on, on
		port.windowTitle.Visible = not on
		port.controls.setSearching(on)
		if not on then
			footnote.Visible = false
			for _, dot in dots do
				dot.Visible = false
			end
		end
	end
	local function activate(): boolean
		if active then
			selectAll()
			return true
		end
		if not frame.Visible or port.busy() or not port.prepare() then
			return false
		end
		active = true
		box.Text = ""
		results.CanvasPosition = Vector2.zero
		setVisible(true)
		port.render()
		box:CaptureFocus()
		return true
	end
	-- Hides search without changing the page; the previous tab and its scroll
	-- position were never touched, so they come back exactly as they were.
	local function deactivate(): boolean
		if not active then
			return false
		end
		active = false
		if box:IsFocused() then
			box:ReleaseFocus(false)
		end
		box.Text = ""
		setVisible(false)
		return true
	end
	local function close(): boolean
		if not deactivate() then
			return false
		end
		port.render()
		return true
	end

	scope:track(box:GetPropertyChangedSignal("Text"):Connect(function()
		if #box.Text > 80 then
			box.Text = string.sub(box.Text, 1, 80)
			return
		end
		refresh()
	end))
	scope:track(box.Focused:Connect(syncHeaderOutline))
	scope:track(box.FocusLost:Connect(function(_enter, cause: InputObject?)
		syncHeaderOutline()
		if active and not port.busy() and cause and cause.KeyCode == Enum.KeyCode.Escape then
			-- Studio may release focus before the router sees Escape; one press
			-- closes search only, never Settings as well.
			escapeStamp = os.clock()
			close()
		end
	end))
	scope:track(clear.Activated:Connect(function()
		if not active then
			return
		end
		if box.Text ~= "" then
			box.Text = ""
			box:CaptureFocus()
		else
			close()
		end
	end))
	local toggleButton: TextButton = port.controls.search
	Tooltip.attach(
		toggleButton,
		"Search settings (Ctrl+F) "
			.. EMDASH
			.. " Find any setting in Curve, Emitter, Texture, Theme, Panel, Keys and Mouse.",
		scope
	)
	scope:track(toggleButton.Activated:Connect(function()
		activate()
	end))
	local observed = Theme.observe(frame, function()
		if active then
			task.defer(refresh)
		end
	end)
	if observed then
		scope:track(observed)
	end

	local function key(name: string, control: boolean): boolean
		if not frame.Visible then
			return false
		end
		if name == "F" and control then
			if port.busy() then
				return false
			end
			return activate()
		end
		if name == "Escape" then
			if os.clock() - escapeStamp < 0.3 then
				return true
			end
			if active and not port.busy() and box:IsFocused() then
				return close()
			end
		end
		return false
	end

	return {
		box = box,
		header = header,
		results = results,
		overlay = overlay,
		dots = dots,
		rows = rows,
		entries = entries,
		count = count,
		clear = clear,
		footnote = footnote,
		active = function()
			return active
		end,
		activate = activate,
		deactivate = deactivate,
		close = close,
		key = key,
		place = place,
		render = refresh,
		pageY = function()
			return pageY, pageHeight, lightPage
		end,
		prefs = prefs,
	}
end

return Search
