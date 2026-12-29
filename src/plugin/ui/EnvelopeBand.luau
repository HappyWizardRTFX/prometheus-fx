--!strict
--!optimize 2
-- Fill the existing canonical Bezier presentation; never evaluate/edit a document.
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Geometry = require(script.Parent.GraphGeometry)
local Styles = require(script.Parent.GraphStyle)
local Gui = require(script.Parent.Gui)
local Assets = game:GetService("AssetService")

local Band = {}
local liveImages = 0
function Band.liveCount(): number
	return liveImages
end

local function sample(run: Geometry.Run, width: number, out: { number }, inset: Vector2)
	for i = 1, #run.points - 1 do
		local a, d = run.points[i] + inset, run.points[i + 1] + inset
		if d.X <= a.X then
			continue
		end

		local b, c = a + run.right[i], d + run.left[i + 1]
		local ax, bx, cx = -a.X + 3 * b.X - 3 * c.X + d.X, 3 * a.X - 6 * b.X + 3 * c.X, 3 * (b.X - a.X)
		local ay, by, cy = -a.Y + 3 * b.Y - 3 * c.Y + d.Y, 3 * a.Y - 6 * b.Y + 3 * c.Y, 3 * (b.Y - a.Y)

		for x = math.max(0, math.ceil(a.X - 0.5)), math.min(width - 1, math.floor(d.X - 0.5)) do
			local target = x + 0.5
			local t, low, high = math.clamp((target - a.X) / (d.X - a.X), 0, 1), 0, 1

			for _ = 1, 16 do
				local errorX = ((ax * t + bx) * t + cx) * t + a.X - target
				if math.abs(errorX) < 0.005 then
					break
				end

				if errorX > 0 then
					high = t
				else
					low = t
				end

				local derivative = (3 * ax * t + 2 * bx) * t + cx
				local nextT = if math.abs(derivative) > 0.000001
					then t - errorX / derivative
					else (low + high) / 2
				t = if nextT > low and nextT < high then nextT else (low + high) / 2
			end

			out[x + 1] = ((ay * t + by) * t + cy) * t + a.Y
		end
	end
end

local function channels(color: Color3): (number, number, number)
	return math.floor(color.R * 255 + 0.5), math.floor(color.G * 255 + 0.5), math.floor(color.B * 255 + 0.5)
end

type Tile = {
	image: EditableImage,
	label: ImageLabel,
	x: number,
	y: number,
	width: number,
	height: number,
	pixels: buffer,
	displayed: boolean,
}

