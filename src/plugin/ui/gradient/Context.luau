--!strict
-- Everything the parts of the gradient editor share. View.new creates one
-- Context and passes it to each part in turn. A part adds what later parts need.
--
-- Read a field when you need it. Some fields change while the editor is open, and a
-- copy kept in a local variable would go stale.
local Commands = require(script.Parent.Parent.Parent.editor.Commands)
local Draft = require(script.Parent.Parent.TextDraft)
local Input = require(script.Parent.Parent.InputAdapter)
local Layout = require(script.Parent.Parent.Parent.editor.PresetLayout)
local Palette = require(script.Parent.Parent.SavedColorPalette)
local Picker = require(script.Parent.Parent.ColorPicker)
local RampResize = require(script.Parent.Parent.ColorRampResize)
local Scope = require(script.Parent.Parent.Scope)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Shelf = require(script.Parent.Parent.ColorPresetShelf)
local StopStrip = require(script.Parent.Parent.ColorStopStrip)
local Types = require(script.Parent.Parent.Parent.Shared.Types)

local Context = {}

-- What View.new received.
export type Ports = {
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
	axisColor: () -> Color3,
}

export type Context = Ports & {
	-- The gradient itself, its border and the time axis.
	root: Frame,
	contentExtra: number,
	fitColor: () -> (),
	rampInset: number,
	defaultBottom: number,
	defaultPosition: UDim2,
	defaultSize: UDim2,
	stopTop: number,
	inspectorTop: number,
	rampLayout: any,
	ramp: Frame,
	stopLayer: Frame,
	stopStrip: typeof(StopStrip.new(nil :: any, nil :: any, nil :: any)),
	timeLabels: { TextLabel },
	defaultTick: (t: number) -> UDim2,
	axisInk: Color3,
	markers: { TextButton },
	markerPaint: { (boolean?, string?) -> () },
	stopColors: { Color3 },
	paintedSource: Types.ValueSource?,
	segments: { { frame: Frame, gradient: UIGradient, left: Color3?, right: Color3? } },
	render: () -> (),
	commitFields: () -> boolean,
	closeShelf: () -> (),
	actionGeneration: () -> number,

	-- Connects the color picker to the selected stop.
	pickerOwner: Session.Session?,
	pickerEpoch: number,
	pickerToken: string?,
	lastPickerColor: Color3?,
	picker: typeof(Picker.new(
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any
	)),
	settlePickerHistory: () -> boolean,
	syncPickerHistory: () -> (),
	openPicker: () -> (),

	-- The fields of the selected stop: time, color and Remove.
	time: TextBox,
	hex: TextBox,
	timeLabel: TextLabel,
	colorLabel: TextLabel,
	swatch: TextButton,
	chip: Frame,
	stopTitle: TextLabel,
	selectedHint: TextLabel,
	remove: TextButton,
	removeOutline: Frame,
	removeMinus: Frame,

	-- What the buttons of the selected stop do.
	active: () -> (Session.Session?, Types.Key?),
	context: () -> Draft.Context?,
	swatchAction: any,
	deleteAction: any,

	-- Typing and dragging the time of a stop.
	timeDraft: any,
	hexDraft: any,
	timeOwner: Session.Session?,
	timeToken: string?,
	timeKey: string?,
	fieldStrokeColor: any,
	timeNumeric: any,

	-- Changes how bright a stop is by dragging.
	previousId: string?,
	brightness: (target: GuiObject, marker: TextButton?) -> (),

	-- Pressing and dragging a stop.
	renderedSession: Session.Session?,
	selectFirst: boolean,
	deleteSelectedStops: (s: Session.Session) -> boolean,
	press: (marker: TextButton, event: InputObject) -> (),

	-- Pressing an empty place of the gradient.
	pressRamp: (event: InputObject) -> (),

	-- Pressing next to the gradient clears the selection.
	deferEmptySpacePress: (zone: GuiObject, event: InputObject, checkControls: boolean) -> (),

	-- Writes typed values and gradients from the shelf.
	message: TextLabel,
	apply: (points: { Types.ColorPoint }) -> boolean,
	shelf: typeof(Shelf.new(
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any,
		nil :: any
	)),

	-- Places the fields and the stops.
	fitInspector: () -> (),
	renderStops: (keys: { Types.Key }, session: Session.Session, width: number?) -> (),
}

function Context.new(ports: Ports): Context
	-- The parts fill in the other fields in the order View.new calls them.
	return table.clone(ports) :: any
end

return Context
