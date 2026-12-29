--!strict
-- Decode Claude's generated coverage without changing its geometry.
local Masks = require(script.Parent.IconMasks)

local data: { [string]: { [number]: string } } = Masks.data :: any
local Image = {}

type Entry = { key: string, image: EditableImage, content: Content, references: number, bytes: number }

local cache: { [string]: Entry } = {}
local mounted: { [Frame]: Entry } = setmetatable({}, { __mode = "k" }) :: any
local pixelBytes, encodedBytes, peakKnownBytes = 0, 0, 0
local budget = 2 * 1024 * 1024

-- A transparent run still has white RGB bytes in the approved mask.
local transparent = buffer.create(255 * 4)

for pixel = 0, 254 do
	buffer.writeu32(transparent, pixel * 4, 0xFFFFFF)
end

local decoderBytes = buffer.len(transparent)

for _, sizes in data do
	for _, wire in sizes do
		encodedBytes += #wire
	end
end

local function source(kind: string, size: number): (string, string)
	local aliases = Masks.aliases :: { [string]: string }
	local canonical = aliases[kind] or kind
	local sizes = data[canonical]
	assert(sizes and sizes[size], "Missing approved icon master: " .. kind .. "/" .. tostring(size))

	return canonical .. "/" .. tostring(size), sizes[size]
end

function Image.has(kind: string, size: number): boolean
	return pcall(source, kind, size)
end

function Image.decode(wire: string, size: number): buffer
	assert(size > 0 and size <= 96 and size % 1 == 0, "Invalid icon dimensions")
	assert(
		#wire > 0 and #wire % 4 == 0 and #wire <= math.ceil(size * size * 2 / 3) * 4,
		"Invalid icon encoding size"
	)

	local runs = game:GetService("EncodingService"):Base64Decode(buffer.fromstring(wire))

	assert(buffer.len(runs) % 2 == 0, "Incomplete icon run")
	local rgba = buffer.create(size * size * 4)
	local pixel = 0

	for pair = 0, buffer.len(runs) - 1, 2 do
		local count, alpha = buffer.readu8(runs, pair), buffer.readu8(runs, pair + 1)
		assert(count > 0 and pixel + count <= size * size, "Invalid icon run length")

		if count >= 4 and alpha == 0 then
			buffer.copy(rgba, pixel * 4, transparent, 0, count * 4)
			pixel += count
		elseif count >= 4 and alpha == 255 then
			buffer.fill(rgba, pixel * 4, 255, count * 4)
			pixel += count
		else
			for _ = 1, count do
				buffer.writeu32(rgba, pixel * 4, 0xFFFFFF + alpha * 0x1000000)
				pixel += 1
			end
		end
	end

	assert(pixel == size * size, "Incomplete icon coverage")
	return rgba
end

