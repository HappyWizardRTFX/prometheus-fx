--!strict
local CoreGui = game:GetService("CoreGui")
local ThemeTokens = require(script.Parent.ThemeTokens)
local Model = require(script.Parent.Parent.editor.PathModel)
local ColorMath = require(script.Parent.Parent.editor.ColorMath)

local Overlay = {}

export type Paint = { lines: number, thickness: number, color: string, custom: Color3? }
export type Projection = { result: Model.Result, anchor: BasePart, toLocal: CFrame, emitterRotation: CFrame }
export type Submitted = (WireframeHandleAdornment, { Vector3 }, boolean) -> ()

type Layers = {
	lines: { WireframeHandleAdornment },
	points: { { Vector3 } },
	bounds: WireframeHandleAdornment,
	tint: Color3?,
	particle: ColorSequence?,
	axes: boolean?,
	thickness: number?,
	result: Model.Result?,
	toLocal: CFrame?,
}

local function sample(keys: { ColorSequenceKeypoint }?, t: number): Color3
	if not keys then
		return ThemeTokens.dark.white
	end

	for i = 2, #keys do
		local a, b = keys[i - 1], keys[i]
		if t < b.Time then
			return a.Value:Lerp(b.Value, (t - a.Time) / (b.Time - a.Time))
		end
	end

	return keys[#keys].Value
end

function Overlay.new(accent: () -> Color3, submitted: Submitted?)
	local folder: Folder? = nil
	local layers: { Layers } = {}
	local function clear()
		local owned = folder
		folder = nil
		table.clear(layers)

		if owned then
			local ok, problem = pcall(owned.Destroy, owned)
			if not ok then
				owned.Parent = nil
				error(problem, 0)
			end
		end
	end

	local function mount(
		root: Folder,
		anchor: BasePart,
		name: string,
		thickness: number,
		transparency: number
	): WireframeHandleAdornment
		local line = Instance.new("WireframeHandleAdornment")
		line.Name, line.Adornee = name, anchor
		line.Archivable, line.AlwaysOnTop = false, false
		line.Thickness, line.Transparency = thickness, transparency
		line.Parent = root

		return line
	end

	local function add(
		line: WireframeHandleAdornment,
		points: { Vector3 },
		toLocal: CFrame,
		continuous: boolean
	)
		if #points == 0 then
			return
		end

		local localPoints = points

		if toLocal ~= CFrame.identity then
			localPoints = table.create(#points)

			for index, point in points do
				localPoints[index] = toLocal:PointToWorldSpace(point)
			end
		end

		if continuous then
			line:AddPath(localPoints, false)
		else
			line:AddLines(localPoints)
		end

		if submitted then
			submitted(line, localPoints, continuous)
		end
	end

	local function drawAxes(layer: Layers, projection: Projection)
		local result, rotation, toLocal = projection.result, projection.emitterRotation, projection.toLocal

		local function segment(wire: WireframeHandleAdornment, a: Vector3, b: Vector3, tint: Color3)
			if wire.Color3 ~= tint then
				wire.Color3 = tint
			end

			local from, to = toLocal * a, toLocal * b
			wire:AddLine(from, to)

			if submitted then
				submitted(wire, { from, to }, false)
			end
		end

		for index, path in result.paths do
			local wire = layer.lines[if index == 1 and result.hasMain then 1 else 2]

			-- The solver omits zero-length segments and aligns both wings to the final tangent.
			for k = 2, #path do
				local a, b = path[k - 1], path[k]
				segment(wire, a, b, ColorMath.axisDirection(rotation:VectorToObjectSpace(b - a)))
			end

			local last = wire.Color3
			local arrow = 4 * (index - 1)
			segment(wire, result.arrows[arrow + 1], result.arrows[arrow + 2], last)
			segment(wire, result.arrows[arrow + 3], result.arrows[arrow + 4], last)
		end

		if result.tickTangent and #result.tick == 2 then
			segment(
				layer.lines[1],
				result.tick[1],
				result.tick[2],
				ColorMath.axisDirection(rotation:VectorToObjectSpace(result.tickTangent))
			)
		end
	end

	local function submit(results: { Projection }, settings: Paint)
		if #results == 0 then
			clear()
			return
		end

		if not folder then
			local owned = Instance.new("Folder")
			owned.Name, owned.Archivable, owned.Parent = "PFXPaths", false, CoreGui
			folder = owned
		end

		local root = assert(folder, "Paths folder missing")

		for i = #layers, #results + 1, -1 do
			local layer = assert(table.remove(layers, i))
			for _, line in layer.lines do
				line:Destroy()
			end

			layer.bounds:Destroy()
		end

		local axes = settings.color == "Axes"
		local count = if settings.color == "Particle" then 6 else 1
		local tint = if settings.color == "Custom" and settings.custom then settings.custom else accent()
		local spreadThickness = math.max(1, math.floor(settings.thickness / 2 + 0.5))

		for i, projection in results do
			local result, anchor, toLocal = projection.result, projection.anchor, projection.toLocal

			if not layers[i] then
				local bounds = mount(root, anchor, "Bounds", 1, 0.25)
				bounds.Color3 = ThemeTokens.dark.white
				layers[i] = { lines = {}, points = {}, bounds = bounds }
			end

			local layer = layers[i]
			local remount = #layer.lines ~= count * 2
			if remount then
				for _, line in layer.lines do
					line:Destroy()
				end

				table.clear(layer.lines)
				table.clear(layer.points)

				for j = 1, count * 2 do
					local isMain = j <= count
					local name = if isMain then "Main" else "Spread"
					local suffix = if count == 1 then "" else tostring((j - 1) % count + 1)
					layer.lines[j] = mount(root, anchor, name .. suffix, 1, if isMain then 0 else 0.35)
					layer.points[j] = table.create(if count == 1 then 512 else 100)
				end
			end

			local particle = if count > 1 then result.color else nil
			local recolor = remount
				or layer.axes ~= axes
				or (count == 1 and not axes and layer.tint ~= tint)
				or (count > 1 and layer.particle ~= particle)

			local reweight = remount or layer.thickness ~= settings.thickness
			local rebound = layer.bounds.Adornee ~= anchor
			if rebound then
				layer.bounds.Adornee = anchor
				for _, line in layer.lines do
					line.Adornee = anchor
				end
			end

			if
				layer.result == result
				and layer.toLocal == toLocal
				and not rebound
				and not recolor
				and not reweight
			then
				continue
			end

			layer.result, layer.toLocal, layer.axes = result, toLocal, axes
			layer.bounds:Clear()
			add(layer.bounds, result.outline, toLocal, false)

			if axes then
				for j, line in layer.lines do
					line:Clear()
					line.Thickness = if j == 1 then settings.thickness else spreadThickness
				end

				drawAxes(layer, projection)
				layer.thickness, layer.tint, layer.particle = settings.thickness, nil, nil
				continue
			end

			for _, points in layer.points do
				table.clear(points)
			end

			if count == 1 then
				-- Theme and Custom keep the continuous native main path and one
				-- segment buffer for all non-main traces.
				local fan = layer.points[2]
				local first = if result.hasMain then 2 else 1
				for j = first, #result.paths do
					local path = result.paths[j]
					for k = 2, #path do
						table.insert(fan, path[k - 1])
						table.insert(fan, path[k])
					end
				end

				table.move(result.arrows, (first - 1) * 4 + 1, #result.arrows, #fan + 1, fan)

				if result.hasMain then
					table.move(result.arrows, 1, 4, 1, layer.points[1])
					table.move(result.tick, 1, #result.tick, #layer.points[1] + 1, layer.points[1])
				end
			else
				for j, path in result.paths do
					local base = if j == 1 and result.hasMain then 1 else count + 1
					local steps = #path - 1

					-- Every ray crosses all life intervals. Long segments are cut
					-- exactly at the color boundaries they pass.
					local segment, last = 1, path[1]

					for b = 0, count - 1 do
						local points = layer.points[base + b]
						local finish = (b + 1) * steps / count
						while segment < steps and segment <= finish do
							if path[segment + 1] ~= last then
								table.insert(points, last)
								table.insert(points, path[segment + 1])
								last = path[segment + 1]
							end

							segment += 1
						end

						local cut = if b == count - 1
							then path[steps + 1]
							else path[segment]:Lerp(path[segment + 1], finish - segment + 1)
						if cut ~= last then
							table.insert(points, last)
							table.insert(points, cut)
							last = cut
						end
					end

					local arrows = layer.points[base + count - 1]
					table.move(result.arrows, j * 4 - 3, j * 4, #arrows + 1, arrows)
				end

				local tick = layer.points[1 + math.clamp(math.floor(result.tickPhase * count), 0, count - 1)]
				table.move(result.tick, 1, #result.tick, #tick + 1, tick)
			end

			local keys = if particle and recolor then particle.Keypoints else nil

			for j, line in layer.lines do
				line:Clear()

				if reweight then
					line.Thickness = if j <= count then settings.thickness else spreadThickness
				end

				if recolor then
					line.Color3 = if count == 1 then tint else sample(keys, ((j - 1) % count + 0.5) / count)
				end

				if j == 1 and count == 1 and result.hasMain then
					add(line, result.paths[1], toLocal, true)
				end

				add(line, layer.points[j], toLocal, false)
			end

			layer.tint, layer.particle, layer.thickness = tint, particle, settings.thickness
		end
	end

	return {
		clear = clear,
		submit = submit,

		count = function()
			return #layers
		end,
	}
end

return Overlay
