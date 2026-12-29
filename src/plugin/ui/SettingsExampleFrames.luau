--!strict
local MouseGestures = require(script.Parent.Parent.editor.MouseGestures)
local Gui = require(script.Parent.Gui)
local Theme = require(script.Parent.ThemeRegistry)
local Icons = require(script.Parent.Icons)

local Frames = {}

export type Spec = { title: string, field: string, caption: string, variants: { { string } } }

local booleanChoices = { { "false", "Off" }, { "true", "On" } }
local specs: { [string]: Spec } = {
	EdgeBehavior = {
		title = "When a key goes past the edge",
		field = "edgeBehavior",
		caption = "Drag a key past the top of the graph.",
		variants = { { "Grow", "Grow" }, { "Free", "Let it go" }, { "Stop", "Stop" } },
	},
	ShapeBar = {
		title = "Key shape bar",
		field = "keyShapeBar",
		caption = "The shape bar sits below the graph.",
		variants = booleanChoices,
	},
	LifeStrip = {
		title = "Particle life strip",
		field = "lifeStrip",
		caption = "Follow one particle from birth to death above the graph.",
		variants = { { "Off", "Off" }, { "Schematic", "One particle" }, { "Texture", "Emitter texture" } },
	},
	KeepRange = { title = "Keep in range", field = "keepInRange", caption = "", variants = booleanChoices },
	Crossing = {
		title = "Keys can pass each other",
		field = "crossing",
		caption = "Drag one key toward its neighbour.",
		variants = booleanChoices,
	},
	DragValues = {
		title = "Show numbers while dragging",
		field = "dragValues",
		caption = "See the value beside the key as it moves.",
		variants = booleanChoices,
	},
	Bump = {
		title = "Bump at limits",
		field = "bumpAtLimits",
		caption = "A short line flashes where the key hits its limit.",
		variants = booleanChoices,
	},
	ModeFeedback = {
		title = "Ripple keys",
		field = "modeFeedback",
		caption = "A ring marks a key whose shape changed.",
		variants = booleanChoices,
	},
	RefitOnRelease = {
		title = "Refit after I let go",
		field = "refitOnRelease",
		caption = "Release a key beyond the graph to bring it back into view.",
		variants = { { "drag", "While dragging" }, { "false", "Stays outside" }, { "true", "After release" } },
	},
}

for _, spec in MouseGestures.rows do
	if spec.kind == "modifier" then
		local variants = {}

		for _, v in MouseGestures.options(spec) do
			table.insert(variants, { v, MouseGestures.label(v) })
		end

		specs["Mouse_" .. spec.id] =
			{ title = spec.title, field = spec.id, caption = spec.hint, variants = variants }
	end
end

Frames.specs = specs

function Frames.label(
	parent: GuiObject,
	name: string,
	message: string,
	x: number,
	y: number,
	w: number,
	h: number
): TextLabel
	return Gui.label(parent, {
		Name = name,
		Text = message,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(w, h),
		TextSize = 10,
		TextXAlignment = Enum.TextXAlignment.Center,
		Interactable = false,
		ZIndex = 116,
	})
end

function Frames.curve(parent: Frame, points: { Vector2 }, color: Color3 | Theme.ColorRef)
	for i, p in points do
		if i > 1 then
			local a = points[i - 1]
			local d = p - a
			Gui.frame(parent, {
				Name = "CurveSegment",
				AnchorPoint = Vector2.new(0.5, 0.5),
				Position = UDim2.fromOffset((p.X + a.X) / 2, (p.Y + a.Y) / 2),
				Rotation = math.deg(math.atan2(d.Y, d.X)),
				Size = UDim2.fromOffset(d.Magnitude, 1.5),
				BackgroundColor3 = color,
				Interactable = false,
				ZIndex = 114,
			})
		end

		local key = Gui.frame(parent, {
			Name = "Key",
			AnchorPoint = Vector2.new(0.5, 0.5),
			Position = UDim2.fromOffset(p.X, p.Y),
			Size = UDim2.fromOffset(5, 5),
			BackgroundColor3 = color,
			Interactable = false,
			ZIndex = 115,
		})
		Gui.corner(key, 3)
	end
end

local function region(
	parent: GuiObject,
	name: string,
	x: number,
	y: number,
	width: number,
	height: number,
	color: Color3 | Theme.ColorRef,
	alpha: number?
): Frame
	return Gui.frame(parent, {
		Name = name,
		Position = UDim2.fromOffset(x, y),
		Size = UDim2.fromOffset(width, height),
		BackgroundColor3 = color,
		BackgroundTransparency = alpha or 0,
		Interactable = false,
		ClipsDescendants = true,
		ZIndex = 113,
	})
end