function Band.new(parent: Frame, plotInset: Vector2?)
	local inset = plotInset or Vector2.zero
	local tiles: { Tile } = {}
	local root: Frame? = nil
	local closed = false
	local lastCpu, lastBytes = 0, 0
	local phases = { sampleMs = 0, fillMs = 0, uploadMs = 0 }
	local allocatedSize, allocations = Vector2.zero, 0

	local function clear()
		for _, tile in tiles do
			tile.image:Destroy()
			liveImages -= 1
		end

		table.clear(tiles)

		if root then
			root:Destroy()
			root = nil
		end

		lastBytes = 0
		allocatedSize = Vector2.zero
	end

	local function render(geometry: Geometry.Result, size: Vector2, style: Styles.Style): (boolean, string?)
		local began = os.clock()
		phases = { sampleMs = 0, fillMs = 0, uploadMs = 0 }

		if closed then
			return false, "Envelope painter is closed."
		end

		local filled = if style.filledEnvelope ~= nil then style.filledEnvelope else style.classic
		if not filled or size.X <= 0 or size.Y <= 0 then
			clear()
			lastCpu = (os.clock() - began) * 1000
			return true, nil
		end

		local width, height = math.ceil(size.X + 2 * inset.X), math.ceil(size.Y + 2 * inset.Y)
		local top, bottom, center = {}, {}, {}

		for _, run in geometry.fillRuns or geometry.runs do
			if run.kind == "upper" then
				sample(run, width, top, inset)
			elseif run.kind == "lower" then
				sample(run, width, bottom, inset)
			elseif run.kind == "center" then
				sample(run, width, center, inset)
			end
		end

		local nonempty = false
		phases.sampleMs = (os.clock() - began) * 1000

		for x = 1, width do
			if top[x] and bottom[x] and bottom[x] > top[x] then
				nonempty = true
				break
			end
		end

		if not nonempty then
			clear()
			lastCpu = (os.clock() - began) * 1000
			return true, nil
		end

		local r, g, b = channels(style.envelopeFillColor or style.envelope)
		local cr, cg, cb = channels(style.envelopeCenter or style.curve)

		if allocatedSize ~= Vector2.new(width, height) then
			clear()
		end

		local fillLayer = if style.classic then 4 else 2
		local ok, problem = pcall(function()
			if not root then
				local container = Gui.frame(parent, {
					Name = "EnvelopeBand",
					BackgroundTransparency = 1,
					Size = UDim2.fromScale(1, 1),
					ClipsDescendants = true,
					Interactable = false,
					-- Below the envelope edge lines (3) so the fill never hides the top edge.
					ZIndex = fillLayer,
				})
				root = container

				for y0 = 0, height - 1, 1024 do
					for x0 = 0, width - 1, 1024 do
						local w, h = math.min(1024, width - x0), math.min(1024, height - y0)
						local image = assert(
							Assets:CreateEditableImage({ Size = Vector2.new(w, h) }),
							"Envelope image allocation failed"
						)

						liveImages += 1
						allocations += 1
						local label = Instance.new("ImageLabel")
						table.insert(tiles, {
							image = image,
							label = label,
							x = x0,
							y = y0,
							width = w,
							height = h,
							pixels = buffer.create(w * h * 4),
							displayed = false,
						})

						label.Name, label.BackgroundTransparency, label.ZIndex, label.Interactable =
							"Fill", 1, fillLayer, false

						label.Position, label.Size, label.Parent =
							UDim2.fromOffset(x0, y0), UDim2.fromOffset(w, h), container
					end
				end

				allocatedSize = Vector2.new(width, height)
			end

			if root and root.ZIndex ~= fillLayer then
				root.ZIndex = fillLayer

				for _, tile in tiles do
					tile.label.ZIndex = fillLayer
				end
			end

			lastBytes = 0
			local baseWord = r + g * 256 + b * 65536
			local opaqueWord = baseWord + 4278190080

			for _, tile in tiles do
				local x0, y0, w, h = tile.x, tile.y, tile.width, tile.height
				local image, pixels = tile.image, tile.pixels
				buffer.fill(pixels, 0, 0)

				local fillBegan = os.clock()

				for x = x0, x0 + w - 1 do
					local upper, lower = top[x + 1], bottom[x + 1]
					if not upper or not lower or lower <= upper then
						continue
					end

					local value = center[x + 1]

					for y = math.max(y0, math.floor(upper)), math.min(y0 + h - 1, math.ceil(lower) - 1) do
						local coverage, word = 1, opaqueWord

						if y < upper or y + 1 > lower then
							coverage = math.min(lower, y + 1) - math.max(upper, y)
							word = baseWord + math.floor(coverage * 255 + 0.5) * 16777216
						end

						-- Only the two edge pixels and centre-line pixels need AA math.
						if value and y + 1 > value - 0.5 and y < value + 0.5 then
							local line = math.max(
								0,
								math.min(lower, y + 1, value + 0.5) - math.max(upper, y, value - 0.5)
							) / coverage
							if line > 0 then
								word = math.floor(r + (cr - r) * line + 0.5)
									+ math.floor(g + (cg - g) * line + 0.5) * 256
									+ math.floor(b + (cb - b) * line + 0.5) * 65536
									+ math.floor(coverage * 255 + 0.5) * 16777216
							end
						end

						buffer.writeu32(pixels, ((y - y0) * w + x - x0) * 4, word)
					end
				end

				phases.fillMs += (os.clock() - fillBegan) * 1000
				local uploadBegan = os.clock()
				image:WritePixelsBuffer(Vector2.zero, Vector2.new(w, h), pixels)
				phases.uploadMs += (os.clock() - uploadBegan) * 1000

				if not tile.displayed then
					tile.label.ImageContent = Content.fromObject(image)
					tile.displayed = true
				end

				lastBytes += buffer.len(pixels)
			end
		end)

		lastCpu = (os.clock() - began) * 1000

		if not ok then
			clear()
			return false, "Envelope fill unavailable: " .. ErrorText.clean(problem)
		end

		return true, nil
	end

	return {
		render = render,

		close = function()
			if not closed then
				closed = true
				clear()
			end
		end,

		tiles = function()
			return tiles
		end,

		stats = function()
			return {
				images = #tiles,
				bytes = lastBytes,
				cpuMs = lastCpu,
				phases = table.clone(phases),
				allocations = allocations,
			}
		end,
	}
end

return Band
