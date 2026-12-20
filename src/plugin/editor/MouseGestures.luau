--!strict
local Gestures = { settingsVersion = 7 }
local Help = require(script.Parent.UIHelpData)
export type Spec = {
	group: string,
	id: string,
	title: string,
	button: string,
	zone: string,
	factory: string,
	choice: string,
	hint: string,
	zoneId: string,
	kind: string,
	action: string,
	allowOff: boolean,
}
local rows: { Spec } = {}
local byId: { [string]: Spec } = {}
local defaults: { [string]: string } = {}
local function add(
	group: string,
	id: string,
	title: string,
	button: string,
	zone: string,
	factory: string,
	choice: string,
	hint: string
)
	local spec = {
		group = group,
		id = id,
		title = title,
		button = "Mouse" .. button,
		zone = zone,
		factory = factory,
		choice = choice,
		hint = hint,
		zoneId = "",
		kind = "builtin",
		action = "click",
		allowOff = false,
	}
	local approved = Help.Mouse[id]
	if approved then
		spec.title, spec.hint = approved.title, approved.tip
	end
	table.insert(rows, spec)
	byId[id] = spec
	if choice ~= "" then
		defaults[id] = factory
	end
end
add(
	"Numbers",
	"resetValue",
	"Reset a value with right-click on its name",
	"Right",
	"Number caption",
	"Right click",
	"gesture",
	"Right-click the grey name above a number to put back its default value."
)
add(
	"Curves",
	"deleteSelectedKeys",
	"Delete all selected keys",
	"Right",
	"Selected keys",
	"Ctrl+Right click",
	"gesture",
	"Select several keys, then Ctrl + right-click the graph to delete them all at once."
)
add(
	"Curves",
	"axis",
	"Move along one axis",
	"Left",
	"Key drag",
	"Shift",
	"modifier",
	"Hold the key while dragging a curve key to lock one axis."
)
add(
	"Curves",
	"level",
	"Stick to other keys' levels",
	"Left",
	"Key drag",
	"Alt",
	"modifier",
	"Hold while dragging to match another key's height."
)
add(
	"Curves",
	"temporarySnap",
	"Snap while held",
	"Left",
	"Key drag",
	"Ctrl",
	"modifier",
	"Hold while dragging a key to snap both axes. Release to return to free movement."
)
add(
	"Curves",
	"preserve",
	"Keep the envelope while clicking",
	"Left",
	"Curve preset",
	"Alt",
	"modifier",
	"Hold the key when applying a preset to retain the envelope."
)
add(
	"Curves",
	"add",
	"Add a key",
	"Left",
	"Curve line",
	"Ctrl+Left click",
	"gesture",
	"Ctrl + click or double-click the line to add a key."
)
add(
	"Curves",
	"selectKey",
	"Select or move a key",
	"Left",
	"Key",
	"Click or drag",
	"",
	"Click a key or drag the selection."
)
add(
	"Curves",
	"multiKey",
	"Add to the selection",
	"Left",
	"Key click",
	"Shift",
	"",
	"Hold Shift while clicking keys or drawing a selection box."
)
add(
	"Curves",
	"toggleKey",
	"Toggle key selection",
	"Left",
	"Key click",
	"Ctrl",
	"",
	"Hold Ctrl and click a key to toggle it."
)
add(
	"Curves",
	"selectBox",
	"Box-select keys",
	"Left",
	"Empty graph",
	"Drag",
	"",
	"Drag across empty graph space to select keys."
)
add(
	"Curves",
	"shapeDrag",
	"Adjust a tangent or envelope",
	"Left",
	"Handle",
	"Drag",
	"",
	"Drag the handle to change its value."
)
add("Curves", "dropKey", "Delete a key", "Right", "Key", "Click", "", "Right-click a key to remove it.")
add(
	"Curves",
	"keyMenu",
	"Open key options",
	"Middle",
	"Key",
	"Click",
	"",
	"Middle-click a key to open its options."
)
add(
	"Curves",
	"pan",
	"Pan the graph",
	"Right",
	"Empty graph",
	"Drag",
	"",
	"Right-drag empty graph space to pan."
)
add("Curves", "zoom", "Zoom the graph", "Wheel", "Graph", "Scroll", "", "Scroll over the graph to zoom.")
add(
	"Curves",
	"snap",
	"Open snap options",
	"Right",
	"Snap",
	"Click",
	"",
	"Right-click Snap to change the grid step."
)
add(
	"Curves",
	"preset",
	"Apply a curve preset",
	"Left",
	"Preset",
	"Click",
	"",
	"Click a preset to apply its shape."
)
add(
	"Curves",
	"presetMenu",
	"Save the current curve",
	"Right",
	"Empty preset row",
	"Click",
	"",
	"Right-click empty preset space to save the current curve."
)
add(
	"Color",
	"copy",
	"Copy a color stop",
	"Left",
	"Stop drag",
	"Alt",
	"modifier",
	"Hold the key while dragging a stop to copy it."
)
add(
	"Color",
	"colorMulti",
	"Select several stops",
	"Left",
	"Stop drag",
	"Shift",
	"",
	"Hold Shift to select stops together."
)
add(
	"Color",
	"addStop",
	"Add a color stop",
	"Left",
	"Gradient ramp",
	"Ctrl+Left click",
	"gesture",
	"Ctrl + click or double-click the ramp to add an interpolated color stop."
)
add(
	"Color",
	"moveStop",
	"Move a color stop",
	"Left",
	"Stop",
	"Drag",
	"",
	"Drag the marker along the gradient."
)
add(
	"Color",
	"editStop",
	"Open the color picker",
	"Left",
	"Stop",
	"Double-click",
	"",
	"Double-click a stop to change its color."
)
add(
	"Color",
	"deleteStop",
	"Delete a color stop",
	"Right",
	"Stop",
	"Click",
	"",
	"Right-click to remove the stop or selection."
)
add(
	"Color",
	"lightness",
	"Change stop lightness",
	"Middle",
	"Stop",
	"Drag",
	"",
	"Drag a stop vertically with the middle button to change lightness."
)
add(
	"Color",
	"shelfApply",
	"Use a gradient preset",
	"Left",
	"Gradient shelf",
	"Click",
	"",
	"Click the preset to apply its gradient."
)
add(
	"Color",
	"shelfOrder",
	"Move a gradient preset",
	"Left",
	"Gradient shelf",
	"Drag",
	"",
	"Drag a preset to another slot or category."
)
add(
	"Color",
	"shelfOptions",
	"Apply a reversed gradient",
	"Right",
	"Gradient shelf",
	"Click",
	"",
	"Right-click a swatch to apply its gradient in reverse."
)
add(
	"Color",
	"shelfMiddle",
	"Hide or show a gradient",
	"Middle",
	"Gradient shelf",
	"Click",
	"",
	"Middle-click a swatch to hide it or show it again."
)
add(
	"Color",
	"savedColor",
	"Move or apply a saved color",
	"Left",
	"Saved colors",
	"Click or drag",
	"",
	"Click a slot to apply it or drag to move it."
)
add(
	"Color",
	"clearColors",
	"Clear saved colors",
	"Right",
	"Palette trash",
	"Click",
	"",
	"Right-click the palette trash to open Clear all."
)
add(
	"Emitter",
	"emitParent",
	"Emit the parent group",
	"Right",
	"Emit",
	"Click",
	"",
	"Right-click Emit to preview emitters in the parent."
)
add(
	"Emitter",
	"soloLocal",
	"Solo the local group",
	"Shift+Left",
	"Solo",
	"Click",
	"",
	"Shift-click Solo to isolate this group."
)
add(
	"Emitter",
	"soloRestore",
	"Unmute all emitters",
	"Right",
	"Solo",
	"Click",
	"",
	"Right-click Solo to unmute all emitters."
)
add(
	"Emitter",
	"groupFields",
	"Open group fields",
	"Right",
	"Group row",
	"Click",
	"",
	"Right-click an emitter in the group to show its fields. Left-click selects its layer."
)
add(
	"Emitter",
	"groupPick",
	"Select emitters in the group card",
	"Left",
	"Group row",
	"Click",
	"",
	"**Left-click** a row to select that emitter.\n\n**Click anywhere outside the card** (any mouse button) to clear the selection."
)
add(
	"Texture",
	"zoomTexture",
	"Zoom the texture",
	"Wheel",
	"Preview",
	"Scroll",
	"",
	"Scroll over the preview to change the zoom."
)
add(
	"Texture",
	"panTexture",
	"Pan the texture",
	"Middle",
	"Preview",
	"Drag",
	"",
	"Drag the preview with the middle button to pan."
)
add(
	"Texture",
	"textureID",
	"Select the texture ID",
	"Right",
	"ID field",
	"Click",
	"",
	"Right-click the ID to select the entire value."
)
add(
	"Texture",
	"galleryPick",
	"Use a gallery texture",
	"Left",
	"Gallery tile",
	"Click",
	"",
	"Click a gallery tile to select the texture."
)
add(
	"Texture",
	"galleryRemove",
	"Remove a gallery tile",
	"Right",
	"Gallery tile",
	"Click",
	"",
	"Right-click a tile to remove it from the gallery."
)
add(
	"Texture",
	"previewRecent",
	"Preview a Recent texture",
	"Right",
	"Recent tile",
	"Click",
	"",
	"Right-click a Recent texture to preview it without changing the emitter."
)
add(
	"Texture",
	"removeRecent",
	"Remove a Recent texture",
	"Middle",
	"Recent tile",
	"Click",
	"",
	"Middle-click a Recent texture to remove it from Recent."
)
add(
	"Numbers",
	"small",
	"Small steps with the wheel",
	"Wheel",
	"Field wheel",
	"Ctrl",
	"modifier",
	"Hold the key when scrolling to make a smaller change."
)
add(
	"Numbers",
	"big",
	"Big steps with the wheel",
	"Wheel",
	"Field wheel",
	"Shift",
	"modifier",
	"Hold the key when scrolling to make a larger change."
)
add(
	"Numbers",
	"regular",
	"Change a number",
	"Wheel",
	"Field",
	"Scroll",
	"",
	"Scroll over a number to change its value."
)
add(
	"Numbers",
	"rangeSide",
	"Move the nearer endpoint",
	"Wheel",
	"Range endpoint",
	"Alt",
	"",
	"Hold Alt over the nearer endpoint to change just that side."
)
add(
	"Numbers",
	"scrub",
	"Drag a number",
	"Left",
	"Number field",
	"Drag",
	"",
	"Drag the number left or right to change its value."
)
add(
	"Numbers",
	"allText",
	"Select the number or restore its default",
	"Right",
	"Number caption",
	"Click",
	"",
	"Right-click the caption to select its value or reset a changed setting."
)
add(
	"Numbers",
	"scale",
	"Scale Settings",
	"Wheel",
	"Settings",
	"Ctrl",
	"",
	"Hold Ctrl and scroll anywhere in Settings to change its scale."
)
add(
	"Numbers",
	"scaleReset",
	"Reset Settings scale",
	"Right",
	"Settings",
	"Ctrl",
	"",
	"Hold Ctrl and right-click Settings to return to 100%."
)
add(
	"New",
	"openNew",
	"Open the New menu",
	"Left",
	"New",
	"Click",
	"",
	"Click New to choose a structure and preset."
)
add(
	"New",
	"radial",
	"Choose while holding New",
	"Right",
	"New",
	"Hold and drag",
	"",
	"Hold New, drag over a structure or preset, then release."
)
add(
	"New",
	"repeatNew",
	"Repeat the last creation",
	"Middle",
	"New",
	"Click",
	"",
	"Middle-click New to repeat the selected structure and preset."
)
add(
	"Curves",
	"restorePresets",
	"Restore missing presets",
	"Middle",
	"Empty preset row",
	"Click",
	"",
	"Middle-click empty preset space to restore missing presets."
)
add(
	"Curves",
	"sortPresets",
	"Reorder a preset",
	"Ctrl + Left",
	"Curve and color presets",
	"Drag",
	"",
	"Hold Ctrl and drag a preset to change its position."
)
add(
	"Curves",
	"removePreset",
	"Remove a curve preset",
	"Middle",
	"Preset",
	"Click",
	"",
	"Middle-click a preset to open its remove action."
)
add(
	"Color",
	"lastStop",
	"Add the last picked color",
	"Left",
	"Gradient ramp",
	"Shift",
	"",
	"Hold Shift and double-click the ramp to insert the last picked color."
)
add(
	"Color",
	"lastStopClick",
	"Add the last picked color in one click",
	"Left",
	"Gradient ramp",
	"Ctrl+Shift+Left click",
	"gesture",
	"Hold the keys and click once on the color bar to add the last color you picked."
)
add(
	"Curves",
	"mirrorPreset",
	"Apply a reversed curve",
	"Right",
	"Preset tile",
	"Click",
	"",
	"Right-click a curve preset to apply it in reverse."
)
add(
	"Numbers",
	"stepLadder",
	"Choose a drag step",
	"Middle",
	"Number or caption",
	"Drag",
	"",
	"Middle-drag a number or its caption to choose a step and adjust the value."
)
add(
	"Numbers",
	"coarseDrag",
	"Drag values in larger steps",
	"Left",
	"Curve value field",
	"Shift",
	"",
	"Hold Shift while dragging a curve value field to use a larger step."
)
add(
	"Numbers",
	"selectDigits",
	"Select all digits",
	"Left",
	"Number field",
	"Double-click",
	"",
	"Double-click the number to select the whole value."
)
add(
	"Color",
	"renameCategory",
	"Rename a gradient category",
	"Right",
	"Category tab",
	"Click",
	"",
	"Right-click the category to edit its name."
)
add(
	"Color",
	"moveCategory",
	"Reorder gradient categories",
	"Middle",
	"Category tab",
	"Drag",
	"",
	"Drag a category with the middle button to change its position."
)
add(
	"Color",
	"chooseHue",
	"Choose hue or saturation",
	"Left",
	"Color picker",
	"Click or drag",
	"",
	"Drag on the hue strip or color square to pick a color."
)
add(
	"Color",
	"cancelPicker",
	"Cancel the color picker",
	"Right",
	"Outside color picker",
	"Click",
	"",
	"Right-click outside the picker to cancel the change."
)
add(
	"Emitter",
	"chance",
	"Adjust the chance split",
	"Left",
	"Chance bar",
	"Drag",
	"",
	"Drag the split on the chance bar to change the two weights."
)
add(
	"Numbers",
	"resizePopup",
	"Resize a popup",
	"Left",
	"Popup edge",
	"Drag",
	"",
	"Drag an edge or corner to resize the popup."
)
add(
	"Numbers",
	"movePopup",
	"Move a popup",
	"Left",
	"Popup header",
	"Drag",
	"",
	"Drag the popup header to move it."
)
add(
	"Numbers",
	"resizeRail",
	"Resize the left column",
	"Left",
	"Left column edge",
	"Ctrl drag",
	"",
	"Hold Ctrl and drag the edge; double-click to reset."
)
add(
	"Numbers",
	"panelScale",
	"Change panel size",
	"Wheel",
	"Panel",
	"Ctrl",
	"",
	"Hold Ctrl and scroll over empty panel space to change its size."
)
add(
	"Numbers",
	"panelScaleReset",
	"Reset panel size",
	"Middle",
	"Panel",
	"Ctrl",
	"",
	"Hold Ctrl and middle-click inside the panel to reset its size."
)
add(
	"Panel",
	"quickAdd",
	"Add to Quick Favorites",
	"Right",
	"Button",
	"Shift+Right click",
	"gesture",
	"Shift + right-click a button to add it to Quick Favorites."
)
add(
	"Panel",
	"moveItem",
	"Move a rail icon or Quick Favorites row",
	"Left",
	"Panel",
	"Ctrl+Left drag",
	"gesture",
	"Ctrl + left-drag to change the order."
)
add(
	"Panel",
	"selectNear",
	"Select nearby emitters",
	"Left",
	"Select",
	"Left click",
	"gesture",
	"Select emitters next to this one."
)
add(
	"Panel",
	"selectAll",
	"Select all emitters",
	"Left",
	"Select",
	"Shift+Left click",
	"gesture",
	"Select all emitters in the place."
)
add(
	"Panel",
	"pathsSettings",
	"Open paths settings",
	"Right",
	"Paths",
	"Click",
	"",
	"Right-click Paths to change lines, thickness and color."
)
table.clear(defaults)
local classification: { { string | boolean } } = {
	{ "quickAdd", "AllControls", "gesture", "click", "Shift+Right click", true },
	{ "selectNear", "SelectButton", "gesture", "click", "Left click", true },
	{ "selectAll", "SelectButton", "gesture", "click", "Shift+Left click", true },
	{ "moveItem", "RailItem,QuickItem", "gesture", "drag", "Ctrl+Left drag", true },
	{ "deleteSelectedKeys", "Key,EmptyGraph,CurveLine", "gesture", "click", "Ctrl+Right click", true },
	{ "axis", "Key", "modifier", "drag", "Shift", true },
	{ "level", "Key", "modifier", "drag", "Alt", true },
	{ "temporarySnap", "Key", "modifier", "drag", "Ctrl", true },
	{ "preserve", "Preset", "modifier", "click", "Alt", true },
	{ "add", "CurveLine", "gesture", "click", "Ctrl+Left click", false },
	{ "selectKey", "Key", "builtin", "drag", "Click or drag", false },
	{ "multiKey", "Key", "modifier", "click", "Shift", false },
	{ "toggleKey", "Key", "modifier", "click", "Ctrl", false },
	{ "selectBox", "EmptyGraph", "builtin", "drag", "Drag", false },
	{ "shapeDrag", "Handle", "builtin", "drag", "Drag", false },
	{ "dropKey", "Key", "gesture", "click", "Right click", false },
	{ "keyMenu", "Key", "gesture", "click", "Middle click", false },
	{ "pan", "EmptyGraph", "gesture", "drag", "Right drag", false },
	{ "zoom", "Graph", "builtin", "wheel", "Scroll", false },
	{ "snap", "Snap", "gesture", "click", "Right click", false },
	{ "pathsSettings", "Paths", "gesture", "click", "Right click", false },
	{ "preset", "Preset", "builtin", "click", "Click", false },
	{ "presetMenu", "EmptyPresetRow", "gesture", "click", "Right click", false },
	{ "copy", "Stop", "modifier", "drag", "Alt", true },
	{ "colorMulti", "Stop", "modifier", "drag", "Shift", false },
	{ "addStop", "Ramp", "gesture", "click", "Ctrl+Left click", false },
	{ "moveStop", "Stop", "builtin", "drag", "Drag", false },
	{ "editStop", "Stop", "gesture", "double-click", "Left double-click", false },
	{ "deleteStop", "Stop", "gesture", "click", "Right click", false },
	{ "lightness", "Stop", "gesture", "drag", "Middle drag", false },
	{ "shelfApply", "Shelf", "builtin", "click", "Click", false },
	{ "shelfOrder", "Shelf", "builtin", "drag", "Drag", false },
	{ "shelfOptions", "Shelf", "gesture", "click", "Right click", false },
	{ "shelfMiddle", "Shelf", "gesture", "click", "Middle click", false },
	{ "savedColor", "SavedColors", "builtin", "drag", "Click or drag", false },
	{ "clearColors", "PaletteTrash", "gesture", "click", "Right click", false },
	{ "emitParent", "Emit", "gesture", "click", "Right click", false },
	{ "soloLocal", "Solo", "gesture", "click", "Shift+Left click", false },
	{ "soloRestore", "Solo", "gesture", "click", "Right click", false },
	{ "groupFields", "GroupRow", "builtin", "click", "Click", false },
	{ "groupPick", "GroupRow", "builtin", "click", "Click", false },
	{ "zoomTexture", "TexturePreview", "builtin", "wheel", "Scroll", false },
	{ "panTexture", "TexturePreview", "gesture", "drag", "Middle drag", false },
	{ "textureID", "IdField", "gesture", "click", "Right click", false },
	{ "galleryPick", "GalleryTile", "builtin", "click", "Click", false },
	{ "galleryRemove", "GalleryTile", "gesture", "click", "Right click", false },
	{ "previewRecent", "RecentTile", "gesture", "click", "Right click", true },
	{ "removeRecent", "RecentTile", "gesture", "click", "Middle click", false },
	{ "small", "NumberField", "modifier", "wheel", "Ctrl", true },
	{ "big", "NumberField", "modifier", "wheel", "Shift", true },
	{ "regular", "NumberField", "builtin", "wheel", "Scroll", false },
	{ "rangeSide", "NumberField", "modifier", "wheel", "Alt", false },
	{ "scrub", "NumberField", "builtin", "drag", "Drag", false },
	{ "resetValue", "NumberCaption", "gesture", "click", "Right click", true },
	{ "allText", "NumberField", "gesture", "click", "Right click", false },
	{ "scale", "Settings", "builtin", "wheel", "Ctrl", false },
	{ "scaleReset", "Settings", "builtin", "click", "Ctrl", false },
	{ "openNew", "New", "builtin", "click", "Click", false },
	{ "radial", "New", "builtin", "drag", "Hold and drag", false },
	{ "repeatNew", "New", "gesture", "click", "Middle click", false },
	{ "restorePresets", "EmptyPresetRow", "gesture", "click", "Middle click", false },
	{ "sortPresets", "Preset,Shelf", "gesture", "drag", "Ctrl+Left drag", false },
	{ "removePreset", "Preset", "gesture", "click", "Middle click", false },
	{ "lastStop", "Ramp", "modifier", "click", "Shift", false },
	{ "lastStopClick", "Ramp", "gesture", "click", "Ctrl+Shift+Left click", false },
	{ "mirrorPreset", "Preset", "gesture", "click", "Right click", false },
	{ "stepLadder", "NumberField,NumberCaption", "gesture", "drag", "Middle drag", false },
	{ "coarseDrag", "NumberField", "modifier", "click", "Shift", false },
	{ "selectDigits", "NumberField", "builtin", "double-click", "Double-click", false },
	{ "renameCategory", "CategoryTab", "gesture", "click", "Right click", false },
	{ "moveCategory", "CategoryTab", "gesture", "drag", "Ctrl+Left drag", false },
	{ "chooseHue", "Picker", "builtin", "drag", "Click or drag", false },
	{ "cancelPicker", "OutsidePicker", "builtin", "click", "Click", false },
	{ "chance", "ChanceBar", "builtin", "drag", "Drag", false },
	{ "resizePopup", "PopupEdge", "builtin", "drag", "Drag", false },
	{ "movePopup", "PopupHeader", "builtin", "drag", "Drag", false },
	{ "resizeRail", "RailEdge", "builtin", "drag", "Ctrl drag", false },
	{ "panelScale", "Panel", "builtin", "wheel", "Ctrl", false },
	{ "panelScaleReset", "Panel", "builtin", "click", "Ctrl", false },
}
for _, entry in classification do
	local spec = byId[entry[1] :: string]
	spec.zoneId, spec.kind, spec.action, spec.factory, spec.allowOff =
		entry[2] :: string, entry[3] :: string, entry[4] :: string, entry[5] :: string, entry[6] :: boolean
	spec.choice = if spec.kind == "builtin" then "" else spec.kind
	if spec.choice ~= "" then
		defaults[spec.id] = spec.factory
	end
