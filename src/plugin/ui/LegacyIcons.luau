--!strict
local Gui = require(script.Parent.Gui)
local Geometry = require(script.Parent.IconGeometry)
local IconRender = require(script.Parent.IconRender)

local Icons = {}

local function line(parent: Frame, a: Vector2, b: Vector2, color: Color3, thickness: number?)
	local delta = b - a
	Gui.frame(parent, {
		Name = "Stroke",
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromOffset((a.X + b.X) / 2, (a.Y + b.Y) / 2),
		Size = UDim2.fromOffset(delta.Magnitude, thickness or 1.5),
		Rotation = math.deg(math.atan2(delta.Y, delta.X)),
		BackgroundColor3 = color,
		ZIndex = parent.ZIndex,
	})
end

type Stroke = (x1: number, y1: number, x2: number, y2: number) -> ()

-- Every icon is drawn on a field of 24 by 24.
local drawings: { [string]: (stroke: Stroke, root: Frame, color: Color3) -> () } = {
	Play = function(stroke)
		stroke(8, 5, 19, 12)
		stroke(19, 12, 8, 19)
		stroke(8, 19, 8, 5)
	end,

	Trash = function(stroke)
		stroke(5, 6, 19, 6)
		stroke(9, 6, 9, 3)
		stroke(9, 3, 15, 3)
		stroke(15, 3, 15, 6)
		stroke(7, 9, 7, 20)
		stroke(7, 20, 17, 20)
		stroke(17, 20, 17, 9)
		stroke(10, 10, 10, 17)
		stroke(14, 10, 14, 17)
	end,

	Emitter = function(stroke)
		stroke(8, 18, 16, 18)
		stroke(12, 15, 12, 5)
		stroke(8, 13, 5, 7)
		stroke(16, 13, 19, 7)
	end,

	CreateEffect = function(stroke)
		stroke(8, 3, 8, 13)
		stroke(3, 8, 13, 8)
		stroke(15, 12, 15, 22)
		stroke(10, 17, 20, 17)
		stroke(19, 3, 19, 7)
		stroke(17, 5, 21, 5)
	end,

	ChevronDown = function(stroke)
		stroke(8, 11, 12, 15)
		stroke(12, 15, 16, 11)
	end,

	ChevronRight = function(stroke)
		stroke(10, 6, 16, 12)
		stroke(16, 12, 10, 18)
	end,

	Texture = function(stroke)
		stroke(3, 4, 21, 4)
		stroke(21, 4, 21, 20)
		stroke(21, 20, 3, 20)
		stroke(3, 20, 3, 4)
		stroke(4, 18, 10, 11)
		stroke(10, 11, 14, 15)
		stroke(14, 15, 18, 10)
		stroke(18, 10, 21, 14)
	end,

	FitAll = function(_stroke, root, color)
		for _, signs in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
			local tip = Vector2.new(12 + signs.X * 7, 12 + signs.Y * 7)
			line(root, Vector2.new(12 + signs.X * 2, 12 + signs.Y * 2), tip, color)
			line(root, tip, tip - Vector2.new(signs.X * 5, 0), color)
			line(root, tip, tip - Vector2.new(0, signs.Y * 5), color)
		end
	end,

	FitSelection = function(stroke, root, color)
		for _, signs in { Vector2.new(-1, -1), Vector2.new(1, -1), Vector2.new(-1, 1), Vector2.new(1, 1) } do
			local corner = Vector2.new(12 + signs.X * 8, 12 + signs.Y * 8)
			line(root, corner, corner - Vector2.new(signs.X * 4, 0), color)
			line(root, corner, corner - Vector2.new(0, signs.Y * 4), color)
		end

		stroke(9, 9, 15, 9)
		stroke(15, 9, 15, 15)
		stroke(15, 15, 9, 15)
		stroke(9, 15, 9, 9)
	end,

	Snap = function(stroke, root, color)
		stroke(6, 5, 6, 13)
		stroke(18, 5, 18, 13)
		stroke(6, 5, 9, 5)
		stroke(18, 5, 15, 5)
		stroke(9, 5, 9, 13)
		stroke(15, 5, 15, 13)

		for i = 0, 7 do
			local a, b = i * math.pi / 8, (i + 1) * math.pi / 8
			line(
				root,
				Vector2.new(12 + 6 * math.cos(a), 13 + 6 * math.sin(a)),
				Vector2.new(12 + 6 * math.cos(b), 13 + 6 * math.sin(b)),
				color
			)

			line(
				root,
				Vector2.new(12 + 3 * math.cos(a), 13 + 3 * math.sin(a)),
				Vector2.new(12 + 3 * math.cos(b), 13 + 3 * math.sin(b)),
				color
			)
		end

		stroke(6, 9, 9, 9)
		stroke(15, 9, 18, 9)
	end,

	Pin = function(stroke)
		stroke(8, 4, 16, 4)
		stroke(8, 4, 9, 9)
		stroke(16, 4, 15, 9)
		stroke(9, 9, 6, 14)
		stroke(15, 9, 18, 14)
		stroke(6, 14, 18, 14)
		stroke(12, 14, 12, 22)
	end,

	Reset = function(stroke)
		for i = 0, 11 do
			local a, b = math.pi / 4 + i * math.pi * 1.5 / 12, math.pi / 4 + (i + 1) * math.pi * 1.5 / 12
			stroke(12 + 7 * math.cos(a), 12 + 7 * math.sin(a), 12 + 7 * math.cos(b), 12 + 7 * math.sin(b))
		end

		stroke(7, 7, 7, 2)
		stroke(7, 7, 2, 7)
	end,

	Crossing = function(stroke)
		stroke(3, 17, 8, 12)
		stroke(8, 12, 13, 17)
		stroke(13, 17, 8, 22)
		stroke(8, 22, 3, 17)
		stroke(12, 17, 17, 12)
		stroke(17, 12, 22, 17)
		stroke(22, 17, 17, 22)
		stroke(17, 22, 12, 17)
		stroke(5, 10, 8, 5)
		stroke(8, 5, 16, 5)
		stroke(16, 5, 20, 10)
		stroke(16, 9, 20, 10)
		stroke(20, 10, 20, 6)
	end,

	DragValues = function(stroke)
		stroke(4, 4, 20, 4)
		stroke(20, 4, 20, 11)
		stroke(20, 11, 4, 11)
		stroke(4, 11, 4, 4)
		stroke(8, 7, 10, 7)
		stroke(14, 7, 16, 7)
		stroke(12, 11, 12, 16)
		stroke(8, 19, 12, 15)
		stroke(12, 15, 16, 19)
		stroke(16, 19, 12, 23)
		stroke(12, 23, 8, 19)
	end,

	Look = function(_stroke, root, color)
		for _, radius in { 3, 6, 9 } do
			local ring = Gui.frame(root, {
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset(12, 12),
				Size = UDim2.fromOffset(radius * 2, radius * 2),
				BackgroundTransparency = 1,
				ZIndex = root.ZIndex,
			})
			Gui.corner(ring, radius)
			Gui.stroke(ring, color, 1)
		end
	end,

	Bump = function(stroke)
		stroke(3, 5, 21, 5)
		stroke(8, 10, 16, 10)
		stroke(12, 13, 12, 21)
	end,

	LifeStrip = function(_stroke, root, color)
		for i, radius in { 2, 3, 4 } do
			local dot = Gui.frame(root, {
				Position = UDim2.fromOffset(i * 7 - 5, 12 - radius),
				Size = UDim2.fromOffset(radius * 2, radius * 2),
				BackgroundColor3 = color,
				ZIndex = root.ZIndex,
			})
			Gui.corner(dot, radius)
		end
	end,

	Editing = function(stroke)
		stroke(5, 18, 17, 6)
		stroke(17, 6, 20, 9)
		stroke(20, 9, 8, 21)
		stroke(8, 21, 5, 18)
	end,

	SimpleView = function(stroke)
		stroke(3, 4, 21, 4)
		stroke(21, 4, 21, 20)
		stroke(21, 20, 3, 20)
		stroke(3, 20, 3, 4)
		stroke(3, 9, 21, 9)
		stroke(8, 9, 8, 20)
	end,

	TimelineView = function(stroke)
		stroke(3, 19, 21, 19)
		stroke(6, 5, 6, 16)
		stroke(12, 5, 12, 16)
		stroke(19, 3, 19, 21)
	end,

	Timer = function(stroke)
		stroke(9, 3, 15, 3)
		stroke(12, 3, 12, 7)
		stroke(6, 8, 18, 8)
		stroke(18, 8, 18, 20)
		stroke(18, 20, 6, 20)
		stroke(6, 20, 6, 8)
		stroke(12, 11, 12, 15)
		stroke(12, 15, 15, 15)
	end,
}

