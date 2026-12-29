--!strict
local Session = require(script.Parent.Parent.editor.EditorSession)
local Commands = require(script.Parent.Parent.editor.Commands)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Picker = require(script.Parent.ColorPicker)
local Palette = require(script.Parent.SavedColorPalette)
local Layout = require(script.Parent.Parent.editor.PresetLayout)

local RampResize = require(script.Parent.ColorRampResize)
local Context = require(script.Parent.gradient.Context)
local Ramp = require(script.Parent.gradient.Ramp)
local PickerLink = require(script.Parent.gradient.PickerLink)
local Fields = require(script.Parent.gradient.Fields)
local StopActions = require(script.Parent.gradient.StopActions)
local TimeField = require(script.Parent.gradient.TimeField)
local Brightness = require(script.Parent.gradient.Brightness)
local StopPress = require(script.Parent.gradient.StopPress)
local RampPress = require(script.Parent.gradient.RampPress)
local EmptySpace = require(script.Parent.gradient.EmptySpace)
local Applying = require(script.Parent.gradient.Applying)
local Placement = require(script.Parent.gradient.Placement)
local Rendering = require(script.Parent.gradient.Rendering)
local Interface = require(script.Parent.gradient.Interface)

local View = {}

function View.new(
	parent: Frame,
	overlay: Frame,
	input: Input.Input,
	scope: Scope.Scope,
	pluginInstance: Plugin,
	getSession: () -> Session.Session?,
	perform: (Commands.Command) -> boolean,
	crossing: () -> boolean,
	snap: () -> number?,
	hint: ((TextButton, string, Scope.Scope?) -> ())?,
	palettePort: Palette.Port?,
	layoutPort: Layout.Port?,
	rampPort: RampResize.Port?,
	pickerRectangle: Picker.RectanglePort?,
	axisColor: () -> Color3
)
	local editor = Context.new({
		parent = parent,
		overlay = overlay,
		input = input,
		scope = scope,
		pluginInstance = pluginInstance,
		getSession = getSession,
		perform = perform,
		crossing = crossing,
		snap = snap,
		hint = hint,
		palettePort = palettePort,
		layoutPort = layoutPort,
		rampPort = rampPort,
		pickerRectangle = pickerRectangle,
		axisColor = axisColor,
	})

	-- The gradient and its fields
	Ramp.create(editor)
	Ramp.createAxis(editor)
	PickerLink.create(editor)
	Fields.create(editor)
	StopActions.create(editor)
	TimeField.createDrafts(editor)
	TimeField.create(editor)

	-- Gestures
	Brightness.create(editor)
	StopPress.create(editor)
	RampPress.create(editor)
	EmptySpace.create(editor)

	-- Writing and drawing
	Applying.create(editor)
	Placement.create(editor)
	Rendering.create(editor)
	return Interface.create(editor)
end

return View