end
Gestures.groups = table.freeze({ "Panel", "Curves", "Color", "Emitter", "Texture", "Numbers", "New" })
Gestures.rows = table.freeze(rows)
Gestures.defaults = table.freeze(defaults)
Gestures.byId = table.freeze(byId)
local modifiers = { "Shift", "Alt", "Ctrl", "Off" }
local requiredModifiers = { "Shift", "Alt", "Ctrl" }
export type Gesture = { ctrl: boolean, shift: boolean, alt: boolean, button: string, action: string }
local labels: { [string]: string } =
	{ ["Ctrl+Left click"] = "Ctrl + click", ["Left click"] = "Click", ["Left double-click"] = "Double-click" }
function Gestures.label(value: string): string
	return labels[value] or value
end
function Gestures.format(g: Gesture): string
	return (if g.ctrl then "Ctrl+" else "")
		.. (if g.shift then "Shift+" else "")
		.. (if g.alt then "Alt+" else "")
		.. g.button
		.. " "
		.. g.action
end
function Gestures.parse(value: string): Gesture?
	local rest = value
	local function take(prefix: string): boolean
		if rest:sub(1, #prefix) ~= prefix then
			return false
		end
		rest = rest:sub(#prefix + 1)
		return true
	end
	local ctrl, shift, alt = take("Ctrl+"), take("Shift+"), take("Alt+")
	local button, action = rest:match("^(%a+) ([%a%-]+)$")
	if
		(button ~= "Left" and button ~= "Middle" and button ~= "Right")
		or (action ~= "click" and action ~= "double-click" and action ~= "drag")
	then
		return nil
	end
	return { ctrl = ctrl, shift = shift, alt = alt, button = button :: string, action = action :: string }
end
function Gestures.options(spec: Spec): { string }
	if spec.kind == "modifier" then
		return if spec.allowOff then modifiers else requiredModifiers
	end
	if spec.kind ~= "gesture" then
		return {}
	end
	local values = {}
	if spec.allowOff then
		table.insert(values, "Off")
	end
	local actions: { string } = if spec.action == "drag" then { "drag" } else { "click", "double-click" }
	for mask = 0, 7 do
		for _, button in { "Left", "Right", "Middle" } do
			for _, action in actions do
				table.insert(
					values,
					Gestures.format({
						ctrl = bit32.band(mask, 1) ~= 0,
						shift = bit32.band(mask, 2) ~= 0,
						alt = bit32.band(mask, 4) ~= 0,
						button = button,
						action = action,
					})
				)
			end
		end
	end
	return values
end
function Gestures.value(id: string, settings: { [string]: string }?): string
	local spec = byId[id]
	return if settings and spec.choice ~= "" and settings[id] then settings[id] else spec.factory
end
function Gestures.lineClick(
	id: string,
	settings: { [string]: string }?,
	mods: { [string]: boolean },
	double: boolean
): boolean
	local ctrl = mods.LeftControl == true or mods.RightControl == true
	local shift = mods.LeftShift == true or mods.RightShift == true
	local alt = mods.LeftAlt == true or mods.RightAlt == true
	if double and not ctrl and not shift and not alt then
		return true
	end
	local g = Gestures.parse(Gestures.value(id, settings)) or Gestures.parse(byId[id].factory)
	return g ~= nil
		and g.button == "Left"
		and g.ctrl == ctrl
		and g.shift == shift
		and g.alt == alt
		and g.action == "click"
end
function Gestures.held(id: string, settings: { [string]: string }?, mods: { [string]: boolean }): boolean
	local key = Gestures.value(id, settings)
	local name = if key == "Ctrl" then "Control" else key
	return key ~= "Off" and (mods["Left" .. name] == true or mods["Right" .. name] == true)
end
export type Conflict = {
	id: string,
	title: string,
	builtin: boolean,
	swappable: boolean,
	message: string,
	replacement: string?,
	canTurnOff: boolean,
}
local function zonesOverlap(a: string, b: string): boolean
	for _, zone in a:split(",") do
		if zone == "AllControls" then
			if b ~= "Panel" then
				return true
			end
		elseif b == "AllControls" and zone ~= "Panel" then
			return true
		end
		if table.find(b:split(","), zone) then
			return true
		end
	end
	return false
end
local function patterns(spec: Spec, value: string): { Gesture }
	if value == "Off" then
		return {}
	end
	local parsed = Gestures.parse(value)
	if parsed then
		return { parsed }
	end
	local actions: { string } = if value == "Click or drag" or spec.id == "panelScaleReset"
		then { "click", "drag" }
		else { spec.action }
	local out: { Gesture } = {}
	for _, action in actions do
		table.insert(out, {
			button = spec.button:sub(6),
			action = action,
			ctrl = value == "Ctrl",
			shift = value == "Shift",
			alt = value == "Alt",
		})
	end
	return out
end
local function sameGesture(a: Gesture, b: Gesture, sharedPress: boolean?): boolean
	return a.button == b.button
		and (sharedPress == true or a.action == b.action)
		and a.ctrl == b.ctrl
		and a.shift == b.shift
		and a.alt == b.alt
end
local reserved: { Spec } = {}
for _, id in { "add", "addStop" } do
	local fallback = table.clone(byId[id])
	fallback.id = "fallback_" .. id
	fallback.kind = "builtin"
	fallback.choice = ""
	fallback.factory = "Left double-click"
	fallback.action = "double-click"
	table.insert(reserved, fallback)
end
do
	local useRecent = table.clone(byId.previewRecent)
	useRecent.id = "builtin_useRecent"
	useRecent.title = "Use a Recent texture"
	useRecent.kind = "builtin"
	useRecent.choice = ""
	useRecent.factory = "Left click"
	useRecent.action = "click"
	useRecent.allowOff = false
	table.insert(reserved, useRecent)
end
local function collision(
	settings: { [string]: string },
	spec: Spec,
	value: string,
	sharedPress: boolean?
): Spec?
	local candidate = patterns(spec, value)
	local function check(other: Spec): boolean
		if
			other.id == spec.id
			or (
				other.id ~= "panelScaleReset"
				and spec.id ~= "panelScaleReset"
				and not zonesOverlap(spec.zoneId, other.zoneId)
			)
		then
			return false
		end
		for _, a in candidate do
			for _, b in
				patterns(
					other,
					if other.kind == "builtin" then other.factory else Gestures.value(other.id, settings)
				)
			do
				if sameGesture(a, b, sharedPress) then
					return true
				end
			end
		end
		return false
	end
	for _, other in rows do
		if check(other) then
			return other
		end
	end
	for _, other in reserved do
		if check(other) then
			return other
		end
	end
	return nil
end
local function replacement(spec: Spec, prior: { Gesture }): string?
	if #prior == 0 then
		return if spec.allowOff then "Off" else nil
	end
	local g = prior[1]
	if spec.kind == "gesture" then
		local value = Gestures.format(g)
		return if table.find(Gestures.options(spec), value) then value else nil
	end
	if spec.kind == "modifier" and g.button == spec.button:sub(6) and g.action == spec.action then
		local count = (if g.ctrl then 1 else 0) + (if g.shift then 1 else 0) + (if g.alt then 1 else 0)
		if count == 1 then
			return if g.ctrl then "Ctrl" elseif g.shift then "Shift" else "Alt"
		end
	end
	return nil
end
function Gestures.conflict(settings: { [string]: string }, id: string, value: string): Conflict?
	local spec = byId[id]
	if not spec then
		return nil
	end
	local other = collision(settings, spec, value)
	if not other then
		return nil
	end
	local changed = table.clone(settings)
	local reciprocal = if other.kind == "builtin"
		then nil
		else replacement(other, patterns(spec, Gestures.value(id, settings)))
	local swap = false
	if reciprocal then
		changed[id], changed[other.id] = value, reciprocal
		swap = collision(changed, spec, value) == nil and collision(changed, other, reciprocal) == nil
	end
	local message = if other.kind == "builtin"
		then "Used by built-in “" .. other.title .. "”."
		else Gestures.label(value) .. " is already used by “" .. other.title .. "” in the same place."
	local off = table.clone(settings)
	off[id], off[other.id] = value, "Off"
	return {
		id = other.id,
		title = other.title,
		builtin = other.kind == "builtin",
		swappable = swap,
		message = message,
		replacement = reciprocal,
		canTurnOff = other.kind ~= "builtin" and other.allowOff and collision(off, spec, value) == nil,
	}
end
function Gestures.change(
	settings: { [string]: string },
	id: string,
	value: string
): (boolean, string?, Conflict?)
	local spec = byId[id]
	if not spec or not table.find(Gestures.options(spec), value) then
		return false, "Pick another gesture.", nil
	end
	local conflict = Gestures.conflict(settings, id, value)
	if conflict then
		return false, conflict.message, conflict
	end
	settings[id] = value
	return true, nil, nil
end
function Gestures.swap(settings: { [string]: string }, id: string, value: string): (boolean, string?)
	local spec = byId[id]
	if not spec or not table.find(Gestures.options(spec), value) then
		return false, "Pick another gesture."
	end
	local found = Gestures.conflict(settings, id, value)
	if not found or not found.swappable or not found.replacement then
		return false, if found then found.message else "Choose another gesture."
	end
	settings[id], settings[found.id] = value, found.replacement
	return true, nil
end
function Gestures.turnOtherOff(settings: { [string]: string }, id: string, value: string): (boolean, string?)
	local spec = byId[id]
	if not spec or not table.find(Gestures.options(spec), value) then
		return false, "Pick another gesture."
	end
	local found = Gestures.conflict(settings, id, value)
	if not found or not found.canTurnOff then
		return false, if found then found.message else "Choose another gesture."
	end
	settings[id], settings[found.id] = value, "Off"
	return true, nil
end
function Gestures.validate(settings: { [string]: string }): (boolean, string?)
	for _, spec in rows do
		if spec.kind == "builtin" then
			continue
		end
		local value = Gestures.value(spec.id, settings)
		if not table.find(Gestures.options(spec), value) then
			return false, "Unsupported gesture for “" .. spec.title .. "”."
		end
		local conflict = Gestures.conflict(settings, spec.id, value)
		if conflict then
			return false, conflict.message
		end
	end
	return true, nil
end
function Gestures.conflictCount(settings: { [string]: string }): number
	local count = 0
	for _, spec in rows do
		if
			spec.kind ~= "builtin"
			and Gestures.conflict(settings, spec.id, Gestures.value(spec.id, settings))
		then
			count += 1
		end
	end
	return count
end
function Gestures.matches(id: string, event: Gesture, settings: { [string]: string }?): boolean
	local spec = byId[id]
	local value = Gestures.value(id, settings)
	if value == "Off" then
		return false
	end
	local expected = Gestures.parse(value)
	local sameAction = expected ~= nil and expected.action == event.action
	if expected and expected.action == "click" and event.action == "double-click" then
		sameAction = true
		for _, other in rows do
			if other.id == id or other.kind ~= "gesture" or not zonesOverlap(spec.zoneId, other.zoneId) then
				continue
			end
			local alternate = Gestures.parse(Gestures.value(other.id, settings))
			if
				alternate
				and alternate.action == "double-click"
				and alternate.button == event.button
				and alternate.ctrl == event.ctrl
				and alternate.shift == event.shift
				and alternate.alt == event.alt
			then
				sameAction = false
				break
			end
		end
	end
	if expected and sameAction and sameGesture(expected, event, true) then
		return true
	end
	if
		id ~= "mirrorPreset"
		or value ~= spec.factory
		or event.button ~= "Right"
		or event.action ~= "click"
		or not (event.ctrl or event.shift or event.alt)
	then
		return false
	end
	local keep = Gestures.value("preserve", settings)
	-- A drag or double-click starts with the same press. Let the configured
	-- action claim it before using the factory mirror's modifier shortcut.
	return event.ctrl == (keep == "Ctrl")
		and event.shift == (keep == "Shift")
		and event.alt == (keep == "Alt")
		and collision(settings or defaults, spec, Gestures.format(event), true) == nil
end
function Gestures.changed(settings: { [string]: string }): boolean
	for id, factory in defaults do
		if Gestures.value(id, settings) ~= factory then
			return true
		end
	end
	return false
end
function Gestures.load(raw: any, legacy: any, mouseFormat: number?): { [string]: string }
	local out = table.clone(defaults)
	local oldPresetFormat = (mouseFormat or 0) < 6
	local old = { LeftShift = "Shift", LeftControl = "Ctrl", LeftAlt = "Alt", Off = "Off" }
	if oldPresetFormat then
		out.preserve = "Shift"
	end
	if type(legacy) == "string" and (old :: { [string]: string })[legacy] then
		out.preserve = (old :: { [string]: string })[legacy]
	end
	if type(raw) == "table" then
		local newSnap = raw.temporarySnap == nil and (mouseFormat or 0) < 3
		if mouseFormat == nil and raw.add == "Double-click" then
			out.add = "Left double-click"
		end
		-- Load all valid values together, so a legal swap of two modifiers survives.
		for id in defaults do
			if type(raw[id]) == "string" and table.find(Gestures.options(byId[id]), raw[id]) then
				out[id] = raw[id]
			end
		end
		if (mouseFormat or 0) < 7 then
			for _, id in { "sortPresets", "moveCategory" } do
				if raw[id] == "Middle drag" and not Gestures.conflict(out, id, defaults[id]) then
					out[id] = defaults[id]
				end
			end
		end
		if (mouseFormat or 0) < 4 and (raw.quickAdd == nil or raw.quickAdd == "Alt+Right click") then
			out.quickAdd = defaults.quickAdd
			if Gestures.conflict(out, "quickAdd", out.quickAdd) then
				out.quickAdd = "Off"
			end
		end
		if (mouseFormat or 0) < 5 then
			local localDefault = raw.soloLocal == nil or raw.soloLocal == "Right click"
			local restoreDefault = raw.soloRestore == nil or raw.soloRestore == "Shift+Left click"
			if localDefault then
				out.soloLocal = defaults.soloLocal
			end
			if restoreDefault then
				out.soloRestore = defaults.soloRestore
			end
			for _, id in { "soloLocal", "soloRestore" } do
				if
					(if id == "soloLocal" then localDefault else restoreDefault)
					and Gestures.conflict(out, id, out[id])
				then
					for _, binding in Gestures.options(byId[id]) do
						if not Gestures.conflict(out, id, binding) then
							out[id] = binding
							break
						end
					end
				end
			end
		end
		-- A newly introduced binding yields to an existing customized gesture.
		for _, id in { "quickAdd", "moveItem", "selectNear", "selectAll", "previewRecent" } do
			if raw[id] == nil and Gestures.conflict(out, id, out[id]) then
				out[id] = "Off"
			end
		end
		if newSnap then
			out.temporarySnap = "Off"
			-- The previous factory Ctrl magnet becomes Alt; retain deliberate
			-- custom swaps and choose a free modifier for the new gesture.
			if out.level == "Ctrl" and out.axis ~= "Alt" then
				out.level = "Alt"
			end
		end
		for _, spec in rows do
			if
				spec.choice == "modifier"
				and not (newSnap and spec.id == "temporarySnap")
				and not Gestures.change(out, spec.id, out[spec.id])
			then
				out[spec.id] = spec.factory
			end
		end
		if newSnap then
			for _, key in { "Ctrl", "Alt", "Shift", "Off" } do
				if not Gestures.conflict(out, "temporarySnap", key) then
					out.temporarySnap = key
					break
				end
			end
		end
	end
	if
		oldPresetFormat
		and out.preserve == "Shift"
		and not Gestures.conflict(out, "preserve", defaults.preserve)
	then
		out.preserve = defaults.preserve
	end
	return out
end
function Gestures.legacy(value: string): string
	return if value == "Off" then "Off" elseif value == "Ctrl" then "LeftControl" else "Left" .. value
end
return Gestures
