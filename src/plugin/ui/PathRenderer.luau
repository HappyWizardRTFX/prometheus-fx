--!strict
local PanelScale = require(script.Parent.PanelScale)
local Geometry = require(script.Parent.GraphGeometry)
local Styles = require(script.Parent.GraphStyle)
local Gui = require(script.Parent.Gui)
local Pulse = require(script.Parent.CurvePulse)
local Band = require(script.Parent.EnvelopeBand)

local Renderer = {}
Renderer.__index = Renderer

type CachedControl = { position: Vector2, left: Vector2, right: Vector2 }
type ControlCache = { size: Vector2, values: { CachedControl }, controls: { Path2DControlPoint } }

export type Renderer = typeof(setmetatable(
	{} :: {
		paths: { Path2D },
		outlines: { [number]: Path2D? },
		band: any,
		lastFailure: string?,
		pulseStroke: UIStroke,
		maxPoints: number,
		holds: { Frame },
		parent: Frame,
		heldUsed: number,
		feedback: Pulse.Controller,
		pulseTargets: { Pulse.Target },
		controlCache: { ControlCache },
		controlWrites: number,
		controlAllocations: number,
		profileRender: (({ [string]: number }) -> ())?,
	},
	Renderer
))

function Renderer.new(parent: Frame, clip: Frame?, plotInset: Vector2?): Renderer
	local first = Instance.new("Path2D")
	local maximum = math.max(2, first:GetMaxControlPoints())
	local paths = { first }

	-- At most nine domain/color runs, plus chunk boundaries. Prepare once.
	for _ = 2, math.ceil(4096 / (maximum - 1)) + 12 do
		table.insert(paths, Instance.new("Path2D"))
	end

	for _, path in paths do
		path.Name = "CurvePath"
		path.Visible = false
		path.Parent = parent
	end

	local palette =
		Gui.frame(parent, { Name = "FeedbackPalette", Visible = false, BackgroundTransparency = 1 })

	local self = setmetatable({
		paths = paths,
		outlines = {},
		band = Band.new(clip or parent, plotInset),
		lastFailure = nil,
		pulseStroke = Gui.stroke(palette, Gui.tint("selectedStroke", Gui.colors.accent)),
		maxPoints = maximum,
		holds = {},
		parent = parent,
		heldUsed = 0,
		feedback = Pulse.new(parent),
		pulseTargets = {},
		controlCache = {},
		controlWrites = 0,
		controlAllocations = 0,
	}, Renderer)

	parent.Destroying:Connect(function()
		self:close()
	end)

	return self
end

function Renderer.close(self: Renderer)
	self.band.close()
	self.feedback.stop()
end

function Renderer.pulseColor(self: Renderer, style: Styles.Style): Color3
	Gui.paint(
		self.pulseStroke,
		"Color",
		if style.classic then style.selected else Gui.tint("selectedStroke", Gui.colors.accent)
	)

	return self.pulseStroke.Color
end

function Renderer.prepare(self: Renderer, count: number)
	while #self.holds < count * 6 + 18 do
		table.insert(
			self.holds,
			Gui.frame(self.parent, {
				Name = "HeldValue",
				BackgroundTransparency = 1,
				Visible = false,
				ZIndex = 5,
				AnchorPoint = Vector2.new(0.5, 0.5),
			})
		)
	end
end