local function mark(parent: GuiObject, kind: string, x: number, y: number, size: number)
	local glyph = Icons.mount(parent, kind, Gui.colors.muted, size)
	glyph.Position = UDim2.fromOffset(x, y)
	return glyph
end

local function particleStrip(scene: Frame, width: number, mode: string, sample: ImageLabel?)
	if mode == "Off" then
		return
	end

	local strip = region(scene, "LifeStrip", 3, 2, width - 6, 12, Gui.colors.panel)

	for i, n in { 3, 5, 8, 7, 4 } do
		local x = (i - 0.5) * (width - 6) / 5

		if mode == "Texture" and sample and sample.IsLoaded then
			local image = Instance.new("ImageLabel")
			image.Name = "CachedTexture"
			image.BackgroundTransparency = 1
			image.ImageContent = sample.ImageContent
			image.Size, image.Position =
				UDim2.fromOffset(n + 2, n + 2), UDim2.fromOffset(x - n / 2, 5 - n / 2)
			image.ImageTransparency, image.ZIndex, image.Interactable = math.abs(i - 3) * 0.15, 115, false
			image.Parent = strip
		elseif mode == "Texture" then
			local glyph = mark(strip, "Texture", x, 6, 12)
			glyph.Size = UDim2.fromOffset(n + 2, n + 2)
		else
			local dot = region(
				strip,
				"ParticleAge" .. i,
				x - n / 2,
				6 - n / 2,
				n,
				n,
				Gui.colors.text,
				math.abs(i - 3) * 0.16
			)
			Gui.corner(dot, n)
		end
	end
end

function Frames.selected(id: string, prefs: any): string
	if string.sub(id, 1, 6) == "Mouse_" then
		return MouseGestures.value(specs[id].field, prefs.mouse)
	end

	if id == "LifeStrip" then
		return if not prefs.lifeStrip
			then "Off"
			else if prefs.lifeStripTexture then "Texture" else "Schematic"
	end

	return tostring(prefs[specs[id].field])
end

-- What one example draws in. The three points are the usual curve.
type Example = {
	scene: Frame,
	w: number,
	choice: string,
	on: boolean,
	sample: ImageLabel?,
	a: Vector2,
	center: Vector2,
	b: Vector2,
}

-- Each example draws its own details. It can move the points of the curve,
-- or return true when it has drawn a curve of its own.
local examples: { [string]: (example: Example) -> boolean? } = {
	EdgeBehavior = function(example)
		local scene, w, choice = example.scene, example.w, example.choice
		if choice == "Grow" then
			region(
				scene,
				"ExtendedRange",
				1,
				1,
				w - 2,
				7,
				Gui.tint("accent", Gui.colors.accent, nil, true),
				0.65
			)
		end

		example.b = Vector2.new(w - 9, if choice == "Free" then -9 else if choice == "Stop" then 3 else 7)

		if choice == "Stop" then
			region(scene, "Limit", 1, 2, w - 2, 1, Gui.colors.muted)
		end

		return false
	end,

	KeepRange = function(example)
		local scene, w, on = example.scene, example.w, example.on
		local h = 39
		region(scene, "Limit", 0, 6, w, 1, Gui.colors.dim)

		Frames.curve(
			scene,
			if on
				then {
					Vector2.new(4, h - 4),
					Vector2.new(w * 0.45, 9),
					Vector2.new(w * 0.58, 6.5),
					Vector2.new(w - 5, 6.5),
				}
				else {
					Vector2.new(4, h - 4),
					Vector2.new(w * 0.5, 2),
					Vector2.new(w * 0.66, 0),
					Vector2.new(w - 5, 6.5),
				},
			Gui.colors.curve
		)

		return true
	end,

	Crossing = function(example)
		local scene, w, on, a, b = example.scene, example.w, example.on, example.a, example.b
		local x = if on then w * 0.71 else w * 0.48
		local other = Vector2.new(w * 0.5, 27)
		local moving = Vector2.new(x, 11)
		local points = { a, other, moving, b }
		table.sort(points, function(left, right)
			return left.X < right.X
		end)

		Frames.curve(scene, points, Gui.colors.curve)
		local key = region(scene, "MovingKey", moving.X - 2, moving.Y - 2, 5, 5, Gui.colors.point)
		Gui.corner(key, 3)
		key.ZIndex = 116

		return true
	end,

	RefitOnRelease = function(example)
		local w, on = example.w, example.on
		example.b = Vector2.new(w - 5, if on then 6 else -10)

		return false
	end,

	LifeStrip = function(example)
		local scene, w, choice, sample = example.scene, example.w, example.choice, example.sample
		particleStrip(scene, w, choice, sample)
		example.a, example.center, example.b =
			Vector2.new(5, 34), Vector2.new(w * 0.48, 21), Vector2.new(w - 5, 29)

		return false
	end,

	ShapeBar = function(example)
		local scene, w, on = example.scene, example.w, example.on
		if on then
			local bar = region(scene, "ShapeBar", 2, 24, w - 3, 14, Gui.colors.panel)

			for i, kind in { "Auto", "Linear", "Constant", "Break", "Weighted" } do
				mark(bar, kind, (i - 0.5) * (w - 3) / 5, 7, 12)
			end
		end

		example.a, example.center, example.b =
			Vector2.new(4, 20), Vector2.new(w * 0.42, 9), Vector2.new(w - 5, 18)

		return false
	end,

	Bump = function(example)
		local scene, w, on = example.scene, example.w, example.on
		example.center = Vector2.new(w * 0.55, 6)
		region(scene, "Limit", 0, 4, w, 1, Gui.colors.dim)

		if on then
			local bumpWidth = if w < 120 then math.round(w * 0.3) else 44
			local line = region(scene, "LimitBump", example.center.X, 4, bumpWidth, 3, Gui.colors.limit)
			line.AnchorPoint = Vector2.new(0.5, 0.5)

			local fade = Instance.new("UIGradient")
			fade.Transparency = NumberSequence.new({
				NumberSequenceKeypoint.new(0, 1),
				NumberSequenceKeypoint.new(0.25, 0.45),
				NumberSequenceKeypoint.new(0.5, 0),
				NumberSequenceKeypoint.new(0.75, 0.45),
				NumberSequenceKeypoint.new(1, 1),
			})
			fade.Parent = line
		end

		return false
	end,

	ModeFeedback = function(example)
		local scene, on, center = example.scene, example.on, example.center
		if not on then
			return false
		end

		local ring = region(
			scene,
			"Ripple",
			center.X - 8,
			center.Y - 8,
			16,
			16,
			Gui.tint("accent", Gui.colors.accent, nil, true),
			1
		)
		Gui.corner(ring, 8)
		Gui.stroke(ring, Gui.tint("accent", Gui.colors.accent, nil, true), 1)

		return false
	end,
}

