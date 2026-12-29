--!strict
local PopupSizes = require(script.Parent.PopupSizes)
local ColorRampLayout = require(script.Parent.ColorRampLayout)
local PanelSizes = require(script.Parent.PanelSizes)
local LightPalette = require(script.Parent.Parent.ui.LightPalette)
local AccentPalette = require(script.Parent.Parent.ui.AccentPalette)
local MouseGestures = require(script.Parent.MouseGestures)
local RailLayout = require(script.Parent.RailLayout)
local PathLines = require(script.Parent.PathLines)
local Types = require(script.Parent.Parent.Shared.Types)

local Preferences = {}
Preferences.version = 20
Preferences.snapStepDefault = 0.05
Preferences.defaultPropertyOrder = table.freeze({ "Size", "Transparency", "Squash", "Color" })

function Preferences.propertyOrder(raw: any): { string }
	local fallback = Preferences.defaultPropertyOrder
	if type(raw) ~= "table" or #raw ~= #fallback then
		return table.clone(fallback)
	end

	local order = {}

	for index = 1, #fallback do
		local name = raw[index]
		if not table.find(fallback, name) or table.find(order, name) then
			return table.clone(fallback)
		end

		table.insert(order, name)
	end

	return order
end

function Preferences.inspectorSize(height: number): number
	return if height < 96 then 72 elseif height < 120 then 108 else 144
end

local NewEffects = require(script.Parent.NewEffectDefaults)
local Names = require(script.Parent.ShortcutNames)
local Layout = require(script.Parent.PresetLayout)

export type Settings = {
	behaviorVersion: number,
	snap: boolean,
	snapStep: number,
	pathLines: number,
	pathThickness: number,
	pathColor: string,
	pathsWidth: number,
	pathsHeight: number,
	pathsX: number,
	pathsY: number,
	pathCustom: string?,
	snapHeldGlow: boolean,
	autoFit: boolean,
	autoShrink: boolean,
	dragValues: boolean,
	modeFeedback: boolean,
	spawnPreview: boolean,
	mouse: { [string]: string },
	mouseFormat: number,
	autoGameScript: boolean,
	railWidth: number,
	railOrder: { string },
	railTopCount: number,
	propertyOrder: { string },
	railHidden: { string },
	preserveModifier: string,
	autoHide: boolean,
	compactEmpty: boolean,
	inspectorHeight: number,
	panelOpen: boolean,
	lastOpenedBuild: string,
	keyShapeBar: boolean,
	showTooltips: boolean,
	newLeftMenu: string,
	newRightMenu: string,
	lifeStrip: boolean,
	lifeStripTexture: boolean,
	textureCopyLabel: boolean,
	flipbookSync: boolean,
	bumpAtLimits: boolean,
	edgeBehavior: string,
	refitOnRelease: boolean,
	growSpeed: number,
	emitterView: string,
	emitterLayout: string,
	emitterTimeline: boolean,
	newEffectTexture: string,
	themeTint: NewEffects.Tint,
	emitterViewSwitch: boolean,
	emptySelection: string,
	otherSelection: string,
	emitterViewHintSeen: boolean,
	effectTimer: boolean,
	showMutedInExplorer: boolean,
	savedColors: { string },
	colorPresetOrder: { string },
	hiddenColorPresets: { string },
	colorPresetPlacement: { [string]: string }?,
	removedColorPresets: { string }?,
	colorCategoryOrder: { string }?,
	colorCategoryNames: { [string]: string }?,
	curveLibrary: string?,
	quickMenu: any,
	inGameWidth: number,
	inGameHeight: number,
	inGameX: number,
	inGameY: number,
	settingsWidth: number,
	colorPickerWidth: number,
	colorPickerHeight: number,
	colorPickerX: number,
	colorPickerY: number,
	exampleWidth: number,
	exampleHeight: number,
	confirmWidth: number,
	popupScale: number,
	settingsScale: number,
	colorRamp: ColorRampLayout.Saved?,
	panelScale: number,
	themeMode: string,
	accent: string,
	accentCustom: NewEffects.Tint,
	lightBrightness: LightPalette.Step,
	confirmHeight: number,
	settingsHeight: number,
	settingsX: number,
	settingsY: number,
	fitModes: { [string]: string },
	creationMode: string,
	crossing: boolean,
	keepInRange: boolean,
	newKeyShape: Types.NewKeyShape,
	newKeyTangents: boolean,
	style: string,
	envelopeFill: string,
	gridStyle: string,
	tolerance: number,
	tolerances: { [string]: number },
	shortcuts: { [string]: string },
}

