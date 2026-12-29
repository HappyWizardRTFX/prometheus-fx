--!strict
local Image = require(script.Parent.IconImage)
local Scale = require(script.Parent.PanelScale)

local Icons = {}
local warned = false

type Mount = { button: GuiObject, kind: string, pixels: number, density: number }

local mounts: { [Frame]: Mount } = {}

local function masterFor(kind: string, pixels: number, button: GuiObject, density: number): number
	-- Studio does not expose the dock widget's monitor scale to plugins.
	return Image.best(kind, density * pixels * Scale.scaleOf(button))
end

local function refreshOne(root: Frame, mount: Mount)
	local master = masterFor(mount.kind, mount.pixels, mount.button, mount.density)
	if root:GetAttribute("PFXIconSize") ~= master then
		Image.remaster(root, mount.kind, master)
	end
end

local function remember(root: Frame, button: GuiObject, kind: string, pixels: number, density: number)
	mounts[root] = { button = button, kind = kind, pixels = pixels, density = density }
	root:SetAttribute("PFXIconLogicalSize", pixels)

	root:GetPropertyChangedSignal("Size"):Connect(function()
		local mount = mounts[root]
		if not mount or root.Size.X.Scale ~= 0 or root.Size.Y.Scale ~= 0 then
			return
		end

		local logicalPixels = math.max(root.Size.X.Offset, root.Size.Y.Offset)
		if logicalPixels <= 0 then
			return
		end

		mount.pixels = logicalPixels
		root:SetAttribute("PFXIconLogicalSize", logicalPixels)
		refreshOne(root, mount)
	end)

	root.Destroying:Once(function()
		mounts[root] = nil
	end)
end

function Icons.mount(
	button: GuiObject,
	kind: string,
	color: Color3,
	size: number?,
	masterDensity: number?,
	exactMaster: boolean?
): Frame
	local pixels, density = size or 24, masterDensity or 2
	assert(Image.has(kind, pixels), "Missing approved icon master: " .. kind .. "/" .. tostring(pixels))
	local master = if exactMaster then pixels else masterFor(kind, pixels, button, density)
	local ok, root = pcall(Image.mount, button, kind, color, master)
	if ok then
		root.Size = UDim2.fromOffset(pixels, pixels)

		if exactMaster then
			root:SetAttribute("PFXIconLogicalSize", pixels)
		else
			remember(root, button, kind, pixels, density)
		end

		return root
	end

	if not warned then
		warn("[PFX] Icon image backend unavailable: " .. tostring(root))
		warned = true
	end

	local legacy = require(script.Parent.LegacyIcons).mount(button, kind, color, pixels)

	if #legacy:GetChildren() == 0 then
		local glyph = Instance.new("TextLabel")
		glyph.Name, glyph.Text = "FallbackGlyph", "·"
		glyph.Size, glyph.BackgroundTransparency = UDim2.fromScale(1, 1), 1
		glyph.Font, glyph.TextSize, glyph.TextColor3 = Enum.Font.GothamBold, math.max(10, pixels), color
		glyph.Interactable, glyph.Parent = false, legacy
	end

	legacy:SetAttribute("PFXIconFallback", tostring(root))
	return legacy
end

function Icons.adopt(root: Frame, button: GuiObject, kind: string, color: Color3, pixels: number): Frame
	assert(not mounts[root], "Icon clone already has a scale owner")

	if not root:FindFirstChild("Image") then
		root:Destroy()
		return Icons.mount(button, kind, color, pixels)
	end

	local master = masterFor(kind, pixels, button, 2)
	local ok = pcall(Image.adopt, root, kind, color, master)
	if not ok then
		root:Destroy()
		return Icons.mount(button, kind, color, pixels)
	end

	root.Size = UDim2.fromOffset(pixels, pixels)
	remember(root, button, kind, pixels, 2)
	return root
end

function Icons.refresh(owner: Instance)
	for root, mount in mounts do
		if root.Parent and (root == owner or root:IsDescendantOf(owner)) then
			refreshOne(root, mount)
		end
	end
end

function Icons.liveCount(): number
	local count = 0

	for _ in mounts do
		count += 1
	end

	return count
end

function Icons.color(root: Frame, color: Color3)
	local image = root:FindFirstChild("Image")
	if image and image:IsA("ImageLabel") then
		image.ImageColor3 = color
	else
		local glyph = root:FindFirstChild("FallbackGlyph")
		if glyph and glyph:IsA("TextLabel") then
			glyph.TextColor3 = color
		end

		require(script.Parent.LegacyIcons).color(root, color)
	end
end

function Icons.scale(root: GuiObject, factor: number)
	local existing = root:FindFirstChild("DisplayScale")
	local transform = if existing then existing :: UIScale else Instance.new("UIScale")

	if not existing then
		transform.Name = "DisplayScale"
		transform.Parent = root
	end

	transform.Scale = factor
end

return Icons