function Renderer.render(
	self: Renderer,
	geometry: Geometry.Result,
	style: Styles.Style,
	viewportSize: Vector2?
)
	local profile = self.profileRender
	local phaseStarted = if profile then os.clock() else 0

	local phases: { [string]: number }? = if profile
		then { dimensionsMs = 0, cacheMs = 0, uploadMs = 0, styleMs = 0, hideMs = 0, holdsMs = 0 }
		else nil

	-- GraphView already captured the size used for markers and geometry before
	-- their writes. Reuse that same viewport instead of resolving layout again.
	local viewport = viewportSize or PanelScale.logicalSize(self.parent)
	local filled, fillProblem = self.band.render(geometry, viewport, style)
	self.lastFailure = if filled then nil else fillProblem

	local activeOutlines: { [number]: boolean } = {}
	local width, height = math.max(1, viewport.X), math.max(1, viewport.Y)
	local size = Vector2.new(width, height)

	local function point(x: number, y: number): UDim2
		-- UDim offsets are integral; scales retain fractional control geometry.
		return UDim2.fromScale(x / width, y / height)
	end

	local used = 0

	if phases then
		phases.dimensionsMs = (os.clock() - phaseStarted) * 1000
	end

	for _, run in geometry.runs do
		local start = 1
		while start < #run.points do
			used += 1
			if used > #self.paths then
				local created = Instance.new("Path2D")
				created.Name, created.Visible, created.Parent = "CurvePath", false, self.parent
				table.insert(self.paths, created)
			end

			local path = self.paths[used]
			local cacheStarted = if phases then os.clock() else 0
			local finish = math.min(#run.points, start + self.maxPoints - 1)

			if used > #self.controlCache then
				table.insert(self.controlCache, { size = size, values = {}, controls = {} })
			end

			local cache = self.controlCache[used]
			local count = finish - start + 1
			local resized = cache.size ~= size
			local changed = resized or #cache.controls ~= count

			for i = start, finish do
				local position = run.points[i]
				local left, right = run.left[i], run.right[i]
				local index = i - start + 1
				local previous = cache.values[index]
				if
					resized
					or not previous
					or previous.position ~= position
					or previous.left ~= left
					or previous.right ~= right
				then
					cache.controls[index] = Path2DControlPoint.new(
						point(position.X, position.Y),
						point(left.X, left.Y),
						point(right.X, right.Y)
					)

					cache.values[index] = { position = position, left = left, right = right }
					self.controlAllocations += 1
					changed = true
				end
			end

			for i = #cache.controls, count + 1, -1 do
				cache.controls[i], cache.values[i] = nil, nil
			end

			cache.size = size

			if phases then
				phases.cacheMs += (os.clock() - cacheStarted) * 1000
				phaseStarted = os.clock()
			end

			if changed then
				path:SetControlPoints(cache.controls)
				self.controlWrites += 1
			end

			if phases then
				phases.uploadMs += (os.clock() - phaseStarted) * 1000
				phaseStarted = os.clock()
			end

			path.Color3 = if run.kind == "center"
				then (if run.outside then style.continuation else style.curve)
				else (if run.outside then style.continuationEnvelope else style.envelope)
			path.Thickness = if run.kind == "center" then style.thickness else 1
			path.ZIndex = if style.classic
				then (if run.kind == "center" then 3 else 5)
				else (if run.kind == "center" then 4 else 3)

			if style.classic and run.kind == "center" then
				local outline: Path2D? = self.outlines[used]
				local created = outline == nil

				if not outline then
					local fresh = Instance.new("Path2D")
					fresh.Name, fresh.Parent = "ClassicCurveOutline", self.parent
					self.outlines[used], outline = fresh, fresh
				end

				local edge = assert(outline, "Classic curve outline is missing")

				if changed or created then
					edge:SetControlPoints(cache.controls)
				end

				edge.Color3, edge.Thickness, edge.ZIndex, edge.Visible =
					style.outline or style.curve, style.outlineThickness or style.thickness, 2, true

				activeOutlines[used] = true
			end

			path.Visible = true

			if phases then
				phases.styleMs += (os.clock() - phaseStarted) * 1000
			end

			start = finish
		end
	end

	if phases then
		phaseStarted = os.clock()
	end

	for i = used + 1, #self.paths do
		self.paths[i].Visible = false
	end

	for index, outline in self.outlines do
		if outline and not activeOutlines[index] then
			outline.Visible = false
		end
	end

	if phases then
		phases.hideMs = (os.clock() - phaseStarted) * 1000
		phaseStarted = os.clock()
	end

	local count = if geometry.holds then #geometry.holds else 0
	if count > #self.holds then
		self:prepare(math.ceil(count / 6))
	end

	for i = 1, math.max(count, self.heldUsed) do
		local strip = self.holds[i]
		if not strip then
			break
		end

		local hold = if geometry.holds then geometry.holds[i] else nil
		strip.Visible = hold ~= nil

		if hold then
			local delta = hold.b - hold.a
			strip.Position = point((hold.a.X + hold.b.X) / 2, (hold.a.Y + hold.b.Y) / 2)
			local center = hold.kind == nil or hold.kind == "center"
			strip.Size = point(delta.Magnitude, if center then style.thickness else 1)
			strip.Rotation = math.deg(math.atan2(delta.Y, delta.X))
			strip.BackgroundTransparency = 0
			strip.BackgroundColor3 = if center
				then (if hold.outside then style.continuation else style.curve)
				else (if hold.outside then style.continuationEnvelope else style.envelope)
			strip.ZIndex = if style.classic then (if center then 3 else 5) else (if center then 4 else 3)
			local outline = strip:FindFirstChild("ClassicOutline") :: Frame?

			if style.classic and center then
				if not outline then
					outline = Gui.frame(strip, {
						Name = "ClassicOutline",
						Position = UDim2.fromScale(0.5, 0.5),
						AnchorPoint = Vector2.new(0.5, 0.5),
						ZIndex = 2,
						Interactable = false,
					})
				end

				local edge = assert(outline, "Classic held-value outline is missing")
				edge.Visible, edge.Size, edge.BackgroundColor3 =
					true,
					UDim2.fromScale(1, (style.outlineThickness or 2.6) / style.thickness),
					style.outline or style.curve
			elseif outline then
				outline.Visible = false
			end
		end
	end

	self.heldUsed = count

	if phases and profile then
		phases.holdsMs = (os.clock() - phaseStarted) * 1000
		phases.paths = used
		profile(phases)
	end
end

function Renderer.pulse(self: Renderer, style: Styles.Style, ids: { [string]: boolean })
	self.feedback.start(ids, self:pulseColor(style))
end

return Renderer