-- Small vector glyphs are constructed once. They need no uploaded image assets.
function Icons.mount(button: GuiObject, kind: string, color: Color3, size: number?): Frame
	if Geometry[kind] then
		return IconRender.render(button, kind, color, size or 24)
	end

	local root = Gui.frame(button, {
		Name = kind .. "Icon",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(24, 24),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = button.ZIndex + 1,
	})

	local function stroke(x1: number, y1: number, x2: number, y2: number)
		line(root, Vector2.new(x1, y1), Vector2.new(x2, y2), color)
	end

	local draw = drawings[kind]
	if draw then
		draw(stroke, root, color)
	end

	return root
end

function Icons.template(button: TextButton, evaluate: (number) -> number, color: Color3): Frame
	local root = Gui.frame(button, {
		Name = "TemplateIcon",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(22, 22),
		AnchorPoint = Vector2.new(0.5, 0.5),
		Position = UDim2.fromScale(0.5, 0.5),
		ZIndex = button.ZIndex + 1,
	})

	local path = Instance.new("Path2D")
	local controls = {}

	for i = 0, 16 do
		local t = i / 16
		table.insert(controls, Path2DControlPoint.new(UDim2.fromOffset(3 + 16 * t, 19 - 16 * evaluate(t))))
	end

	path:SetControlPoints(controls)
	path.Color3, path.Thickness, path.ZIndex, path.Parent = color, 1.5, root.ZIndex, root
	return root
end

function Icons.color(root: Frame, color: Color3)
	for _, child in root:GetDescendants() do
		if child:IsA("Frame") then
			child.BackgroundColor3 = color
		elseif child:IsA("Path2D") then
			child.Color3 = color
		elseif child:IsA("UIStroke") then
			child.Color = color
		end
	end
end

return Icons
