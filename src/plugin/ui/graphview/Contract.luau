--!strict
-- What the graph of one value over the life of a particle holds and can do.
local ValueRange = require(script.Parent.Parent.Parent.Shared.ValueRange)
local Types = require(script.Parent.Parent.Parent.Shared.Types)
local Stats = require(script.Parent.Parent.Parent.Shared.curves.CurveStats)
local Session = require(script.Parent.Parent.Parent.editor.EditorSession)
local Scope = require(script.Parent.Parent.Scope)
local Input = require(script.Parent.Parent.InputAdapter)
local Viewport = require(script.Parent.Parent.Viewport)
local Styles = require(script.Parent.Parent.GraphStyle)
local Markers = require(script.Parent.Parent.GraphMarkers)
local Geometry = require(script.Parent.Parent.GraphGeometry)
local GeometryWork = require(script.Parent.Parent.GeometryWork)
local Renderer = require(script.Parent.Parent.PathRenderer)
local KeyLevelGuide = require(script.Parent.Parent.KeyLevelGuide)
local Bump = require(script.Parent.Parent.LimitFeedback)
local EnvelopeConstraint = require(script.Parent.Parent.Parent.editor.EnvelopeConstraint)
local HandleTips = require(script.Parent.Parent.HandleTips)
local EnvelopeWhisker = require(script.Parent.Parent.EnvelopeWhisker)

export type GridItem = { line: Frame, label: TextLabel }

export type Extent = { bottom: number, top: number }

