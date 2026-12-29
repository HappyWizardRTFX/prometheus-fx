--!strict
-- Native pixels cross this boundary once. Layout and gesture deltas use logical units.
-- PS0: AbsoluteSize includes the object's own UIScale; AbsolutePosition already includes
-- ancestor transforms. CanvasPosition is a native pixel displacement, not a layout offset.
local Scope = require(script.Parent.Scope)
local Sizes = require(script.Parent.Parent.editor.PanelSizes)

local Scale = {}
Scale.attribute = "PFXPanelScalePercent"

function Scale.panelRoot(owner: Instance?): GuiObject?
	local node = owner
	while node do
		if
			node:IsA("GuiObject")
			and node.Name == "PanelScaleRoot"
			and type(node:GetAttribute(Scale.attribute)) == "number"
		then
			return node
		end

		node = node.Parent
	end

	return nil
end

function Scale.factor(owner: Instance?): number
	local root = Scale.panelRoot(owner)
	return if root then (root:GetAttribute(Scale.attribute) :: number) / 100 else 1
end

type Entry = {
	epoch: number,
	value: number,
	connections: { RBXScriptConnection },
	transform: RBXScriptConnection?,
}

local entries: { [Instance]: Entry } = {}
local epoch = 0
local function invalidate()
	epoch += 1
end

local function entryFor(gui: GuiObject): Entry
	local old = entries[gui]
	if old then
		return old
	end

	local entry: Entry = { epoch = -1, value = 1, connections = {} }
	entries[gui] = entry

	local function watchTransform()
		if entry.transform then
			entry.transform:Disconnect()
			entry.transform = nil
		end

		local transform = gui:FindFirstChildOfClass("UIScale")
		if transform then
			entry.transform = transform:GetPropertyChangedSignal("Scale"):Connect(invalidate)
		end

		invalidate()
	end

	watchTransform()
	table.insert(
		entry.connections,
		gui.ChildAdded:Connect(function(child)
			if child:IsA("UIScale") then
				watchTransform()
			end
		end)
	)

	table.insert(
		entry.connections,
		gui.ChildRemoved:Connect(function(child)
			if child:IsA("UIScale") then
				watchTransform()
			end
		end)
	)

	table.insert(entry.connections, gui.AncestryChanged:Connect(invalidate))
	table.insert(
		entry.connections,
		gui.Destroying:Connect(function()
			entries[gui] = nil

			if entry.transform then
				entry.transform:Disconnect()
			end

			for _, connection in entry.connections do
				connection:Disconnect()
			end

			invalidate()
		end)
	)

	return entry
end

function Scale.scaleOf(gui: Instance): number
	if not gui:IsA("GuiObject") then
		return 1
	end

	local entry = entryFor(gui)
	if entry.epoch == epoch then
		return entry.value
	end

	local value = if gui.Parent then Scale.scaleOf(gui.Parent) else 1
	local transform = gui:FindFirstChildOfClass("UIScale")
	if transform then
		value *= transform.Scale
	end

	entry.value = math.max(0.0001, value)
	entry.epoch = epoch
	return entry.value
end

function Scale.invalidate()
	invalidate()
end

function Scale.cacheCount(): number
	local count = 0

	for _ in entries do
		count += 1
	end

	return count
end

function Scale.logicalSize(gui: GuiBase2d, reference: GuiBase2d?): Vector2
	return gui.AbsoluteSize / Scale.scaleOf(reference or gui)
end

-- Fractional UDim components preserve a fixed native stroke width under UIScale.
function Scale.pixelFraction(surface: GuiBase2d, pixels: number): Vector2
	local size = surface.AbsoluteSize
	return Vector2.new(pixels / math.max(1, size.X), pixels / math.max(1, size.Y))
end

export type PixelFrame = { origin: Vector2, size: Vector2, scale: number }

-- Reading layout between writes makes Studio resolve it again. Take one frame before painting.
function Scale.pixelFrame(surface: GuiBase2d): PixelFrame
	return { origin = surface.AbsolutePosition, size = surface.AbsoluteSize, scale = Scale.scaleOf(surface) }
end

-- Center of a box with whole native edges, relative to the surface in native pixels.
-- Boxes whose widths share parity keep equal margins around this center.
function Scale.pixelCenter(frame: PixelFrame, point: Vector2, pixels: number): Vector2
	local origin, half = frame.origin, pixels / 2
	local native = origin + point * frame.scale
	return Vector2.new(math.round(native.X - half) + half, math.round(native.Y - half) + half) - origin
end

