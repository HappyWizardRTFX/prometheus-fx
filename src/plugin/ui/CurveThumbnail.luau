--!strict
local Types = require(script.Parent.Parent.Shared.Types)
local Curve = require(script.Parent.Parent.Shared.curves.ScalarCurve)
local Preset = require(script.Parent.Parent.editor.CurvePreset)
local Scope = require(script.Parent.Scope)

local Thumbnail = {}
local size = 22

function Thumbnail.points(data: Preset.Data): { Vector2 }
	local curve, problem = Preset.curve(data)
	assert(curve, problem)
	local c = curve :: Types.ScalarCurve
	local low, high = Curve.range(c, 0, 1)
	local times, seen = {}, {}

	for i = 0, 48 do
		seen[i / 48] = true
	end

	for _, key in c.keys do
		seen[key.t] = true
	end

	for t in seen do
		table.insert(times, t)
	end

	table.sort(times)

	local function point(t: number, value: number): Vector2
		local u = if high == low then math.clamp(value, 0, 1) else (value - low) / (high - low)
		return Vector2.new(3 + 16 * t, 19 - 16 * u)
	end

	local points = {}

	for _, t in times do
		if #c.keys > 1 and t > c.keys[1].t then
			for i = 2, #c.keys do
				if c.keys[i].t == t and c.keys[i - 1].interpolation == "Constant" then
					table.insert(points, point(t, c.keys[i - 1].value))
					break
				end
			end
		end

		table.insert(points, point(t, Curve.evaluate(c, t)))
	end

	return points
end

function Thumbnail.pixels(data: Preset.Data): buffer
	local points = Thumbnail.points(data)
	local segments: { { origin: Vector2, delta: Vector2, lengthSquared: number } } = {}

	for i = 1, #points - 1 do
		local a, b = points[i], points[i + 1]
		local delta = b - a
		table.insert(segments, { origin = a, delta = delta, lengthSquared = delta:Dot(delta) })
	end

	local pixels = buffer.create(size * size * 4)

	for y = 0, size - 1 do
		for x = 0, size - 1 do
			local p = Vector2.new(x + 0.5, y + 0.5)
			local distance = math.huge

			for _, segment in segments do
				local delta, relative = segment.delta, p - segment.origin
				local factor = if segment.lengthSquared == 0
					then 0
					else math.clamp(relative:Dot(delta) / segment.lengthSquared, 0, 1)
				distance = math.min(distance, (relative - delta * factor).Magnitude)
			end

			local alpha = math.round(math.clamp(1.25 - distance, 0, 1) * 255)
			buffer.writeu32(pixels, (y * size + x) * 4, 0xFFFFFF + alpha * 0x1000000)
		end
	end

	return pixels
end

function Thumbnail.new(scope: Scope.Scope, create: ((buffer) -> EditableImage)?)
	local cache: { [string]: EditableImage } = {}
	local failures: { [string]: boolean } = {}
	local closed = false
	local created = 0

	local function makeImage(pixels: buffer): EditableImage
		if create then
			return create(pixels)
		end

		local target =
			assert(game:GetService("AssetService"):CreateEditableImage({ Size = Vector2.new(size, size) }))

		local ok, problem =
			pcall(target.WritePixelsBuffer, target, Vector2.zero, Vector2.new(size, size), pixels)
		if not ok then
			target:Destroy()
			error(problem)
		end

		return target
	end

	local function close()
		closed = true

		for _, image in cache do
			image:Destroy()
		end

		table.clear(cache)
		table.clear(failures)
	end

	scope:addCleanup(close)

	return {
		mount = function(
			button: GuiObject,
			data: Preset.Data,
			color: Color3,
			valid: (() -> boolean)?
		): Frame?
			if closed or scope.destroyed or not button.Parent or (valid and not valid()) then
				return nil
			end

			local key = Preset.canonical(data)
			if failures[key] then
				return nil
			end

			local image = cache[key]
			if not image then
				local ok, prepared = pcall(function()
					return makeImage(Thumbnail.pixels(data))
				end)
				if not ok or not prepared then
					failures[key] = true
					return nil
				end

				if closed or scope.destroyed or not button.Parent or (valid and not valid()) then
					prepared:Destroy()
					return nil
				end

				image = prepared
				cache[key] = prepared
				created += 1
			end

			local root = Instance.new("Frame")
			root.Name, root.BackgroundTransparency, root.BorderSizePixel = "CurveThumbnail", 1, 0
			root.AnchorPoint, root.Position, root.Size =
				Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5), UDim2.fromOffset(size, size)
			root.ZIndex, root.Interactable = button.ZIndex + 1, false
			local ok = pcall(function()
				local label = Instance.new("ImageLabel")
				label.Name, label.BackgroundTransparency, label.BorderSizePixel = "Image", 1, 0
				label.Size, label.ImageColor3 = UDim2.fromScale(1, 1), color
				label.ZIndex, label.Interactable = root.ZIndex, false
				label.ImageContent = Content.fromObject(image :: EditableImage)
				label.Parent = root

				root.Parent = button
			end)

			if not ok then
				root:Destroy()
				return nil
			end

			return root
		end,

		retain = function(keys: { [string]: boolean })
			for key, image in cache do
				if not keys[key] then
					image:Destroy()
					cache[key] = nil
				end
			end

			for key in failures do
				if not keys[key] then
					failures[key] = nil
				end
			end
		end,

		stats = function()
			local count = 0

			for _ in cache do
				count += 1
			end

			return { entries = count, pixelBytes = count * size * size * 4, created = created }
		end,

		inspect = function(data: Preset.Data): EditableImage?
			return cache[Preset.canonical(data)]
		end,

		close = close,
	}
end

return Thumbnail