export type Graph = {
	root: Frame,
	canvas: Frame,
	plot: Frame,
	captureSize: Vector2?,
	edgeMarker: Frame,
	edgeBadge: Frame,
	edgeLabel: TextLabel,
	input: Input.Input,
	scope: Scope.Scope,
	newKeyOptions: (() -> (Types.NewKeyShape, boolean))?,
	session: Session.Session?,
	bounds: Viewport.Bounds,
	viewProperty: string?,
	style: Styles.Style,
	markers: { Frame },
	markerVisuals: { Frame },
	limitVisual: GuiObject?,
	markerStrokes: { UIStroke },
	markerPainter: Markers.Controller?,
	hoveredId: string?,
	renderer: Renderer.Renderer,
	xGrid: { GridItem },
	yGrid: { GridItem },
	minor: { Frame },
	guide: { Frame },
	gridDirty: boolean,
	gridRoot: Vector2?,
	gridPlot: Vector2?,
	drawing: boolean,
	classicGrid: any,
	classicGridUnavailable: boolean,
	handles: { Frame },
	handleLines: { Frame },
	envelopeWhiskers: { EnvelopeWhisker.Controller },
	handleVisuals: { Frame },
	handleTips: HandleTips.Controller?,
	bump: Bump.Controller,
	levelGuide: typeof(KeyLevelGuide.new(nil :: any)),
	extraLevelGuides: { typeof(KeyLevelGuide.new(nil :: any)) },
	mouseSettings: { [string]: string }?,
	bumpAtLimits: boolean,
	lastConstraint: EnvelopeConstraint.Result?,
	lastConstraintWork: boolean,
	pendingBounds: { owner: Session.Session, epoch: number, bounds: Viewport.Bounds }?,
	pendingLimit: {
		owner: Session.Session,
		epoch: number,
		document: Types.Document,
		ids: { [string]: boolean },
		delta: number,
		increasing: boolean,
		visual: GuiObject?,
	}?,
	handleData: {
		{
			kind: string,
			t: number,
			value: number,
			side: string,
			slope: number?,
			displaced: boolean?,
		}
	},
	box: Frame,
	snap: boolean,
	snapStep: number,
	lineValue: number?,
	crossing: boolean,
	autoFit: boolean,
	autoShrink: boolean,
	edgeBehavior: string,
	growSpeed: number,
	gestureView: Viewport.Bounds?,
	keyDrag: boolean,
	dragValues: boolean,
	pendingPulse: { owner: Session.Session, documentId: string, ids: { [string]: boolean } }?,
	dragId: string?,
	tangentDisplay: { keyId: string, side: string, length: number }?,
	badges: { TextLabel },
	badgeLayoutKey: string,
	badgeExtent: Vector2,
	lastClick: number,
	lastPoint: Vector2,
	lastPicked: string?,
	lastPickAt: number,
	lastPickPoint: Vector2,
	prepared: number,
	onEnd: ((boolean?) -> ())?,
	onMenu: ((Vector2, InputObject) -> ())?,
	geometry: Geometry.Result?,
	geometrySource: Types.ValueSource?,
	geometryNative: Types.NativeSnapshot?,
	geometryBounds: Viewport.Bounds?,
	geometrySize: Vector2,
	geometryRevision: number,
	geometryKeep: boolean?,
	rangeGestureSource: Types.ValueSource?,
	rangeBaseline: { ValueRange.Contact }?,
	rangeBump: boolean?,
	geometryWork: {
		worker: GeometryWork.Work,
		epoch: number,
		source: Types.ValueSource?,
		native: Types.NativeSnapshot?,
		bounds: Viewport.Bounds,
		size: Vector2,
		revision: number,
		keep: boolean?,
		owner: Session.Session?,
	}?,
	paintStyle: Styles.Style?,
	editBefore: Stats.Extent?,
	editFocus: Extent?,

	-- What it can do.
	wheel: (self: Graph, event: InputObject) -> (),
	zoomAt: (self: Graph, direction: number, point: Vector2) -> boolean,
	beginPointer: (
		self: Graph,
		event: InputObject,
		move: (Vector2, Vector2, number) -> (),
		finish: (boolean) -> (),
		unclamped: boolean?,
		releaseWhen: (() -> boolean)?,
		continuous: boolean?
	) -> (),
	snapping: (self: Graph) -> boolean,
	fixedTime: (self: Graph) -> boolean,
	panFrom: (self: Graph, fixed: Viewport.Bounds, size: Vector2, delta: Vector2) -> (),
	setSession: (self: Graph, session: Session.Session?, picking: boolean?, restored: Viewport.Bounds?) -> (),
	setStyle: (self: Graph, style: Styles.Style) -> (),
	stopFeedback: (self: Graph) -> (),
	focusExtent: (self: Graph, ids: { [string]: boolean }) -> Extent?,
	captureEdit: (self: Graph) -> (),
	fit: (self: Graph, selectionOnly: boolean, expandOnly: boolean?) -> (),
	refitEdges: (self: Graph) -> boolean,
	prepare: (self: Graph, count: number) -> (),
	grid: (self: Graph) -> (),
	sizeChanged: (self: Graph) -> boolean,
	shown: (self: Graph) -> boolean,
	render: (self: Graph) -> (),
	cancelGeometry: (self: Graph) -> (),
	indicateLimit: (
		self: Graph,
		doc: Types.Document,
		ids: { [string]: boolean },
		channel: string,
		delta: number,
		increasing: boolean,
		_visual: GuiObject?
	) -> (),
	setHovered: (self: Graph, id: string?) -> (),
	deleteHovered: (self: Graph, point: Vector2) -> (),
	deleteSelected: (self: Graph) -> boolean,
	endGesture: (self: Graph, cancel: boolean) -> (),
	beginEditGesture: (self: Graph) -> boolean,
	rangeFeedback: (self: Graph, contacts: { ValueRange.Contact }?) -> (),
	lineTime: (self: Graph, point: Vector2, radius: number) -> number?,
	valueStep: (self: Graph, bounds: Viewport.Bounds, size: Vector2) -> number,
	hoverPoint: (self: Graph, point: Vector2) -> (),
	insertAt: (self: Graph, point: Vector2, radius: number, hold: boolean?) -> (boolean, Types.Key?),
	press: (self: Graph, event: InputObject) -> (),
}

-- Where and on what a press began. The view must not change while the mouse is held.
export type Press = {
	session: Session.Session,
	point: Vector2,
	value: Types.ScalarCurve,
	bounds: Viewport.Bounds,
	size: Vector2,
	timeStep: number,
	valueStep: number,
}

return nil