Preferences.defaults = {
	OpenQuickMenu = "Q",
	FitAll = "S",
	FitSelection = "LeftShift+S",
	Auto = "LeftShift+Q",
	Break = "LeftShift+W",
	Linear = "LeftShift+E",
	Constant = "LeftShift+R",
	Weighted = "LeftShift+F",
	Normalize = "LeftShift+N",
	SoloGlobal = "Control+Alt+S",
	RestoreEmitters = "Control+Alt+LeftShift+S",
	EmitSelection = "Slash",
	TogglePaths = "P",
}

-- Grow speed multiplies how fast Grow the graph adds range past the edge.
function Preferences.readGrowSpeed(value: any): number?
	if type(value) ~= "number" or not (value > 0 and value < math.huge) then
		return nil
	end

	return math.clamp(value, 0.01, 1)
end

local function baseTolerance(id: string): number
	return if string.find(id, "Transparency", 1, true)
		then 0.001
		else if string.find(id, "Color", 1, true) then 0.005 else 0.01
end

-- What a person gets who has never changed anything.
local function defaultSettings(tolerance: number): Settings
	return {
		behaviorVersion = Preferences.version,
		snap = false,
		snapStep = Preferences.snapStepDefault,
		pathLines = PathLines.auto,
		pathThickness = 2,
		pathColor = "Theme",
		pathsWidth = 0,
		pathsHeight = 0,
		pathsX = -1,
		pathsY = -1,
		snapHeldGlow = true,
		autoFit = true,
		autoShrink = true,
		dragValues = false,
		modeFeedback = true,
		spawnPreview = true,
		mouse = MouseGestures.load(nil, nil, 3),
		mouseFormat = MouseGestures.settingsVersion,
		autoGameScript = true,
		railWidth = RailLayout.maximum,
		railOrder = table.clone(RailLayout.defaultOrder),
		railTopCount = RailLayout.defaultTop,
		propertyOrder = Preferences.propertyOrder(nil),
		railHidden = {},
		preserveModifier = MouseGestures.legacy(MouseGestures.defaults.preserve),
		autoHide = false,
		compactEmpty = false,
		inspectorHeight = 108,
		panelOpen = true,
		lastOpenedBuild = "",
		keyShapeBar = true,
		showTooltips = true,
		newLeftMenu = "List",
		newRightMenu = "Ring",
		lifeStrip = true,
		lifeStripTexture = true,
		textureCopyLabel = false,
		flipbookSync = true,
		bumpAtLimits = true,
		edgeBehavior = "Grow",
		refitOnRelease = true,
		growSpeed = 0.1,
		emitterView = "Timeline",
		emitterLayout = "Cards",
		emitterTimeline = true,
		newEffectTexture = NewEffects.texture,
		themeTint = NewEffects.tint(nil),
		emitterViewSwitch = false,
		emptySelection = "Full",
		otherSelection = "Keep",
		emitterViewHintSeen = false,
		effectTimer = true,
		showMutedInExplorer = false,
		savedColors = { "", "", "", "", "" },
		colorPresetOrder = {},
		hiddenColorPresets = {},
		colorPresetPlacement = {},
		removedColorPresets = {},
		colorCategoryOrder = table.clone(Layout.tabs),
		colorCategoryNames = {},
		curveLibrary = "",
		quickMenu = { version = 2, items = {} },
		inGameWidth = 0,
		inGameHeight = 0,
		inGameX = -1,
		inGameY = -1,
		settingsWidth = 0,
		colorPickerWidth = 0,
		colorPickerHeight = 0,
		colorPickerX = -1,
		colorPickerY = -1,
		exampleWidth = 0,
		exampleHeight = 0,
		confirmWidth = 360,
		popupScale = 100,
		settingsScale = PopupSizes.settingsDefault,
		panelScale = PanelSizes.default,
		themeMode = "Dark",
		accent = "Mint",
		accentCustom = AccentPalette.custom(nil),
		lightBrightness = "Soft",
		confirmHeight = 180,
		settingsHeight = 0,
		settingsX = -1,
		settingsY = -1,
		fitModes = {},
		creationMode = "Full",
		crossing = true,
		keepInRange = true,
		newKeyShape = "Broken",
		newKeyTangents = false,
		style = "A",
		envelopeFill = "Default",
		gridStyle = "Original",
		tolerance = tolerance,
		tolerances = {},
		shortcuts = table.clone(Preferences.defaults),
	}
end

