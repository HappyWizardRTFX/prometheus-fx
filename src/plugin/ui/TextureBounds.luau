--!strict
local Gui = require(script.Parent.Gui)
local Scale = require(script.Parent.PanelScale)
local Scope = require(script.Parent.Scope)

local Bounds = {}

local stops = { NumberSequenceKeypoint.new(0, 0) }

for i = 1, 7 do
	local time = i / 8
	local before = (i - 1) % 2
	table.insert(stops, NumberSequenceKeypoint.new(time - 0.001, before))
	table.insert(stops, NumberSequenceKeypoint.new(time, i % 2))
end

table.insert(stops, NumberSequenceKeypoint.new(1, 1))
local dashed = NumberSequence.new(stops)

function Bounds.new(canvas: Frame, image: ImageLabel, scope: Scope.Scope)
	local reference: GuiObject = image
	local matte, edge = {}, {}

	for i, name in { "Left", "Right", "Top", "Bottom" } do
		matte[i] = Gui.frame(canvas, {
			Name = "TextureMatte" .. name,
			BackgroundColor3 = Gui.colors.black,
			BackgroundTransparency = 0.6,
			Interactable = false,
			Visible = false,
			ZIndex = 3,
		})

		local halves = {}

		for half = 1, 2 do
			local line = Gui.frame(canvas, {
				Name = "TextureBoundary" .. name .. (if half == 1 then "" else "2"),
				BackgroundColor3 = Gui.tint("border", Gui.colors.border),
				BackgroundTransparency = 0.44,
				Interactable = false,
				Visible = false,
				ZIndex = 3,
			})
			line.AnchorPoint = if i == 2 then Vector2.xAxis elseif i == 4 then Vector2.yAxis else Vector2.zero

			local pattern = Instance.new("UIGradient")
			pattern.Rotation = if i <= 2 then 90 else 0
			pattern.Transparency = dashed
			pattern.Parent = line
			halves[half] = line
		end

		edge[i] = halves
	end

	local known, dark, enabled = false, false, true
	local lastExtent, lastImage, lastOrigin = Vector2.zero, Vector2.zero, Vector2.zero
	local lastKnown, lastDark, lastEnabled = false, false, true

	local function sync()
		local viewport = Scale.logicalSize(canvas)
		local size = Scale.logicalSize(reference, canvas)
		local origin = Scale.logicalPosition(reference, canvas)
		if
			viewport == lastExtent
			and size == lastImage
			and origin == lastOrigin
			and known == lastKnown
			and dark == lastDark
			and enabled == lastEnabled
		then
			return
		end

		lastExtent, lastImage, lastOrigin = viewport, size, origin
		lastKnown, lastDark, lastEnabled = known, dark, enabled
		local w, h = math.max(1, viewport.X), math.max(1, viewport.Y)
		local endpoint = origin + size
		local x0, y0 = math.clamp(origin.X / w, 0, 1), math.clamp(origin.Y / h, 0, 1)
		local x1, y1 = math.clamp(endpoint.X / w, 0, 1), math.clamp(endpoint.Y / h, 0, 1)
		local drawable = enabled and known and viewport.X > 0 and viewport.Y > 0 and size.X > 0 and size.Y > 0
		local e = 0.5
		local function shade(i: number, x: number, y: number, width: number, height: number)
			local frame = matte[i]
			local thickness = if i <= 2 then width * w else height * h
			frame.Visible = drawable and not dark and thickness > e and width > 0 and height > 0
			if frame.Visible then
				frame.Position, frame.Size = UDim2.fromScale(x, y), UDim2.fromScale(width, height)
			end
		end

		shade(1, 0, 0, x0, 1)
		shade(2, x1, 0, 1 - x1, 1)
		shade(3, x0, 0, x1 - x0, y0)
		shade(4, x0, y1, x1 - x0, 1 - y1)

		local function outline(i: number, x: number, y: number, shown: boolean)
			local vertical = i <= 2
			local halfSpan = (if vertical then y1 - y0 else x1 - x0) / 2
			local visible = drawable and dark and shown and halfSpan > 0

			for half, line in edge[i] do
				line.Visible = visible

				if visible then
					local offset = (half - 1) * halfSpan
					line.Position = UDim2.fromScale(
						x + (if vertical then 0 else offset),
						y + (if vertical then offset else 0)
					)

					line.Size = if vertical
						then UDim2.new(0, 1, halfSpan, 0)
						else UDim2.new(halfSpan, 0, 0, 1)
				end
			end
		end

		outline(1, x0, y0, origin.X > e and origin.X < w - e)
		outline(2, x1, y0, endpoint.X > e and endpoint.X < w - e)
		outline(3, x0, y0, origin.Y > e and origin.Y < h - e)
		outline(4, x0, y1, endpoint.Y > e and endpoint.Y < h - e)
	end

	local function watch(frame: GuiObject)
		scope:track(frame:GetPropertyChangedSignal("AbsoluteSize"):Connect(sync))
		scope:track(frame:GetPropertyChangedSignal("AbsolutePosition"):Connect(sync))
	end

	watch(canvas)
	watch(image)

	return {
		watch = watch,

		render = function(
			dimensionsKnown: boolean,
			darkBackground: boolean,
			edgesOn: boolean?,
			preview: GuiObject?
		)
			reference = preview or image
			known, dark, enabled = dimensionsKnown, darkBackground, edgesOn ~= false
			sync()
		end,
	}
end

return Bounds
