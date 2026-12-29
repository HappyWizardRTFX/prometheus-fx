--!strict
-- The graph of one value over the life of a particle. Its parts are in the folder graphview.
local Types = require(script.Parent.Parent.Shared.Types)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Styles = require(script.Parent.GraphStyle)
local Renderer = require(script.Parent.PathRenderer)
local Preferences = require(script.Parent.Parent.editor.Preferences)
local KeyLevelGuide = require(script.Parent.KeyLevelGuide)
local Bump = require(script.Parent.LimitFeedback)
local Building = require(script.Parent.graphview.Building)
local Contract = require(script.Parent.graphview.Contract)
local Helpers = require(script.Parent.graphview.Helpers)
local Viewing = require(script.Parent.graphview.Viewing)
local Grid = require(script.Parent.graphview.Grid)
local Rendering = require(script.Parent.graphview.Rendering)
local Limits = require(script.Parent.graphview.Limits)
local Editing = require(script.Parent.graphview.Editing)
local Pressing = require(script.Parent.graphview.Pressing)

local Graph = {}

Graph.__index = Graph

export type Graph = Contract.Graph

function Graph.new(
	parent: Frame,
	input: Input.Input,
	scope: Scope.Scope,
	newKeyOptions: (() -> (Types.NewKeyShape, boolean))?
): Contract.Graph
	local frames = Building.frames(parent)
	local canvas, plot = frames.canvas, frames.plot
	local self: Contract.Graph = setmetatable({
		root = frames.root,
		canvas = canvas,
		plot = plot,
		captureSize = nil,
		edgeMarker = frames.edgeMarker,
		edgeBadge = frames.edgeBadge,
		edgeLabel = frames.edgeLabel,
		input = input,
		scope = scope,
		session = nil,
		bounds = { left = -0.05, right = 1.05, bottom = -0.2, top = 3.2 },
		style = Styles.A,
		newKeyOptions = newKeyOptions,
		markers = {},
		markerVisuals = {},
		limitVisual = nil,
		markerStrokes = {},
		markerPainter = nil,
		hoveredId = nil,
		renderer = Renderer.new(plot, canvas, Vector2.new(Helpers.plotInset, Helpers.plotInset)),
		xGrid = {},
		yGrid = {},
		minor = {},
		guide = {},
		gridDirty = true,
		gridRoot = nil,
		gridPlot = nil,
		drawing = false,
		classicGrid = nil,
		classicGridUnavailable = false,
		handles = {},
		handleLines = {},
		envelopeWhiskers = {},
		handleVisuals = {},
		handleTips = nil,
		bump = Bump.new(plot),
		levelGuide = KeyLevelGuide.new(plot),
		extraLevelGuides = {},
		bumpAtLimits = true,
		lastConstraint = nil,
		lastConstraintWork = false,
		pendingBounds = nil,
		pendingLimit = nil,
		handleData = {},
		box = frames.box,
		snap = false,
		snapStep = Preferences.snapStepDefault,
		crossing = true,
		autoFit = true,
		autoShrink = true,
		edgeBehavior = "Grow",
		growSpeed = 0.1,
		gestureView = nil,
		keyDrag = false,
		dragValues = false,
		pendingPulse = nil,
		dragId = nil,
		badges = {},
		badgeLayoutKey = "",
		badgeExtent = Vector2.new(58, 20),
		lastClick = 0,
		lastPoint = Vector2.zero,
		lastPicked = nil,
		lastPickAt = 0,
		lastPickPoint = Vector2.zero,
		prepared = 0,
		onEnd = nil,
		onMenu = nil,
		geometry = nil,
		geometrySource = nil,
		geometryBounds = nil,
		geometrySize = Vector2.zero,
		geometryRevision = -1,
		paintStyle = nil,
		editBefore = nil,
		editFocus = nil,
	}, Graph) :: any

	Building.close(self)
	Building.fill(self)
	Building.connect(self)

	return self
end

-- Moves, zooms and fits the visible part of the graph.
Graph.wheel = Viewing.wheel
Graph.zoomAt = Viewing.zoomAt
Graph.beginPointer = Viewing.beginPointer
Graph.fixedTime = Viewing.fixedTime
Graph.panFrom = Viewing.panFrom
Graph.setSession = Viewing.setSession
Graph.setStyle = Viewing.setStyle
Graph.focusExtent = Viewing.focusExtent
Graph.fit = Viewing.fit
Graph.refitEdges = Viewing.refitEdges

-- Adds and deletes points, and begins and ends an edit.
Graph.snapping = Editing.snapping
Graph.captureEdit = Editing.captureEdit
Graph.setHovered = Editing.setHovered
Graph.deleteHovered = Editing.deleteHovered
Graph.deleteSelected = Editing.deleteSelected
Graph.endGesture = Editing.endGesture
Graph.beginEditGesture = Editing.beginEditGesture
Graph.lineTime = Editing.lineTime
Graph.valueStep = Editing.valueStep
Graph.hoverPoint = Editing.hoverPoint
Graph.insertAt = Editing.insertAt

-- Shows that a value has reached its limit.
Graph.stopFeedback = Limits.stopFeedback
Graph.indicateLimit = Limits.indicateLimit
Graph.rangeFeedback = Limits.rangeFeedback

-- Draws the grid and prepares the points.
Graph.prepare = Grid.prepare
Graph.grid = Grid.grid
Graph.sizeChanged = Grid.sizeChanged

-- Draws the curve, its points and its handles.
Graph.shown = Rendering.shown
Graph.render = Rendering.render
Graph.cancelGeometry = Rendering.cancelGeometry

-- What a press on the graph does.
Graph.press = Pressing.press

return Graph