-- Data that other modules check: this one only carries it.
local function readLibraries(settings: Settings, raw: any)
	settings.lastOpenedBuild = if type(raw.lastOpenedBuild) == "string" then raw.lastOpenedBuild else ""

	if raw.quickMenu ~= nil then
		-- Its guarded store owns validation and all unknown/future fields.
		settings.quickMenu = raw.quickMenu
	end

	-- Preserve an opaque future payload verbatim. A malformed non-string remains
	-- absent from this model so unrelated saves cannot overwrite its raw value.
	if raw.curveLibrary ~= nil then
		settings.curveLibrary = if type(raw.curveLibrary) == "string" then raw.curveLibrary else nil
	end

	settings.newEffectTexture = NewEffects.normalizeTexture(raw.newEffectTexture)
end

-- The lines that show where particles fly.
local function readPaths(settings: Settings, raw: any, behaviorVersion: number)
	if raw.newKeyShape == "Smooth" then
		settings.newKeyShape = "Smooth"
	end

	if behaviorVersion < 20 then
		settings.pathLines = PathLines.fromLegacy(raw.pathLines) or PathLines.auto
	elseif PathLines.valid(raw.pathLines) then
		settings.pathLines = raw.pathLines
	end

	if
		type(raw.pathThickness) == "number"
		and raw.pathThickness >= 1
		and raw.pathThickness <= 4
		and raw.pathThickness % 1 == 0
	then
		settings.pathThickness = raw.pathThickness
	end

	if type(raw.pathCustom) == "string" and string.match(raw.pathCustom, "^#%x%x%x%x%x%x$") then
		settings.pathCustom = string.upper(raw.pathCustom)
	end

	if
		raw.pathColor == "Axes"
		or raw.pathColor == "Particle"
		or (raw.pathColor == "Custom" and settings.pathCustom)
	then
		settings.pathColor = raw.pathColor
	end
end

-- Colors, sizes and layouts.
local function readAppearance(settings: Settings, raw: any)
	settings.lightBrightness = if LightPalette.validStep(raw.lightBrightness)
		then LightPalette.normalizeStep(raw.lightBrightness)
		else LightPalette.fromLevel(raw.lightLevel)
	settings.accent = AccentPalette.normalize(raw.accent)
	settings.accentCustom = AccentPalette.custom(raw.accentCustom)
	settings.themeTint = NewEffects.tint(raw.themeTint)
	settings.colorRamp = ColorRampLayout.read(raw.colorRamp)
	settings.popupScale = PopupSizes.normalize(raw.popupScale)
	settings.settingsScale = PopupSizes.normalize(
		raw.settingsScale
			or (if settings.popupScale ~= 100 then settings.popupScale else PopupSizes.settingsDefault)
	)

	settings.themeMode = if raw.themeMode == "Studio" or raw.themeMode == "Light"
		then raw.themeMode
		else "Dark"
	settings.emitterLayout = if raw.emitterLayout == "Stack" then "Stack" else "Cards"
	settings.emitterTimeline = if type(raw.emitterTimeline) == "boolean"
		then raw.emitterTimeline
		else raw.emitterView ~= "Classic"

	settings.emptySelection = if (raw.emptySelection ~= nil and raw.emptySelection ~= "Full")
			or (raw.emptySelection == nil and raw.compactEmpty == true)
		then "Hide"
		else "Full"

	settings.otherSelection = if (raw.otherSelection ~= nil and raw.otherSelection ~= "Keep")
			or (raw.otherSelection == nil and raw.autoHide == true)
		then "Hide"
		else "Keep"
end

-- Where windows stand, how large they are, and the order of colors.
local function readPlaces(settings: Settings, raw: any)
	for _, field in
		{ "settingsX", "settingsY", "inGameX", "inGameY", "colorPickerX", "colorPickerY", "pathsX", "pathsY" }
	do
		local n = raw[field]
		if type(n) == "number" and n == n and n < math.huge and n >= -1 then
			(settings :: any)[field] = n
		end
	end

	settings.colorPresetOrder = Layout.ids(raw.colorPresetOrder)
	settings.hiddenColorPresets = Layout.ids(raw.hiddenColorPresets)

	-- Invalid extension fields remain absent, so generic preference saves do
	-- not acquire ownership of an unreadable payload by filling defaults.
	settings.colorPresetPlacement =
		Layout.placement(raw.colorPresetPlacement, raw[Layout.placementEncodingField])
	settings.removedColorPresets = Layout.checked(raw.removedColorPresets)
	settings.colorCategoryOrder = Layout.categories(raw.colorCategoryOrder)
	settings.colorCategoryNames = Layout.names(raw.colorCategoryNames, raw[Layout.namesEncodingField])

	for _, field in
		{
			"exampleWidth",
			"exampleHeight",
			"settingsWidth",
			"settingsHeight",
			"pathsWidth",
			"pathsHeight",
			"colorPickerWidth",
			"colorPickerHeight",
			"confirmWidth",
			"confirmHeight",
			"inGameWidth",
			"inGameHeight",
		}
	do
		local n = raw[field]
		if type(n) == "number" and n == n and n > 0 and n < math.huge then
			(settings :: any)[field] = math.clamp(n, 1, 4096)
		end
	end

	if type(raw.inspectorHeight) == "number" and raw.inspectorHeight == raw.inspectorHeight then
		settings.inspectorHeight = math.clamp(raw.inspectorHeight, 72, 144)
	end
