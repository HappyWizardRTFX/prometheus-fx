--!strict
local PanelScale = require(script.Parent.PanelScale)

-- Revealed hidden gradients carry a soft "/" hatch. One shared, anti-aliased
-- EditableImage tile repeats across the tile, so strokes stay smooth at every
-- tile width instead of stepping through per-pixel GuiObject rows.
local Scope = require(script.Parent.Scope)
local Gui = require(script.Parent.Gui)

local Hatch = {}

-- Horizontal repeat in pixels. Strokes run along x + y = constant, so a square
-- tile of this size wraps seamlessly; the perpendicular period is size / sqrt2.
Hatch.size = 14
Hatch.light, Hatch.halo = 1.3, 0.7
Hatch.lightOpacity, Hatch.haloOpacity = 0.70, 0.35

-- The supplied PNG uses round-to-nearest-even for byte quantization.
local function byteRatio(n: number, d: number): number
	local q = math.floor(n / d)
	local twice = (n - q * d) * 2
	return if twice > d or (twice == d and q % 2 == 1) then q + 1 else q
end

local samples = 4

type Entry = { image: EditableImage, references: number }

local shared: Entry? = nil
local images: { [ImageLabel]: Entry } = setmetatable({}, { __mode = "k" }) :: any

function Hatch.pixels(): buffer
	local size = Hatch.size
	local rgba = buffer.create(size * size * 4)
	local diagonal = math.sqrt(2)

	for py = 0, size - 1 do
		for px = 0, size - 1 do
			local light, dark = 0, 0

			for i = 0, samples - 1 do
				for j = 0, samples - 1 do
					local u = (px + py + (i + j + 1) / samples) % size
					local d = u / diagonal
					if d >= Hatch.halo and d < Hatch.halo + Hatch.light then
						light += 1
					elseif d < 2 * Hatch.halo + Hatch.light then
						dark += 1
					end
				end
			end

			local weight = 70 * light + 35 * dark
			local alpha = byteRatio(255 * weight, 100 * samples * samples)
			local value = if weight > 0 then byteRatio(255 * light * 70, weight) else 0
			buffer.writeu8(rgba, (py * size + px) * 4, value)
			buffer.writeu8(rgba, (py * size + px) * 4 + 1, value)
			buffer.writeu8(rgba, (py * size + px) * 4 + 2, value)
			buffer.writeu8(rgba, (py * size + px) * 4 + 3, alpha)
		end
	end

	return rgba
end

local function acquire(): Entry?
	local entry = shared
	if not entry then
		local ok, image = pcall(function()
			local native = game:GetService("AssetService")
				:CreateEditableImage({ Size = Vector2.new(Hatch.size, Hatch.size) })

			local written, problem = pcall(function()
				native:WritePixelsBuffer(Vector2.zero, Vector2.new(Hatch.size, Hatch.size), Hatch.pixels())
			end)
			if not written then
				native:Destroy()
				error(problem)
			end

			return native
		end)

		if not ok or not image then
			return nil
		end

		entry = { image = image, references = 0 }
		shared = entry
	end

	local owned = entry :: Entry
	owned.references += 1
	return owned
end

local function release(entry: Entry)
	entry.references -= 1
	if entry.references == 0 then
		if shared == entry then
			shared = nil
		end

		entry.image:Destroy()
	end
end

local function fallback(preview: GuiObject, scope: Scope.Scope): Frame
	local layer = Gui.frame(preview, {
		Name = "HiddenHatch",
		Size = UDim2.fromScale(1, 1),
		BackgroundTransparency = 1,
		ClipsDescendants = true,
		Active = false,
		Interactable = false,
		ZIndex = preview.ZIndex + 4,
	})
	scope:own(layer)

	-- A square UIGradient repeats the same two diagonal periods as the native tile.
	-- Keep only changes and their neighbors, within the native sequence key limit.
	local wire = Hatch.pixels()
	local function sample(i: number): (number, number)
		local offset = ((i - 1) % Hatch.size) * 4
		return buffer.readu8(wire, offset), buffer.readu8(wire, offset + 3)
	end

	local tones, alpha = {}, {}

	for i = 0, 2 * Hatch.size do
		local v, a = sample(i)
		local prev, pa = sample(i - 1)
		local after, na = sample(i + 1)
		if i == 0 or i == 2 * Hatch.size or v ~= prev or v ~= after or a ~= pa or a ~= na then
			local t = i / (2 * Hatch.size)
			table.insert(tones, ColorSequenceKeypoint.new(t, Color3.new(v / 255, v / 255, v / 255)))
			table.insert(alpha, NumberSequenceKeypoint.new(t, 1 - a / 255))
		end
	end

	local colors, transparency = ColorSequence.new(tones), NumberSequence.new(alpha)
	local cells: { Frame } = {}
	local function layout()
		local columns = math.ceil(PanelScale.logicalSize(layer).X / Hatch.size)
		local count = columns * math.ceil(PanelScale.logicalSize(layer).Y / Hatch.size)
		for i = #cells, count + 1, -1 do
			cells[i]:Destroy()
			table.remove(cells, i)
		end

		for i = 1, count do
			local cell = cells[i]
			if not cell then
				cell = Gui.frame(layer, {
					Name = "Pattern",
					Size = UDim2.fromOffset(Hatch.size, Hatch.size),
					BackgroundColor3 = Gui.colors.white,
					Interactable = false,
					ZIndex = layer.ZIndex,
				})

				local gradient = Instance.new("UIGradient")
				gradient.Rotation, gradient.Color, gradient.Transparency, gradient.Parent =
					45, colors, transparency, cell

				cells[i] = cell
			end

			cell.Position =
				UDim2.fromOffset((i - 1) % columns * Hatch.size, math.floor((i - 1) / columns) * Hatch.size)
		end
	end

	scope:track(layer:GetPropertyChangedSignal("AbsoluteSize"):Connect(layout))
	layout()
	return layer
end

function Hatch.mount(tile: GuiObject, scope: Scope.Scope, useEditableImage: boolean?): GuiObject
	local entry = if useEditableImage == false then nil else acquire()
	if not entry then
		return fallback(tile, scope)
	end

	local label = Instance.new("ImageLabel")
	label.Name = "HiddenHatch"
	label.BackgroundTransparency, label.BorderSizePixel = 1, 0
	label.Size = UDim2.fromScale(1, 1)
	label.ImageContent = Content.fromObject(entry.image)
	label.ScaleType = Enum.ScaleType.Tile
	label.TileSize = UDim2.fromOffset(Hatch.size, Hatch.size)
	label.ResampleMode = Enum.ResamplerMode.Default
	label.Active, label.Interactable = false, false
	label.ZIndex = tile.ZIndex + 4

	images[label] = entry
	local released = false
	local function drop()
		if not released then
			released = true
			images[label] = nil
			release(entry)
		end
	end

	label.Destroying:Once(drop)
	scope:addCleanup(function()
		drop()
		label:Destroy()
	end)

	label.Parent = tile
	return label
end

function Hatch.inspect(label: Instance): EditableImage?
	local entry = images[label :: ImageLabel]
	return if entry then entry.image else nil
end

function Hatch.references(): number
	return if shared then shared.references else 0
end

return Hatch
