--!strict
local PanelScale = require(script.Parent.PanelScale)
local Gui = require(script.Parent.Gui)
local Theme = require(script.Parent.ThemeRegistry)
local Icons = require(script.Parent.Icons)
local Scope = require(script.Parent.Scope)
local Input = require(script.Parent.InputAdapter)
local Binding = require(script.Parent.Parent.studio.SpawnBinding)
local Schema = require(script.Parent.Parent.Runtime.Schema)
local Timing = require(script.Parent.Parent.studio.SpawnTiming)
local Format = require(script.Parent.Parent.editor.NumberFormat)
local T = require(script.Parent.DesignTokens).colors
local Drawing = require(script.Parent.TimelineDrawing)

local Strip = {}
local rightMargin = 6

local function maximum(value: Schema.Value): number
	return if value.kind == "Between"
		then value.max
		else if value.kind == "Either" then math.max(value.a, value.b) else value.a
end

local function sample(count: number, visit: (number) -> ())
	local stride = math.max(1, math.ceil(count / 16))
	for i = 0, count - 1, stride do
		visit(i)
	end
end

function Strip.new(
	parent: Instance,
	scope: Scope.Scope,
	binding: Binding.Binding,
	hint: (TextButton, string, Scope.Scope?) -> (),
	input: Input.Input?
)
	local root = Gui.frame(parent, {
		Name = "TimelineStrip",
		Size = UDim2.new(1, 0, 0, 58),
		BackgroundColor3 = Gui.tint("timelineBg", T.timelineBg),
		ClipsDescendants = true,
	})
	Gui.corner(root, 5)

	local picture =
		Gui.frame(root, { Name = "Schedule", Size = UDim2.fromScale(1, 1), BackgroundTransparency = 1 })

	local streamIcon, burstIcon =
		Icons.mount(root, "ModeStream", Gui.colors.muted, 14),
		Icons.mount(root, "ModeBurst", Gui.colors.curve, 14)
	streamIcon.Position, burstIcon.Position = UDim2.fromOffset(11, 13), UDim2.fromOffset(11, 29.5)

	local axisStart = 34
	local playhead = Gui.frame(root, {
		Name = "Playhead",
		AnchorPoint = Vector2.new(0.5, 0),
		Position = UDim2.fromOffset(axisStart, 4),
		Size = UDim2.fromOffset(1, 38),
		BackgroundColor3 = Gui.colors.white,
		Visible = false,
		ZIndex = 3,
	})
	local pointer = Icons.mount(playhead, "Playhead", Gui.colors.white, 24)
	pointer.Position = UDim2.fromScale(0.5, 0)

	local span = 1
	local function x(time: number, width: number?): number
		return axisStart
			+ math.clamp(time / span, 0, 1)
				* math.max(0, (width or PanelScale.logicalSize(root).X) - axisStart - rightMargin)
	end

	local candidates: { { point: Vector2, index: number } } = {}
	local function selectAt(point: Vector2): boolean
		local closest: { point: Vector2, index: number }? = nil
		local distance = math.huge

		for _, candidate in candidates do
			local d = point - candidate.point
			if math.abs(d.X) <= 10 and math.abs(d.Y) <= 10 and d.Magnitude < distance then
				closest, distance = candidate, d.Magnitude
			end
		end

		if closest then
			binding:selectTrack(closest.index, true)
			return true
		end

		return false
	end

	local Registry = require(script.Parent.Parent.editor.CommandRegistry)

	local registry = Registry.of(root)
	if registry then
		for i = 1, 8 do
			registry:register({
				id = "Emitter.OpenBurst." .. i,
				title = "Burst " .. i,
				group = "Emitter",
				kind = "action",

				poll = function(ctx)
					if ctx.module ~= "Emitter" then
						return false, "Open the Emitter tab first."
					end

					local valid = not binding.closed
						and binding.config ~= nil
						and binding.config.bursts[i] ~= nil

					return valid, if valid then nil else "Burst " .. i
				end,

				run = function()
					binding:selectTrack(i, true)
					return true
				end,
			})
		end
	end

	local lastKey = ""
	local renders = 0
	local drawing = Drawing.new(picture, scope, hint)

	-- Two or more bursts get one lane each (TL1); 0-1 burst keeps the original geometry.
	-- P500: each extra Stream adds one 12 px lane under Stream 1.
	local STREAM_PITCH = 12
	local geometry = { height = 58, axis = 42, bar = 8, lanes = false, pitch = 0, top = 0, shift = 0 }

	local function layoutFor(c: Schema.ConfigV2?)
		local n = if c then #c.bursts else 0
		local shift = (if c and c.moreStreams then #c.moreStreams else 0) * STREAM_PITCH

		if n < 2 then
			return {
				height = 58 + shift,
				axis = 42 + shift,
				bar = 8,
				lanes = false,
				pitch = 0,
				top = 0,
				shift = shift,
			}
		end

		local pitch = if n <= 4 then 12 else 8
		local streamHeight = if c and c.stream then 14 + shift else 0
		local axis = 4 + streamHeight + n * pitch + 2

		return {
			height = axis + 16,
			axis = axis,
			bar = 6,
			lanes = true,
			pitch = pitch,
			top = 4 + streamHeight,
			shift = shift,
		}
	end

	local function render()
		local key = tostring(binding.epoch)
			.. ":"
			.. tostring(binding.revision)
			.. ":"
			.. tostring(binding.commitRevision)
			.. ":"
			.. tostring(PanelScale.logicalSize(root).X)
			.. ":"
			.. tostring(PanelScale.scaleOf(root))
			.. ":"
			.. tostring(binding.expandedId)

		if key == lastKey then
			return
		end

		lastKey, renders = key, renders + 1
		table.clear(candidates)
		local c = binding.config
		local trackIds = { tostring(binding.epoch) }

		if c then
			for i in c.bursts do
				table.insert(trackIds, binding:trackId(i) or tostring(i))
			end

			for n = 2, (if c.moreStreams then #c.moreStreams else 0) + 1 do
				table.insert(trackIds, binding:trackId("stream" .. n) or ("stream" .. n))
			end
		end

		drawing.begin(table.concat(trackIds, "/"))
		geometry = layoutFor(c)
		root.Size = UDim2.new(1, 0, 0, geometry.height)

		-- Keep both edges an integer number of native pixels apart at fractional panel zoom.
		local pixels = math.max(1, math.round(PanelScale.scaleOf(root)))
		playhead.Size = UDim2.new(PanelScale.pixelFraction(root, pixels).X, 0, 0, geometry.axis - 4)
		streamIcon.Visible = not geometry.lanes or (c ~= nil and c.stream ~= nil)
		burstIcon.Visible = not geometry.lanes
		streamIcon.Position = UDim2.fromOffset(11, if geometry.lanes then 11 else 13)
		burstIcon.Position = UDim2.fromOffset(11, 29.5 + geometry.shift)

		if not c then
			playhead.Visible = false
			drawing.finish()
			return
		end

		local width = PanelScale.logicalSize(root).X
		local compact = width < 145
		axisStart = if compact then 30 else 34

		local timing = Timing.calculateV2(c, binding.lifetime)
		local finite = timing.visibleEnd ~= nil and timing.visibleEnd < math.huge
		local lastStart = if c.stream then c.stream.start else 0

		for _, extra in c.moreStreams or {} :: { Schema.Stream } do
			lastStart = math.max(lastStart, extra.start)
		end

		for _, b in c.bursts do
			lastStart = math.max(lastStart, b.start)
		end

		span = math.max(
			0.05,
			if finite
				then timing.visibleEnd :: number
				else if not timing.infiniteSchedule
					then timing.scheduleMax
					else math.max(10, lastStart + 5)
		)

		local function rect(
			name: string,
			from: number,
			to: number,
			y: number,
			height: number,
			color: Color3 | Theme.ColorRef,
			alpha: number
		): Frame
			return drawing.frame(picture, {
				Name = name,
				Position = UDim2.fromOffset(x(from), y),
				Size = UDim2.fromOffset(math.max(0, x(to) - x(from)), height),
				BackgroundColor3 = color,
				BackgroundTransparency = alpha,
			})
		end

		local function tail(
			from: number,
			to: number,
			y: number,
			height: number,
			color: Color3 | Theme.ColorRef,
			muted: boolean
		)
			if to <= from or from >= span then
				return
			end

			local bar = rect("ParticleTail", from, to, y, height, color, 0)
			drawing.gradient(bar, if muted then 0.835 else 0.45, 1)
		end

		drawing.frame(picture, {
			Name = "Axis",
			Position = UDim2.fromOffset(axisStart, geometry.axis),
			Size = UDim2.fromOffset(x(span) - axisStart, 1),
			BackgroundColor3 = Gui.tint("chipStroke", T.chipStroke),
		})

		local streamList: { Schema.Stream } = {}

		if c.stream then
			table.insert(streamList, c.stream)

			for _, extra in c.moreStreams or {} :: { Schema.Stream } do
				table.insert(streamList, extra)
			end
		end

		-- Draws the time windows of one Stream.
		local function drawStream(lane: number, stream: Schema.Stream)
			local laneOffset = (lane - 1) * STREAM_PITCH
			local track = if lane == 1 then "stream" else "stream" .. lane
			local muted = binding:isMuted(track)

			local count = if stream.start >= span
				then 0
				else if stream.mode == "Repeat"
					then math.min(
						if stream.endless then math.huge else stream.times,
						math.ceil((span - stream.start) / (stream.on + stream.pause))
					)
					else 1

			sample(count, function(i)
				local start = stream.start
					+ (if stream.mode == "Repeat" then i * (stream.on + stream.pause) else 0)

				local ending = if stream.mode == "Forever"
					then span
					else start + (if stream.mode == "Once" then stream.forTime else stream.on)

				local bar = rect(
					if lane == 1 then "StreamWindow" else "StreamWindow" .. lane,
					start,
					ending,
					geometry.bar + laneOffset,
					10,
					Gui.tint("accent", Gui.colors.accent, nil, true),
					if muted then 0.745 else 0.15
				)
				drawing.corner(bar, 2)
			end)

			local streamEnd = if lane == 1 and #streamList == 1
				then timing.streamEnd
				elseif stream.mode == "Once" then stream.start + stream.forTime
				elseif stream.mode == "Repeat" and not stream.endless then stream.start
					+ stream.times * stream.on
					+ (stream.times - 1) * stream.pause
				else math.huge

			if streamEnd < math.huge then
				tail(
					streamEnd,
					streamEnd + timing.lifeMax,
					geometry.bar + 2 + laneOffset,
					6,
					Gui.tint("accent", Gui.colors.accent, nil, true),
					muted
				)
			end
		end

		for lane, stream in streamList do
			drawStream(lane, stream)
		end

		local expandedLane: number? = nil

		for i in c.bursts do
			if geometry.lanes and binding.expandedId ~= nil and binding:trackId(i) == binding.expandedId then
				expandedLane = i
			end
		end

		-- Draws the marks of one Burst.
		local function drawBurst(i: number, burst: Schema.BurstV2)
			local count = if burst.start >= span
				then 0
				else if burst.mode == "Once"
					then 1
					else math.min(
						if burst.mode == "Repeat" then burst.times else math.huge,
						math.ceil((span - burst.start) / burst.every)
					)

			local muted = binding:isMuted(i)
			local ending = burst.start + (math.max(0, count - 1)) * burst.every

			local laneY = if geometry.lanes
				then geometry.top + (i - 0.5) * geometry.pitch
				else 29 + geometry.shift

			local tailHeight = if not geometry.lanes then 5 elseif geometry.pitch >= 12 then 3 else 2

			local function open(event: InputObject?)
				if input and event and event.UserInputType == Enum.UserInputType.MouseButton1 then
					selectAt(input:position(picture))
				else
					binding:selectTrack(i, true)
				end
			end

			if geometry.lanes then
				if expandedLane == i then
					drawing.frame(picture, {
						Name = "BurstLaneBand",
						Position = UDim2.fromOffset(0, geometry.top + (i - 1) * geometry.pitch),
						Size = UDim2.new(1, 0, 0, geometry.pitch),
						BackgroundColor3 = Gui.tint("curve", Gui.colors.curve),
						BackgroundTransparency = 0.88,
					})
				end

				local number = drawing.button(picture, tostring(i), {
					Name = "BurstLane" .. tostring(i),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromOffset(11, laneY),
					Size = UDim2.fromOffset(20, 20),
					BackgroundTransparency = 1,
					AutoButtonColor = false,
					Font = Enum.Font.GothamBold,
					TextSize = if geometry.pitch >= 12 then 9 else 8,
					TextColor3 = if expandedLane == i then Gui.colors.white else Gui.colors.curve,
					TextTransparency = if muted then 0.6 else 0,
					ZIndex = 2,
				})

				number:SetAttribute("PFXTransparentTarget", true)
				number:SetAttribute("PFXCoordinateCanvas", "Timeline")
				table.insert(candidates, { point = Vector2.new(11, laneY), index = i })
				number:SetAttribute("BurstIndex", i)
				Registry.tag(number, "Emitter.OpenBurst." .. i)
				drawing.bind(number, open, "Burst " .. tostring(i) .. ". Click to open its card.")
			end

			if count > 0 then
				tail(
					burst.start,
					ending + timing.lifeMax,
					laneY - tailHeight / 2,
					tailHeight,
					Gui.colors.curve,
					muted
				)
			end

			sample(count, function(n)
				local time = burst.start + n * burst.every
				local hit = drawing.button(picture, "", {
					Name = "Burst" .. tostring(i),
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromOffset(x(time), laneY),
					Size = UDim2.fromOffset(20, 20),
					BackgroundTransparency = 1,
					AutoButtonColor = false,
					ZIndex = 2,
				})
				hit:SetAttribute("PFXTransparentTarget", true)
				hit:SetAttribute("PFXCoordinateCanvas", "Timeline")

				table.insert(candidates, { point = Vector2.new(x(time), laneY), index = i })
				hit:SetAttribute("BurstIndex", i)
				local diameter = math.clamp(6 + 2 * math.log10(maximum(burst.count) + 1), 6, 12)

				if geometry.lanes then
					diameter = math.min(diameter, geometry.pitch - 1)
				end

				local dot = drawing.frame(hit, {
					Name = "Dot",
					AnchorPoint = Vector2.new(0.5, 0.5),
					Position = UDim2.fromScale(0.5, 0.5),
					Size = UDim2.fromOffset(diameter, diameter),
					BackgroundColor3 = Gui.tint("curve", Gui.colors.curve),
					BackgroundTransparency = if muted then 0.7 else 0,
				})
				drawing.corner(dot, diameter)

				Registry.tag(hit, "Emitter.OpenBurst." .. i)
				drawing.bind(hit, open)
			end)
		end

		for i, burst in c.bursts do
			drawBurst(i, burst)
		end

		local step = 1

		if span > 10 then
			step = 10 ^ math.floor(math.log10(span / 8))

			for _, factor in { 1, 2, 5, 10 } do
				if span / (step * factor) <= 8 then
					step *= factor
					break
				end
			end
		end

		local lastLabelRight = -math.huge
		local labelWidth = if compact then 16 else 28
		local tickHeight = 3
		local labelY = math.round((geometry.axis + tickHeight + geometry.height) / 2)
		local availableRight = x(span) - (if finite then 30 elseif timing.infiniteSchedule then 38 else 0)

		for time = 0, span, step do
			drawing.frame(picture, {
				Name = "Tick",
				Position = UDim2.fromOffset(x(time), geometry.axis),
				Size = UDim2.fromOffset(1, tickHeight),
				BackgroundColor3 = Gui.tint("chipStroke", T.chipStroke),
			})

			if compact then
				local left, right = x(time) - labelWidth / 2, x(time) + labelWidth / 2
				if left < lastLabelRight + 2 or right > availableRight then
					continue
				end

				lastLabelRight = right
			elseif time > 0 and (finite or timing.infiniteSchedule) and x(time) > x(span) - 46 then
				continue
			end

			drawing.label(picture, {
				Name = "TickLabel",
				Text = Format.short(time),
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(x(time), labelY),
				Size = UDim2.fromOffset(labelWidth, 10),
				TextSize = 10,
				TextColor3 = Gui.colors.dim,
				TextMinimum = 3,
				TextXAlignment = Enum.TextXAlignment.Center,
			})
		end

		if finite then
			for y = 4, geometry.axis - 2, 6 do
				drawing.frame(picture, {
					Name = "EndDash",
					Position = UDim2.fromOffset(x(span), y),
					Size = UDim2.fromOffset(1, 2),
					BackgroundColor3 = Gui.tint("secondaryInk", Gui.colors.muted),
				})
			end

			drawing.label(picture, {
				Name = "EffectEnd",
				Text = Format.short(span) .. " s",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.fromOffset(x(span), labelY),
				Size = UDim2.fromOffset(if compact then 28 else 48, 10),
				TextSize = 10,
				TextColor3 = Gui.colors.dim,
				TextMinimum = 3,
				TextXAlignment = Enum.TextXAlignment.Right,
			})
		elseif timing.infiniteSchedule then
			local fade = drawing.frame(picture, {
				Name = "ForeverFade",
				Position = UDim2.new(1, -24, 0, 0),
				Size = UDim2.new(0, 24, 1, 0),
				BackgroundColor3 = Gui.tint("timelineBg", T.timelineBg),
			})
			drawing.gradient(fade, 1, 0)

			drawing.label(picture, {
				Text = "forever",
				AnchorPoint = Vector2.new(1, 0.5),
				Position = UDim2.new(1, -6, 0, labelY),
				Size = UDim2.fromOffset(if compact then 36 else 40, 10),
				TextSize = 10,
				TextColor3 = Gui.colors.dim,
				TextMinimum = 3,
				TextXAlignment = Enum.TextXAlignment.Right,
			})
		end

		drawing.finish()
	end

	return {
		root = root,
		selectAt = selectAt,
		playhead = playhead,
		render = render,

		height = function(): number
			return geometry.height
		end,

		geometry = function()
			return table.clone(geometry)
		end,

		paint = function(elapsed: number, running: boolean)
			playhead.Visible = root.Visible and running
			if playhead.Visible then
				-- UDim offsets truncate the subpixel movement of long schedules.
				local width = math.max(1, PanelScale.logicalSize(root).X)
				playhead.Position = UDim2.new((x(elapsed, width) - axisStart) / width, axisStart, 0, 4)
			end
		end,

		stats = function()
			return {
				objects = #root:GetDescendants(),
				renders = renders,
				span = span,
			}
		end,
	}
end

return Strip