end

-- What the New button makes and opens.
local function readMenus(settings: Settings, raw: any)
	if
		raw.creationMode == "PartEmitter"
		or raw.creationMode == "AttachmentEmitter"
		or raw.creationMode == "Emitter"
	then
		settings.creationMode = raw.creationMode
	end

	if raw.newLeftMenu == "List" or raw.newLeftMenu == "Ring" then
		settings.newLeftMenu = raw.newLeftMenu
	end

	if raw.newRightMenu == "List" or raw.newRightMenu == "Ring" or raw.newRightMenu == "Off" then
		settings.newRightMenu = raw.newRightMenu
	end
end

-- Everything that is only on or off, and the edge of the graph that depends on it.
local function readSwitches(settings: Settings, raw: any, behaviorVersion: number)
	for _, key in
		{
			"snap",
			"autoFit",
			"autoShrink",
			"dragValues",
			"modeFeedback",
			"spawnPreview",
			"autoHide",
			"crossing",
			"keepInRange",
			"newKeyTangents",
			"compactEmpty",
			"panelOpen",
			"keyShapeBar",
			"showTooltips",
			"lifeStrip",
			"lifeStripTexture",
			"textureCopyLabel",
			"flipbookSync",
			"emitterViewSwitch",
			"bumpAtLimits",
			"emitterViewHintSeen",
			"effectTimer",
			"refitOnRelease",
			"snapHeldGlow",
		}
	do
		if type(raw[key]) == "boolean" and (key ~= "crossing" or behaviorVersion >= 3) then
			(settings :: any)[key] = raw[key]
		end
	end

	-- The old boolean enabled child badges. It is not consent to rename real
	-- objects: names become opt-in only after the version17 confirmation.
	settings.showMutedInExplorer = behaviorVersion >= 17 and raw.showMutedInExplorer == true
	settings.edgeBehavior = if raw.edgeBehavior == "Grow"
			or raw.edgeBehavior == "Free"
			or raw.edgeBehavior == "Stop"
		then raw.edgeBehavior
		else if settings.autoShrink then "Grow" else "Free"
	settings.autoShrink = settings.edgeBehavior == "Grow"
	settings.growSpeed = Preferences.readGrowSpeed(raw.growSpeed) or settings.growSpeed
	settings.emitterView = if settings.emitterTimeline then "Timeline" else "Classic"
end

-- The five color slots.
local function readSavedColors(settings: Settings, raw: any)
	if type(raw.savedColors) == "table" then
		for index = 1, 5 do
			local color = raw.savedColors[index]
			if type(color) == "string" then
				local hex = string.gsub(color, "^#", "")
				if string.match(hex, "^%x%x%x%x%x%x$") then
					settings.savedColors[index] = "#" .. string.upper(hex)
				end
			end
		end
	end
end

-- The panel, its rail and the mouse.
local function readPanel(settings: Settings, raw: any)
	settings.panelScale = PanelSizes.normalize(raw.panelScale)
	settings.railWidth = RailLayout.width(raw.railWidth)
	local rail = RailLayout.project(raw.railOrder, raw.railHidden)
	settings.railOrder, settings.railHidden = rail.order, rail.hidden
	settings.railTopCount = RailLayout.topCount(raw.railTopCount)
	settings.propertyOrder = Preferences.propertyOrder(raw.propertyOrder)
	settings.autoGameScript = raw.autoGameScript ~= false
	settings.mouse = MouseGestures.load(raw.mouse, raw.preserveModifier, raw.mouseFormat)
	settings.preserveModifier = MouseGestures.legacy(settings.mouse.preserve)
end

