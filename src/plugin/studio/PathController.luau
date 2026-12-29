--!strict
local RunService = game:GetService("RunService")
local Scope = require(script.Parent.Parent.ui.Scope)
local Model = require(script.Parent.Parent.editor.PathModel)
local Lines = require(script.Parent.Parent.editor.PathLines)
local Snapshot = require(script.Parent.PathSnapshot)
local Overlay = require(script.Parent.Parent.ui.PathOverlay)

local Paths = {}

export type Ports = {
	targets: () -> { Instance },
	visible: () -> boolean,
	authored: (ParticleEmitter, string) -> (any, string?),
	accent: () -> Color3,
	settings: (() -> Overlay.Paint)?,
	submitted: Overlay.Submitted?,
	changed: () -> (),
}

local function sameGeometry(a: Model.Snapshot?, b: Model.Snapshot?): boolean
	if not a or not b then
		return a == b
	end

	if a.size ~= b.size or a.pose.Rotation ~= b.pose.Rotation then
		return false
	end

	if (a.pivot or a.pose.Position) - a.pose.Position ~= (b.pivot or b.pose.Position) - b.pose.Position then
		return false
	end

	-- Snapshots contain immutable scalar, enum and value-type properties.
	for key, value in a :: any do
		if key ~= "color" and key ~= "pose" and key ~= "pivot" and (b :: any)[key] ~= value then
			return false
		end
	end

	return true
end

type Source = {
	emitter: ParticleEmitter,
	carrier: Attachment | BasePart,
	snapshot: Model.Snapshot?,
	anchor: BasePart,
	bone: Bone?,
	anchorRotation: CFrame?,
	anchorSize: Vector3?,
	projection: Overlay.Projection?,
}

