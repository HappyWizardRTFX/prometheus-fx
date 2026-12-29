--!strict
local PanelScale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)
local Gui = require(script.Parent.Gui)
local Tokens = require(script.Parent.DesignTokens)
local Styles = require(script.Parent.GraphStyle)
local Geometry = require(script.Parent.GraphGeometry)
local Renderer = require(script.Parent.PathRenderer)
local Types = require(script.Parent.Parent.Shared.Types)
local Definitions = require(script.Parent.Parent.Shared.PropertyDefinitions)
local Demo = require(script.Parent.Parent.editor.FitDemo)

local Picture = {}

type Request = { mode: string, custom: number?, policy: Types.PropertyDefinition, queuedAt: number }

function Picture.new(parent: GuiObject, scope: Scope.Scope, statusChanged: ((string?) -> ())?)
	local root = Gui.frame(parent, {
		Name = "FitPicture",
		Position = UDim2.fromOffset(10, 49),
		Size = UDim2.new(1, -20, 0, 56),
		BackgroundColor3 = Gui.tint("insetField", Tokens.colors.insetField),
		ZIndex = 93,
	})
	scope:own(root)

	Gui.corner(root, 4)

	local plot = Gui.frame(root, {
		Name = "Plot",
		Position = UDim2.fromOffset(6, 6),
		Size = UDim2.new(1, -12, 1, -12),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Interactable = false,
		ZIndex = 93,
	})

	local function layoutSize()
		local width = PanelScale.logicalSize(parent).X
		root.Size = if width > 20 then UDim2.new(1, -20, 0, 56) else UDim2.fromOffset(0, 56)
		plot.Size = if width > 32 then UDim2.new(1, -12, 1, -12) else UDim2.fromOffset(0, 44)
	end

	layoutSize()

	local label = Gui.label(root, {
		Name = "PointCount",
		Text = "",
		Position = UDim2.new(1, -84, 0, 0),
		Size = UDim2.fromOffset(80, 14),
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextMinimum = 3,
		TextXAlignment = Enum.TextXAlignment.Right,
		ZIndex = 97,
	})

	local target, fitted = Renderer.new(plot), Renderer.new(plot)
	local targetStyle, fittedStyle = table.clone(Styles.A), table.clone(Styles.A)
	targetStyle.curve, targetStyle.thickness = Gui.colors.dim, 1
	fittedStyle.curve, fittedStyle.thickness = Gui.colors.accent, 1.5

	local dots: { Frame } = {}

	for i = 1, 20 do
		local dot = Gui.frame(plot, {
			Name = "FitPoint" .. i,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(4, 4),
			BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
			Visible = false,
			Interactable = false,
			ZIndex = 96,
		})
		Gui.corner(dot, 2)

		dots[i] = dot
	end

	local document = Demo.document()
	local active, closed, dirty = false, false, true
	local desired: Request? = nil
	local applied: Request? = nil
	local artifact: Types.CompiledArtifact? = nil
	local timer: thread? = nil
	local worker: thread? = nil
	local lastStarted = -math.huge
	local lastOutput, minOutput = -math.huge, math.huge
	local updates, compiles, maxPortion = 0, 0, 0

	local maxCompletion = 0
	local lastCompletion, slowestCustom = 0, 0

	local function path(points: { Vector2 }): Geometry.Result
		local left, right = {}, {}

		for _ = 1, #points do
			table.insert(left, Vector2.zero)
			table.insert(right, Vector2.zero)
		end

		return Geometry.detail({
			runs = { { points = points, left = left, right = right, kind = "center", outside = false } },
			points = #points,
			limited = false,
		}, PanelScale.logicalSize(plot))
	end

	local function paint()
		local size = PanelScale.logicalSize(plot)
		if size.X <= 0 or size.Y <= 0 then
			return
		end

		local points: { Vector2 } = {}

		for _, key in document.source.channels.value.keys do
			table.insert(points, Vector2.new(key.t * size.X, (1 - key.value) * size.Y))
		end

		target:render(path(points), targetStyle)
		local output: { Vector2 } = {}

		if artifact and artifact.points then
			for _, point in artifact.points do
				table.insert(output, Vector2.new(point.t * size.X, (1 - point.value) * size.Y))
			end
		end

		fitted:render(path(output), fittedStyle)

		for _, item in target.paths do
			item.ZIndex = 94
		end

		for _, item in fitted.paths do
			item.ZIndex = 95
		end

		for i, dot in dots do
			local point: Vector2? = output[i]
			dot.Visible = point ~= nil

			if point then
				dot.Position = UDim2.fromScale(point.X / size.X, point.Y / size.Y)
			end
		end

		label.Text = if artifact and artifact.points then #artifact.points .. " points" else "Fit unavailable"
		dirty = false
		local now = os.clock()
		minOutput = math.min(minOutput, now - lastOutput)
		lastOutput = now
		updates += 1
	end

	local schedule: () -> ()
	schedule = function()
		if
			closed
			or not active
			or not desired
			or timer
			or worker
			or (desired == applied and not dirty)
			or PanelScale.logicalSize(plot).X <= 0
			or PanelScale.logicalSize(plot).Y <= 0
		then
			return
		end

		timer = task.delay(math.max(0, math.max(lastStarted, lastOutput) + 1 / 30 - os.clock()), function()
			timer = nil

			if closed or not active or not desired then
				return
			end

			lastStarted = os.clock()

			if desired == applied then
				paint()
				return
			end

			local request = desired
			worker = coroutine.create(function()
				compiles += 1
				local portion = os.clock()
				local frameStarted = portion
				local ok, result = pcall(Demo.compile, request.mode, request.custom, function()
					if closed or not active then
						error("Fit picture was cancelled")
					end

					local elapsed = os.clock() - portion
					if elapsed >= 0.0025 then
						maxPortion = math.max(maxPortion, elapsed)

						-- Give other Lua work a turn without requiring a whole frame
						-- for every2.5ms proof portion of this fixed64-key demo.
						-- Bound same-frame work as well as individual portions.
						if os.clock() - frameStarted >= 0.008 then
							task.wait()
							frameStarted = os.clock()
						else
							task.defer(coroutine.running())
							coroutine.yield()
						end

						portion = os.clock()
					end
				end, request.policy)

				maxPortion = math.max(maxPortion, os.clock() - portion)
				worker = nil

				if closed or not active then
					return
				end

				if desired == request then
					applied, artifact = request, if ok then result else nil
					paint()
					lastCompletion = os.clock() - request.queuedAt
					if lastCompletion > maxCompletion then
						maxCompletion, slowestCustom = lastCompletion, request.custom or 0
					end

					if statusChanged then
						statusChanged(
							if not artifact
								then "Fit unavailable."
								else if artifact.requiresAcceptance
									then "Fit exceeds tolerance."
									else if artifact.status == "Rejected"
											or artifact.status == "Unsupported"
										then artifact.diagnostics[1] or "Fit unavailable."
										else nil
						)
					end
				end

				schedule()
			end)

			task.defer(assert(worker, "Fit worker was not created"))
		end)
	end

	local function cancel()
		if timer then
			pcall(task.cancel, timer)
			timer = nil
		end

		if worker then
			pcall(task.cancel, worker)
			worker = nil
		end
	end

	scope:track(plot:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		dirty = true
		schedule()
	end))

	scope:track(parent:GetPropertyChangedSignal("AbsoluteSize"):Connect(function()
		layoutSize()
		dirty = true
		schedule()
	end))

	scope:addCleanup(function()
		closed = true
		active = false
		cancel()
		target.feedback.stop()
		fitted.feedback.stop()
	end)

	return {
		root = root,
		plot = plot,
		label = label,
		target = target,
		fitted = fitted,
		dots = dots,

		request = function(mode: string, custom: number?, policy: Types.PropertyDefinition?)
			local definition = policy or Definitions.Transparency
			local number = if mode == "Custom" then custom else nil
			if
				desired
				and desired.mode == mode
				and desired.custom == number
				and desired.policy.absoluteTolerance == definition.absoluteTolerance
				and desired.policy.relativeTolerance == definition.relativeTolerance
			then
				return
			end

			desired =
				{ mode = mode, custom = number, policy = table.clone(definition), queuedAt = os.clock() }

			schedule()
		end,

		setActive = function(value: boolean)
			if closed or active == value then
				return
			end

			active = value
			if active then
				dirty = true
				schedule()
			else
				cancel()
			end
		end,

		pending = function()
			return timer ~= nil or worker ~= nil
		end,

		result = function()
			return artifact
		end,

		mode = function()
			return if applied then applied.mode else nil
		end,

		stats = function()
			return {
				updates = updates,
				compiles = compiles,
				maxPortionSeconds = maxPortion,
				minOutputSeconds = if minOutput < math.huge then minOutput else 0,
				maxCompletionSeconds = maxCompletion,
				lastCompletionSeconds = lastCompletion,
				slowestCustom = slowestCustom,
			}
		end,
	}
end

return Picture