-- The grid and how closely Roblox keys must follow each curve.
local function readGraph(settings: Settings, raw: any, behaviorVersion: number)
	if raw.gridStyle == "Open" or raw.gridStyle == "Rulers" then
		settings.gridStyle = raw.gridStyle
	end

	if raw.envelopeFill == "Filled" or raw.envelopeFill == "Outline" then
		settings.envelopeFill = raw.envelopeFill
	end

	if type(raw.snapStep) == "number" and raw.snapStep == raw.snapStep then
		local precision = if behaviorVersion >= 11 then 1000 else 100
		settings.snapStep = math.clamp(math.round(raw.snapStep * precision) / precision, 0.01, 0.2)
	end

	if type(raw.tolerances) == "table" then
		for id, value in raw.tolerances do
			if
				type(id) == "string"
				and type(value) == "number"
				and value == value
				and value >= 0.00001
				and value <= 10
			then
				local base = baseTolerance(id)
				settings.tolerances[id] = math.clamp(value, base / 10, base * 10)
				settings.fitModes[id] = "Custom"
			end
		end
	end

	if type(raw.fitModes) == "table" then
		for id, mode in raw.fitModes do
			if
				type(id) == "string"
				and (mode == "Normal" or mode == "Loose" or mode == "Precise" or mode == "Custom")
			then
				settings.fitModes[id] = mode
			end
		end
	end
end

-- Keys chosen by the user. Defaults of older versions are not a choice.
local function readShortcuts(settings: Settings, raw: any, behaviorVersion: number)
	local custom: { [string]: boolean } = {}

	if type(raw.shortcuts) == "table" then
		local oldDefaults: { [string]: string } = {
			FitAll = "S",
			FitSelection = "F",
			Auto = "LeftShift+One",
			Break = "LeftShift+Three",
			Linear = "LeftShift+Four",
			Constant = "LeftShift+Five",
			Weighted = "LeftShift+W",
			Normalize = "LeftShift+N",
		}

		if behaviorVersion >= 4 then
			oldDefaults = table.clone(Preferences.defaults)
			oldDefaults.Auto, oldDefaults.Break = "LeftShift+One", "LeftShift+Two"
			oldDefaults.Linear, oldDefaults.Constant = "LeftShift+Three", "LeftShift+Four"

			if behaviorVersion < 5 then
				oldDefaults.FitAll, oldDefaults.FitSelection = "LeftShift+S", "S"
			end
		end

		if behaviorVersion == 6 then
			oldDefaults.Auto, oldDefaults.Break, oldDefaults.Linear, oldDefaults.Constant = "A", "B", "L", "C"
		end

		for _, action in Names.list(raw.shortcuts) do
			local migrateTangents = action == "Weighted"
				and behaviorVersion < 10
				and raw.shortcuts[action] == "LeftShift+W"
			if
				type(raw.shortcuts[action]) == "string"
				and not migrateTangents
				and (
					behaviorVersion >= 7
					or (behaviorVersion >= 1 and raw.shortcuts[action] ~= oldDefaults[action])
				)
			then
				settings.shortcuts[action] = raw.shortcuts[action]
				custom[action] = raw.shortcuts[action] ~= Preferences.defaults[action]
			end
		end
	end

	-- Explicit user bindings win over defaults introduced by migration. Resolve
	-- collisions in a stable action order; never let table iteration choose.
	local used: { [string]: boolean } = {}

	for _, explicit in { true, false } do
		for _, action in Names.list(settings.shortcuts) do
			if (custom[action] == true) ~= explicit then
				continue
			end

			local chord = settings.shortcuts[action]
			if chord ~= "" and used[chord] then
				settings.shortcuts[action] = ""
			elseif chord ~= "" then
				used[chord] = true
			end
		end
	end
end

function Preferences.load(raw: any, tolerance: number, propertyId: string?, _initialStyle: string?): Settings
	local settings = defaultSettings(tolerance)

	if type(raw) ~= "table" then
		return settings
	end

	local behaviorVersion = if type(raw.behaviorVersion) == "number" then raw.behaviorVersion else 0

	readLibraries(settings, raw)
	readPaths(settings, raw, behaviorVersion)
	readAppearance(settings, raw)
	readPlaces(settings, raw)
	readMenus(settings, raw)
	readSwitches(settings, raw, behaviorVersion)
	readSavedColors(settings, raw)
	readPanel(settings, raw)
	readGraph(settings, raw, behaviorVersion)

	settings.tolerance = if propertyId then settings.tolerances[propertyId] or tolerance else tolerance

	readShortcuts(settings, raw, behaviorVersion)

	return settings
end

return Preferences
