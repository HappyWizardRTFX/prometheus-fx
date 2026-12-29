--!strict
local DarkInk = require(script.Parent.ThemeTokens).dark

-- Actual text/background pairs, including nested neutral surfaces and CanvasGroup opacity.
local Tint = require(script.Parent.Parent.editor.ThemeTint)

local Contrast = {}

type Surface = { object: GuiObject, behind: number, transparency: number }
type Layer = { object: CanvasGroup, behind: number }

type Pair = {
	object: TextLabel | TextBox | TextButton,
	surface: number,
	minimum: number,
	groups: { Layer },
}

export type Read = (GuiObject, boolean) -> Color3

local function shown(object: Instance, root: Instance): boolean
	local node: Instance? = object
	while node and node ~= root do
		if node:IsA("GuiObject") and not node.Visible then
			return false
		end

		node = node.Parent
	end

	return true
end

function Contrast.new(root: Instance, read: Read, minimum: ((Instance) -> number)?): (() -> boolean, number)
	-- A synchronous palette search changes candidate colors only. Collect the
	-- fixed ancestor paths once, then read current candidate colors on each probe.
	local surfaces: { Surface } = {}
	local indices: { [Instance]: number } = {}
	local function index(object: Instance?): number
		if not object then
			return 0
		end

		local existing: number? = indices[object]
		if existing then
			return existing
		end

		local behind = index(object.Parent)

		if object:IsA("GuiObject") then
			table.insert(
				surfaces,
				{ object = object, behind = behind, transparency = object.BackgroundTransparency }
			)

			indices[object] = #surfaces
			return #surfaces
		end

		indices[object] = behind
		return behind
	end

	local pairs: { Pair } = {}

	for _, instance in root:GetDescendants() do
		if
			(instance:IsA("TextLabel") or instance:IsA("TextBox") or instance:IsA("TextButton"))
			and instance.Text ~= ""
			and shown(instance, root)
		then
			local groups: { Layer } = {}
			local node = instance.Parent
			while node and node ~= root do
				if node:IsA("CanvasGroup") then
					table.insert(groups, { object = node, behind = index(node.Parent) })
				end

				node = node.Parent
			end

			table.insert(pairs, {
				object = instance,
				surface = index(instance),
				minimum = if minimum then minimum(instance) else 4.5,
				groups = groups,
			})
		end
	end

	local required: { number } = {}
	local violations = 0
	local function satisfies(baseline: boolean): boolean
		local cache: { [number]: Color3 } = { [0] = DarkInk.black }
		local function background(i: number): Color3
			local cached: Color3? = cache[i]
			if cached then
				return cached
			end

			local surface = surfaces[i]
			local behind = background(surface.behind)
			local color = Tint.composite(read(surface.object, baseline), behind, surface.transparency)
			cache[i] = color

			return color
		end

		for i, pair in pairs do
			local object = pair.object
			local canvas = background(pair.surface)
			local ink = Tint.composite(object.TextColor3, canvas, object.TextTransparency)

			for _, layer in pair.groups do
				local node = layer.object
				local behind = background(layer.behind)
				local color = node.GroupColor3
				ink = Color3.new(ink.R * color.R, ink.G * color.G, ink.B * color.B)
				canvas = Color3.new(canvas.R * color.R, canvas.G * color.G, canvas.B * color.B)
				ink = Tint.composite(ink, behind, node.GroupTransparency)

				canvas = Tint.composite(canvas, behind, node.GroupTransparency)
			end

			local ratio = Tint.contrast(ink, canvas)

			if baseline then
				required[i] = math.min(ratio, pair.minimum)

				if ratio + 0.00001 < pair.minimum then
					violations += 1
				end
			elseif ratio + 0.00001 < required[i] then
				return false
			end
		end

		return true
	end

	satisfies(true)
	return function(): boolean
		return satisfies(false)
	end, violations
end

return Contrast