function Scale.toLocal(pixel: Vector2, surface: GuiBase2d): Vector2
	return (pixel - surface.AbsolutePosition) / Scale.scaleOf(surface)
end

function Scale.fromLocal(point: Vector2, surface: GuiBase2d): Vector2
	return surface.AbsolutePosition + point * Scale.scaleOf(surface)
end

-- Without a reference, comparisons require the same transform. Cross-surface layout
-- supplies its destination explicitly, including popup anchors and numeric ladders.
function Scale.logicalPosition(gui: GuiBase2d, reference: GuiBase2d?): Vector2
	return if reference
		then Scale.toLocal(gui.AbsolutePosition, reference)
		else gui.AbsolutePosition / Scale.scaleOf(gui)
end

function Scale.mapPoint(point: Vector2, from: GuiBase2d, to: GuiBase2d): Vector2
	return Scale.toLocal(Scale.fromLocal(point, from), to)
end

function Scale.mousePosition(widget: DockWidgetPluginGui): Vector2
	return widget:GetRelativeMousePosition()
end

function Scale.canvasPosition(scroller: ScrollingFrame): Vector2
	return scroller.CanvasPosition / Scale.scaleOf(scroller)
end

function Scale.viewportSize(scroller: ScrollingFrame): Vector2
	return scroller.AbsoluteWindowSize / Scale.scaleOf(scroller)
end

function Scale.setCanvasPosition(scroller: ScrollingFrame, position: Vector2)
	scroller.CanvasPosition = position * Scale.scaleOf(scroller)
end

function Scale.attach(host: GuiBase2d, scope: Scope.Scope)
	local root = Instance.new("Frame")
	root.Name, root.BackgroundTransparency, root.BorderSizePixel = "PanelScaleRoot", 1, 0
	root.Size, root.ClipsDescendants = UDim2.fromScale(1, 1), true
	root.Parent = host
	scope:own(root)

	local transform = Instance.new("UIScale")
	transform.Name, transform.Parent = "PanelScale", root
	local selected, applied, maximum = 100, 1, Sizes.maximum / 100
	local lastExtent = Vector2.new(-1, -1)
	local changed: (() -> ())? = nil
	local pending: RBXScriptConnection? = nil
	local function schedule()
		if pending or not changed then
			return
		end

		pending = game:GetService("RunService").Heartbeat:Once(function()
			pending = nil

			if not scope.destroyed and changed then
				changed()
			end
		end)
	end

	local function reconcile(): boolean
		if scope.destroyed or not root.Parent then
			return false
		end

		local size = host.AbsoluteSize

		-- R441 requires the requested100/150/200 transforms at every test width.
		-- Compact layout owns fitting; silently shrinking the transform hides it.
		local limit = Sizes.maximum / 100
		local nextScale = math.min(selected / 100, limit)
		local dirty = applied ~= nextScale or maximum ~= limit or size ~= lastExtent

		maximum, lastExtent = limit, size
		root:SetAttribute("PFXPanelScaleMaximum", math.round(limit * 100))

		if applied ~= nextScale or root:GetAttribute(Scale.attribute) == nil then
			local shrinking = nextScale < applied
			applied = nextScale

			-- Keep the clipped root at least as large as the host at both native
			-- property notifications. Shrinking the transform first exposed a gap.
			Scale.invalidate()

			if shrinking then
				root.Size = UDim2.fromScale(1 / applied, 1 / applied)
				transform.Scale = applied
			else
				transform.Scale = applied
				root.Size = UDim2.fromScale(1 / applied, 1 / applied)
			end

			root:SetAttribute(Scale.attribute, math.round(applied * 100))
			Scale.invalidate()
		end

		if dirty then
			schedule()
		end

		return dirty
	end

	scope:track(host:GetPropertyChangedSignal("AbsoluteSize"):Connect(reconcile))
	scope:addCleanup(function()
		if pending then
			pending:Disconnect()
			pending = nil
		end

		changed = nil
	end)

	reconcile()

	return {
		root = root,
		transform = transform,

		set = function(value: number): boolean
			if scope.destroyed or value ~= value or math.abs(value) == math.huge then
				return false
			end

			local normalized = Sizes.normalize(value)
			local dirty = selected ~= normalized
			selected = normalized
			root:SetAttribute("PFXPanelScaleSelected", selected)
			reconcile()

			if dirty then
				schedule()
			end

			return dirty
		end,

		reconcile = reconcile,

		selected = function()
			return selected
		end,

		applied = function()
			return transform.Scale
		end,

		maximum = function()
			return maximum
		end,

		onChange = function(callback: () -> ())
			changed = callback
		end,
	}
end

return Scale