function Paths.new(owner: Scope.Scope, ports: Ports)
	local overlay = Overlay.new(ports.accent, ports.submitted)
	local watched = Scope.new()
	local sources: { Source } = {}
	local on, dirty, rebind, ready = false, false, true, false
	local loop: RBXScriptConnection? = nil
	local context, lastAccent = false, nil :: Color3?
	local lastLines, lastThickness, lastMode, lastColor = 0, 0, "", nil :: Color3?
	local defaults: Overlay.Paint = { lines = Lines.auto, thickness = 2, color = "Theme" }
	local count, limited = 0, false
	local notice = ""

	local eligibleCount = 0
	local counters = {
		useful = 0,
		skipped = 0,
		segments = 0,
		readMs = 0,
		solveMs = 0,
		submitMs = 0,
		workMs = 0,
		solves = 0,
		translations = 0,
		submits = 0,
	}

	local function clear()
		local stopped, problem = pcall(function()
			watched:destroy()
			return ""
		end)

		watched = Scope.new()
		overlay.clear()
		table.clear(sources)
		counters.segments = 0
		count, limited = 0, false
		ready, context, rebind = false, false, true

		if not stopped then
			error(problem, 0)
		end
	end

	local function mark()
		dirty = true
	end

	local function invalidate()
		rebind, dirty = true, true
	end

	local function active(): boolean
		return on and ports.visible() and RunService:IsEdit()
	end

	local function disconnect()
		if loop then
			loop:Disconnect()
			loop = nil
		end
	end

	-- Bulk model moves and animated bones can advance the effective pose before a property signal.
	local function noticeMoves()
		for _, source in sources do
			if source.emitter.Parent ~= (source.carrier :: Instance) then
				rebind = true
				break
			end

			if
				not dirty
				and source.snapshot
				and (
					Snapshot.pose(source.carrier, source.bone) ~= source.snapshot.pose
					or source.anchor.CFrame.Rotation ~= source.anchorRotation
					or (not source.anchor:IsA("Terrain") and source.anchor.Size ~= source.anchorSize)
				)
			then
				dirty = true
			end
		end
	end

	-- Finds the emitters again. Paths are shown for four of them at most.
	local function bindSources()
		watched:destroy()
		watched = Scope.new()
		table.clear(sources)
		eligibleCount = 0

		local seen: { [Instance]: boolean } = {}

		for _, emitter in ports.targets() do
			if emitter:IsA("ParticleEmitter") and not seen[emitter] then
				seen[emitter] = true
				local carrier = Snapshot.carrier(emitter)
				if carrier then
					eligibleCount += 1

					if #sources < 4 then
						local anchor = if carrier:IsA("BasePart")
							then carrier
							else carrier:FindFirstAncestorWhichIsA("BasePart")

						table.insert(sources, {
							emitter = emitter,
							carrier = carrier,
							anchor = anchor or workspace.Terrain,
							bone = Snapshot.bone(carrier),
						})

						Snapshot.watch(emitter, carrier, watched, mark, invalidate)
					end
				end
			end
		end
	end

	local function step()
		if not active() then
			if context then
				clear()
				ports.changed()
			end

			return
		end

		if not context then
			rebind, context = true, true
		end

		local settings = if ports.settings then ports.settings() else defaults
		local lines = if Lines.valid(settings.lines) then settings.lines else Lines.auto
		local tint = ports.accent()
		local worldSpace = settings.thickness > 1
		local changeSpace = worldSpace ~= (lastThickness > 1)
		local resolve = lines ~= lastLines
		local repaint = resolve
			or (settings.color == "Theme" and tint ~= lastAccent)
			or settings.thickness ~= lastThickness
			or settings.color ~= lastMode
			or settings.custom ~= lastColor

		lastAccent, lastLines, lastThickness, lastMode, lastColor =
			tint, lines, settings.thickness, settings.color, settings.custom

		local started = os.clock()

		if not rebind then
			noticeMoves()
		end

		if not dirty and not rebind and not repaint then
			counters.skipped += 1
			return
		end

		local refreshControls = repaint or rebind
		local read = dirty or rebind
		local translated = false

		if rebind then
			bindSources()
			repaint = true
			rebind = false
		end

		dirty = false
		local readCpu = os.clock() - started
		local solveCpu = 0

		if read or resolve or changeSpace then
			for index, source in sources do
				local previous = source.snapshot
				local startRead = os.clock()

				local next = if read
					then Snapshot.read(source.emitter, source.carrier, ports.authored)
					else previous

				readCpu += os.clock() - startRead
				source.snapshot = next
				local solve = resolve or not sameGeometry(next, previous)

				if not next then
					refreshControls = refreshControls or source.projection ~= nil
					repaint = repaint or source.projection ~= nil
					source.projection = nil

					continue
				end

				local frame = source.anchor.CFrame
				source.anchorRotation = frame.Rotation
				source.anchorSize = if source.anchor:IsA("Terrain") then nil else source.anchor.Size

				-- Thick Wireframe strokes can ignore both Adornee and CFrame. Submit the whole
				-- layer in world coordinates against Terrain so the outline and fan agree.
				local anchor = if worldSpace then workspace.Terrain else source.anchor
				local toLocal = if worldSpace
					then CFrame.new(next.pose.Position)
					elseif source.carrier:IsA("BasePart") then frame.Rotation:Inverse()
					else frame:ToObjectSpace(CFrame.new(next.pose.Position))

				local projection = source.projection
				if solve or not projection then
					refreshControls = true
					local startSolve = os.clock()

					-- Keep forces in world axes and solve relative to birth, including the assembly pivot.
					local relative = table.clone(next)
					relative.pose = next.pose.Rotation
					relative.pivot = if next.pivot then next.pivot - next.pose.Position else nil

					local share = math.floor(lines / #sources) + (if index <= lines % #sources then 1 else 0)
					source.projection = {
						result = Model.solve(relative, share),
						anchor = anchor,
						toLocal = toLocal,
						emitterRotation = next.pose.Rotation,
					}

					counters.solves += 1
					solveCpu += os.clock() - startSolve
					repaint = true
				elseif previous then
					if next.pose.Position ~= previous.pose.Position then
						counters.translations += 1
						translated = true
					end

					if projection.toLocal ~= toLocal or projection.anchor ~= anchor then
						projection.toLocal, projection.anchor = toLocal, anchor
						repaint = true
					end

					if next.color ~= previous.color then
						projection.result.color = next.color
						refreshControls = refreshControls or settings.color == "Particle"
						repaint = repaint or settings.color == "Particle"
					end
				end
			end
		end

		if not repaint then
			if translated then
				-- The native Adornee already moved the existing buffers in this frame.
				counters.useful += 1
				counters.readMs, counters.solveMs, counters.submitMs = readCpu * 1000, 0, 0
				counters.workMs = (os.clock() - started) * 1000
			else
				counters.skipped += 1
			end

			return
		end

		local results, flags = {}, {}
		local segments = 0
		count, limited = 0, false

		for _, source in sources do
			local projection = source.projection
			if projection then
				local result = projection.result
				table.insert(results, projection)
				segments += result.segments
				count += #result.paths
				limited = limited or result.limited

				for _, flag in result.flags do
					if not table.find(flags, flag) then
						table.insert(flags, flag)
					end
				end
			end
		end

		local startSubmit = os.clock()
		local ok = count <= Lines.maximum
			and segments <= 3 * Model.segmentBudget(0) + Model.segmentBudget(lines)
			and pcall(overlay.submit, results, settings)
		if not ok then
			clear()
			on = false
			disconnect()
			notice = "Particle paths could not be drawn."
			ports.changed()

			return
		end

		counters.segments = segments
		counters.useful += 1
		counters.submits += 1
		counters.readMs, counters.solveMs, counters.submitMs =
			readCpu * 1000, solveCpu * 1000, (os.clock() - startSubmit) * 1000

		ready = #results ~= 0
		notice = if #results == 0
			then "Select an emitter to see its paths."
			elseif eligibleCount > 4 then "Showing paths for 4 of " .. eligibleCount .. " emitters."
			elseif #flags > 0 then "Paths are approximate: " .. table.concat(flags, ", ") .. "."
			else ""

		if refreshControls then
			ports.changed()
		end

		counters.workMs = (os.clock() - started) * 1000
	end

	local function connect()
		loop = RunService.Heartbeat:Connect(step)
	end

	local function off()
		on = false
		disconnect()
		clear()
		notice = ""
		ports.changed()
	end

	local function canShow(): (boolean, string)
		if not RunService:IsEdit() then
			return false, "Paths are hidden while the game runs."
		end

		if not ports.visible() then
			return false, "Open the editor to see particle paths."
		end

		return true, ""
	end

	owner:addCleanup(off)

	return {
		canShow = canShow,

		lineCount = function(): (number?, boolean)
			return if on and ready then count else nil, limited
		end,

		particle = function(): (ColorSequence?, Instance?, RBXScriptSignal?)
			for _, candidate in ports.targets() do
				if candidate:IsA("ParticleEmitter") and Snapshot.carrier(candidate) then
					return candidate.Color, candidate, candidate:GetPropertyChangedSignal("Color")
				end
			end

			return nil, nil, nil
		end,

		step = step,

		toggle = function(): (boolean, string)
			if on then
				off()
				return true, "Paths off"
			end

			local available, blockedReason = canShow()
			if not available then
				return false, blockedReason
			end

			on = true
			step()

			if not ready then
				local reason = notice ~= "" and notice or "Select an emitter to see its paths."
				off()
				return false, reason
			end

			connect()
			return true, "Paths on"
		end,

		on = function()
			return on
		end,

		invalidate = function()
			if on then
				invalidate()
			end
		end,

		sync = function()
			if active() then
				if not loop then
					step()

					if on then
						connect()
					end
				end
			else
				disconnect()

				if context then
					clear()
					ports.changed()
				end
			end
		end,

		hint = function()
			return notice
		end,

		stats = function()
			local measured = table.clone(counters)
			measured.layers = overlay.count()
			measured.connections = watched:connectedCount() + (if loop then 1 else 0)

			return measured
		end,
	}
end

return Paths