local function acquire(kind: string, size: number): Entry
	local key, wire = source(kind, size)
	local entry = cache[key]
	if not entry then
		local bytes = size * size * 4
		assert(encodedBytes + decoderBytes + pixelBytes + bytes <= budget, "Icon cache budget exceeded")
		local rgba = Image.decode(wire, size)

		peakKnownBytes =
			math.max(peakKnownBytes, encodedBytes + decoderBytes + pixelBytes + bytes * 2 + #wire)

		local native = assert(
			game:GetService("AssetService"):CreateEditableImage({ Size = Vector2.new(size, size) }),
			"EditableImage is unavailable"
		)

		local ok, problem = pcall(function()
			native:WritePixelsBuffer(Vector2.zero, Vector2.new(size, size), rgba)
		end)
		if not ok then
			native:Destroy()
			error(problem)
		end

		entry =
			{ key = key, image = native, content = Content.fromObject(native), references = 0, bytes = bytes }
		cache[key] = entry
		pixelBytes += bytes
	end

	entry.references += 1
	return entry
end

local function releaseEntry(entry: Entry)
	entry.references -= 1
	if entry.references == 0 then
		cache[entry.key] = nil
		pixelBytes -= entry.bytes
		entry.image:Destroy()
	end
end

function Image.best(kind: string, required: number): number
	local canonical = Masks.aliases[kind] or kind
	local sizes = assert(data[canonical], "Missing approved icon master: " .. kind)
	local selected, largest = math.huge, 0

	for size in sizes do
		largest = math.max(largest, size)

		if size + 1e-6 >= required then
			selected = math.min(selected, size)
		end
	end

	return if selected == math.huge then largest else selected
end

local function own(root: Frame, current: Entry): () -> ()
	local released = false
	local function release()
		if released then
			return
		end

		released = true
		local held = mounted[root]
		mounted[root] = nil

		if held then
			releaseEntry(held)
		end
	end

	mounted[root] = current
	root.Destroying:Once(release)
	return release
end

function Image.adopt(root: Frame, kind: string, color: Color3, size: number): Frame
	assert(not mounted[root], "Icon clone already has an image owner")
	local label = root:FindFirstChild("Image")
	assert(label and label:IsA("ImageLabel"), "Icon clone image is unavailable")

	local current = acquire(kind, size)
	local release = own(root, current)
	local imageLabel = label :: ImageLabel
	local ok, problem = pcall(function()
		imageLabel.ImageContent = current.content
		imageLabel.ImageColor3 = color
		root:SetAttribute("PFXIconKind", kind)
		root:SetAttribute("PFXIconSize", size)
	end)

	if not ok then
		release()
		error(problem)
	end

	return root
end

function Image.mount(parent: GuiObject, kind: string, color: Color3, size: number): Frame
	local current = acquire(kind, size)
	local root = Instance.new("Frame")
	local release = own(root, current)

	local ok, problem = pcall(function()
		root.Name = kind .. "Icon"
		root.BackgroundTransparency = 1
		root.BorderSizePixel = 0
		root.Size = UDim2.fromOffset(size, size)
		root.AnchorPoint, root.Position = Vector2.new(0.5, 0.5), UDim2.fromScale(0.5, 0.5)
		root.ZIndex, root.Interactable = parent.ZIndex + 1, false
		root:SetAttribute("PFXIconKind", kind)
		root:SetAttribute("PFXIconSize", size)

		local label = Instance.new("ImageLabel")
		label.Name = "Image"
		label.BackgroundTransparency, label.BorderSizePixel = 1, 0
		label.Size, label.ImageColor3 = UDim2.fromScale(1, 1), color
		label.ImageContent = current.content
		label.ResampleMode, label.ScaleType = Enum.ResamplerMode.Default, Enum.ScaleType.Stretch
		label.ZIndex, label.Interactable = root.ZIndex, false
		label.Parent = root

		mounted[root] = current
		root.Parent = parent
	end)

	if not ok then
		release()
		root:Destroy()
		error(problem)
	end

	return root
end

function Image.remaster(root: Frame, kind: string, size: number): boolean
	local previous = mounted[root]
	if not previous then
		return false
	end

	local key = source(kind, size)
	if previous.key == key then
		return false
	end

	local nextEntry = acquire(kind, size)

	if mounted[root] ~= previous then
		releaseEntry(nextEntry)
		return false
	end

	local ok, problem = pcall(function()
		local label = root:FindFirstChild("Image") :: ImageLabel
		assert(label, "Mounted icon image is unavailable")
		label.ImageContent = nextEntry.content
		root:SetAttribute("PFXIconKind", kind)
		root:SetAttribute("PFXIconSize", size)
	end)

	if not ok then
		releaseEntry(nextEntry)
		error(problem)
	end

	-- A synchronous attribute observer may destroy or remaster the owner.
	if mounted[root] ~= previous then
		releaseEntry(nextEntry)
		return false
	end

	mounted[root] = nextEntry
	releaseEntry(previous)
	return true
end

function Image.inspect(root: Frame): EditableImage?
	local entry = mounted[root]
	return if entry then entry.image else nil
end

function Image.stats()
	local entries, references = 0, 0

	for _, entry in cache do
		entries += 1
		references += entry.references
	end

	return {
		entries = entries,
		references = references,
		pixelBytes = pixelBytes,
		encodedBytes = encodedBytes,
		decoderBytes = decoderBytes,
		knownRetainedBytes = encodedBytes + decoderBytes + pixelBytes,
		peakKnownBytes = peakKnownBytes,
		boundary = "encoded strings and declared pixel buffers; not total engine/GPU allocation",
	}
end

return Image