local function drawMouse(scene: Frame, w: number, id: string, choice: string)
	local gesture = specs[id].field
	if gesture == "small" or gesture == "big" then
		Frames.label(
			scene,
			"WheelStep",
			if choice == "Off" then "1.0" elseif gesture == "small" then "1.01" else "2.0",
			0,
			10,
			w,
			18
		)
	elseif gesture == "copy" then
		region(scene, "OriginalStop", w * 0.22, 14, 8, 12, Gui.tint("accent", Gui.colors.accent, nil, true))

		if choice ~= "Off" then
			region(scene, "CopiedStop", w * 0.68, 14, 8, 12, Gui.tint("accent", Gui.colors.accent, nil, true))
		end
	else
		local a, b = Vector2.new(3, 25), Vector2.new(w - 3, 9)
		local y = if gesture == "axis" or gesture == "level" then 25 else 13

		if gesture == "level" and choice ~= "Off" then
			region(scene, "Level", 2, y, w - 4, 1, Gui.colors.muted)
		end

		if gesture == "preserve" and choice ~= "Off" then
			Frames.curve(
				scene,
				{ a - Vector2.new(0, 6), b - Vector2.new(0, 6) },
				Gui.tint("accent", Gui.colors.accent, nil, true)
			)
		end

		Frames.curve(scene, { a, Vector2.new(w / 2, if choice == "Off" then 17 else y), b }, Gui.colors.curve)
	end
end

function Frames.draw(
	parent: Frame,
	id: string,
	choice: string,
	width: number,
	_prefs: any,
	sample: ImageLabel?
)
	local scene = region(parent, "Diagram", 1, 1, math.max(1, width - 2), 39, Gui.colors.canvas)
	local w = math.max(12, width - 5)

	if string.sub(id, 1, 6) == "Mouse_" then
		drawMouse(scene, w, id, choice)
		return
	end

	local on = choice == "true"
	local example: Example = {
		scene = scene,
		w = w,
		choice = choice,
		on = on,
		sample = sample,
		a = Vector2.new(6, 31),
		center = Vector2.new(w * 0.49, 18),
		b = Vector2.new(w - 4, 20),
	}

	local drawExample = examples[id]
	if drawExample and drawExample(example) then
		return
	end

	local center = example.center
	Frames.curve(scene, { example.a, center, example.b }, Gui.colors.curve)

	if id == "DragValues" and on then
		local tag = Frames.label(scene, "DragValue", "0.42", center.X + 2, center.Y - 16, 28, 14)
		tag.BackgroundColor3, tag.BackgroundTransparency = Gui.colors.panel, 0
	end
end

return Frames
