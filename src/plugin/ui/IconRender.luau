--!strict
local Gui = require(script.Parent.Gui)
local Geometry = require(script.Parent.IconGeometry)

local Render = {}

local function path(
	root: Frame,
	points: { { number } },
	closed: boolean,
	color: Color3,
	k: number,
	width: number
)
	local stroke = Instance.new("Path2D")
	stroke.Name = "IconPath"
	local controls = {}

	for _, point in points do
		table.insert(
			controls,
			Path2DControlPoint.new(
				UDim2.fromOffset(point[1] * k, point[2] * k),
				UDim2.fromOffset((point[3] or 0) * k, (point[4] or 0) * k),
				UDim2.fromOffset((point[5] or 0) * k, (point[6] or 0) * k)
			)
		)
	end

	if closed then
		local supported = pcall(function()
			stroke.Closed = true
		end)
		if not supported then
			table.insert(controls, controls[1])
		end
	end

	stroke:SetControlPoints(controls)
	stroke.Color3, stroke.Thickness, stroke.ZIndex = color, math.max(1.5, width * k), root.ZIndex
	stroke.Parent = root
end

local function rounded(args: { number }): { { number } }
	local x, y, w, h, r = args[1], args[2], args[3], args[4], args[5]
	local c = r * 0.5523

	return {
		{ x + r, y, -c, 0 },
		{ x + w - r, y, 0, 0, c, 0 },
		{ x + w, y + r, 0, -c },
		{ x + w, y + h - r, 0, 0, 0, c },
		{ x + w - r, y + h, c, 0 },
		{ x + r, y + h, 0, 0, -c, 0 },
		{ x, y + h - r, 0, c },
		{ x, y + r, 0, 0, 0, -c },
	}
end

function Render.render(parent: GuiObject, kind: string, color: Color3, size: number): Frame
	local primitives = assert(Geometry[kind], "Unknown approved icon")
	local k = size / 24

	local root = Gui.frame(parent, {
		Name = kind .. "Icon",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(size, size),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = parent.ZIndex + 1,
		Interactable = false,
	})

	for _, primitive in primitives do
		local args = primitive.args or {}

		if primitive.kind == "path" then
			path(
				root,
				assert(primitive.pts, "Icon path requires points"),
				primitive.closed == true,
				color,
				k,
				primitive.w or 2
			)
		elseif primitive.kind == "rrect" then
			path(root, rounded(args), true, color, k, primitive.w or 2)
		elseif primitive.kind == "circle" then
			local x, y, r = args[1], args[2], args[3]
			local c = r * 0.5523
			local points = {
				{ x, y - r, -c, 0, c, 0 },
				{ x + r, y, 0, -c, 0, c },
				{ x, y + r, c, 0, -c, 0 },
				{ x - r, y, 0, c, 0, -c },
			}
			path(root, points, true, color, k, primitive.w or 2)
		elseif primitive.kind == "dot" then
			local diameter = math.max(2, math.floor(2 * args[3] * k + 0.5))
			local dot = Gui.frame(root, {
				Name = "IconDot",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(args[1] * k, args[2] * k),
				Size = UDim2.fromOffset(diameter, diameter),
				BackgroundColor3 = color,
				Interactable = false,
				ZIndex = root.ZIndex,
			})

			local corner = Instance.new("UICorner")
			corner.CornerRadius = UDim.new(0.5, 0)
			corner.Parent = dot
		elseif primitive.kind == "fill" then
			local points = assert(primitive.pts, "Icon fill requires vertices")
			local low, high = math.huge, -math.huge

			for _, p in points do
				low, high = math.min(low, p[2] * k), math.max(high, p[2] * k)
			end

			for row = math.ceil(low), math.floor(high) - 1 do
				local intersections = {}
				local y = row + 0.5

				for i, a in points do
					local b = points[i % #points + 1]
					local ay, by = a[2] * k, b[2] * k
					if (ay <= y and by > y) or (by <= y and ay > y) then
						table.insert(intersections, (a[1] + (b[1] - a[1]) * (y - ay) / (by - ay)) * k)
					end
				end

				if #intersections >= 2 then
					table.sort(intersections)

					local left, right =
						math.round(intersections[1]), math.round(intersections[#intersections])

					Gui.frame(root, {
						Name = "IconFill",
						Position = UDim2.fromOffset(left, row),
						Size = UDim2.fromOffset(math.max(1, right - left), 1),
						BackgroundColor3 = color,
						Interactable = false,
						ZIndex = root.ZIndex,
					})
				end
			end
		end
	end

	return root
end

return Render
