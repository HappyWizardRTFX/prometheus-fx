--!strict
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Raster = require(script.Parent.ExampleRaster)
local MasterPalette = require(script.Parent.MasterPalette)
local Theme = require(script.Parent.ThemeRegistry)
local Icons = require(script.Parent.Icons)
local data = require(script.Parent.RingCMasterData) :: any

local Ring = {}

export type Item = {
	id: string,
	name: string,
	wire: string?,
	readonly: boolean,
	problem: string?,
	group: number?,
}

export type State = {
	quarter: number,
	inner: number,
	outer: number,
	items: { Item },
	page: number,
	pages: number,
	caption: string,
	available: { boolean },
	current: string?,
}

function Ring.style(id: string, theme: string): any
	local module = assert(script.Parent.RingCFrames:FindFirstChild(data.states[id][theme])) :: ModuleScript
	return (require(module) :: any)[id]
end

function Ring.hit(point: Vector2, quarter: number?, count: number?): (string?, number?)
	local g = data.geometry
	local x, y = point.X - g.cx, point.Y - g.cy
	local radius = math.sqrt(x * x + y * y)
	if radius <= g.centre then
		return "Center", nil
	end

	local angle = (math.deg(math.atan2(x, -y)) + 360) % 360

	if radius >= g.inner0 and radius <= g.inner1 then
		return "Inner", 1 + math.floor(((angle + 45) % 360) / 90)
	end

	if not quarter or quarter == 0 or not count or count == 0 or radius < g.fan0 or radius > g.fan1 then
		return nil, nil
	end

	local relative = (angle - (quarter - 1) * 90 + 180) % 360 - 180

	for index, slot in data.slots[tostring(count)] do
		if relative >= slot.start and relative <= slot["end"] then
			return "Outer", index
		end
	end

	return nil, nil
end

local function rotate(x: number, y: number, quarter: number): Vector2
	local dx, dy = x - data.geometry.cx, y - data.geometry.cy

	for _ = 2, quarter do
		dx, dy = -dy, dx
	end

	return Vector2.new(data.geometry.cx + dx, data.geometry.cy + dy)
end

local function short(name: string): string
	local count = utf8.len(name)
	return if count and count > 10
		then string.sub(name, 1, (utf8.offset(name, 10) :: number) - 1) .. "…"
		else name
end

function Ring.new(parent: Frame, scope: Scope.Scope, prefs: any)
	local began, g = os.clock(), data.geometry
	local root = Gui.frame(parent, {
		Name = "RingMenu",
		BackgroundTransparency = 1,
		Size = UDim2.fromOffset(g.size, 262),
		Visible = false,
		ZIndex = 76,
	})

	local scale = Instance.new("UIScale")
	scale.Parent = root
	root:SetAttribute("PFXFixedPalette", true)
	scope:own(root)

	local palette = MasterPalette.new(root, prefs)
	local canvas = Gui.button(root, "", {
		Name = "RingSurface",
		Size = UDim2.fromOffset(g.size, g.size),
		BackgroundTransparency = 1,
		AutoButtonColor = false,
		Selectable = false,
		ZIndex = 76,
	})

	local innerAtlas = Raster.new({ Ring.style("Inner", palette.styleName()) }, palette.resolve)
	scope:addCleanup(innerAtlas.close)
	local fanAtlas = Raster.new({ Ring.style("Fan1_0", palette.styleName()) }, palette.resolve, {})
	scope:addCleanup(fanAtlas.close)

	local allocated = os.clock()

	local function layer(name: string, atlas: any, z: number): ImageLabel
		local image = Instance.new("ImageLabel")
		image.Name, image.BackgroundTransparency, image.Size, image.ZIndex =
			name, 1, UDim2.fromOffset(g.size, g.size), z
		image.Interactable, image.ImageContent, image.Parent = false, Content.fromObject(atlas.image), canvas

		return image
	end

	local fanImage, image = layer("FanMaster", fanAtlas, 77), layer("InnerMaster", innerAtlas, 78)

	local function label(name: string, size: number, weight: Enum.FontWeight): TextLabel
		local result = Gui.label(root, {
			Name = name,
			Text = "",
			TextSize = size,
			BackgroundTransparency = 1,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextTruncate = Enum.TextTruncate.None,
			Interactable = false,
			ZIndex = 80,
		})
		result.FontFace = Font.new(Font.fromEnum(Enum.Font.SourceSans).Family, weight)

		return result
	end

	local center = label("Cancel", 11, Enum.FontWeight.Regular)
	center.Text, center.Position, center.Size =
		"×", UDim2.fromOffset(110, 125.6 - 11 * 0.85), UDim2.fromOffset(24, 11 * 1.25)

	local structures = {}

	for index, kind in g.structureIcons do
		local p = rotate(g.cx, g.cy - (g.inner0 + g.inner1) / 2, index)
		local holder = Gui.frame(canvas, {
			Name = "Structure" .. index,
			BackgroundTransparency = 1,
			Position = UDim2.fromOffset(p.X - 8, p.Y - 8),
			Size = UDim2.fromOffset(16, 16),
			ZIndex = 79,
			Interactable = false,
		})
		structures[index] = Icons.mount(holder, kind, Gui.colors.text, 16)
	end

	local slots = {}

	for index = 1, g.page do
		local missing = Gui.frame(canvas, {
			Name = "PresetPicture" .. index,
			Size = UDim2.fromOffset(18, 18),
			BackgroundColor3 = Gui.tint("canvas", Gui.colors.canvas),
			Interactable = false,
			ZIndex = 79,
		})

		local picture = Instance.new("ImageLabel")
		picture.Name, picture.BackgroundTransparency, picture.Size, picture.ZIndex =
			"Texture", 1, UDim2.fromScale(1, 1), 80
		picture.Interactable, picture.Visible, picture.Parent = false, false, missing

		local name = label("PresetName" .. index, 10, Enum.FontWeight.SemiBold)
		local dot = Gui.frame(canvas, {
			Name = "CurrentPreset" .. index,
			AnchorPoint = Vector2.new(0.5, 0.5),
			Size = UDim2.fromOffset(4.8, 4.8),
			BackgroundColor3 = Gui.tint("selectedStroke", Gui.colors.accent),
			Interactable = false,
			ZIndex = 80,
		})
		Gui.corner(dot, 2.4)

		slots[index] = { picture = picture, missing = missing, name = name, dot = dot }
	end

	local full = label("FullPresetName", 11, Enum.FontWeight.SemiBold)
	full.TextWrapped, full.TextTruncate = false, Enum.TextTruncate.AtEnd
	full.Position, full.Size = UDim2.fromOffset(0, 257 - 11 * 0.85), UDim2.fromOffset(g.size, 11 * 1.25)

	local dots = Gui.frame(
		root,
		{ Name = "Pages", BackgroundTransparency = 1, Size = UDim2.fromScale(1, 1), ZIndex = 80 }
	)

	local pageDots: { Frame } = {}
	local innerKey, fanKey = "Inner/" .. palette.styleName(), ""
	local current: State? = nil
	local function paint(state: State): number
		current = state
		local quarter, count = state.quarter, #state.items
		local enabled = quarter > 0 and state.available[quarter] and count > 0
		local innerId = if state.inner > 0 and state.available[state.inner] then "InnerHover" else "Inner"
		local nextInner = innerId .. "/" .. palette.styleName()
		if innerKey ~= nextInner then
			innerAtlas.paint({ Ring.style(innerId, palette.styleName()) }, palette.resolve)
			innerKey = nextInner
		end

		image.Rotation = if innerId == "InnerHover" then (state.inner - 1) * 90 else 0
		fanImage.Visible = enabled == true

		if enabled then
			local fanId = "Fan" .. count .. "_" .. state.outer
			local nextFan = fanId .. "/" .. palette.styleName()
			if fanKey ~= nextFan then
				fanAtlas.paint({ Ring.style(fanId, palette.styleName()) }, palette.resolve)
				fanKey = nextFan
			end

			fanImage.Rotation = (quarter - 1) * 90
		end

		for index, icon in structures do
			local active = state.available[index]
			local role = if not active then "muted" elseif state.inner == index then "onaccent" else "text"
			Icons.color(icon, palette.resolve(role, Gui.colors.text))

			local ink = icon:FindFirstChild("Image")
			if ink and ink:IsA("ImageLabel") then
				ink.ImageTransparency = if active then 0 else 0.55
			end
		end

		local geometry = if count > 0 then data.slots[tostring(count)] else {}

		for index, slot in slots do
			local item, source = state.items[index], geometry[index]
			slot.missing.Visible = enabled == true and item ~= nil

			-- Keep the same Classic label under the opaque centre until its fan is shown.
			local underCenter = item ~= nil and item.id == "classic" and not slot.missing.Visible
			local pictureParent: Instance = if underCenter then canvas else slot.missing
			if slot.picture.Parent ~= pictureParent then
				if underCenter then
					slot.picture.Position = UDim2.fromOffset(g.cx - 9, g.cy - 9)
					slot.picture.Size, slot.picture.ZIndex = UDim2.fromOffset(18, 18), 77
				else
					slot.picture.Position, slot.picture.Size, slot.picture.ZIndex =
						UDim2.new(), UDim2.fromScale(1, 1), 80
				end

				slot.picture.Parent = pictureParent
			end

			slot.name.Visible = slot.missing.Visible and source.showName
			slot.dot.Visible = slot.missing.Visible and item.id == state.current

			if source then
				local p = rotate(source.x, source.y, quarter)
				slot.missing.Position = UDim2.fromOffset(p.X - 9, p.Y - (if source.showName then 17 else 9))
				slot.name.Position, slot.name.Size =
					UDim2.fromOffset(p.X - 60, p.Y + 13 - 10 * 0.85), UDim2.fromOffset(120, 12.5)
				slot.name.Text = short(item.name)
				slot.name:SetAttribute("PFXPresetId", item.id)

				slot.name.TextColor3 =
					palette.resolve(if state.outer == index then "onaccent" else "text", Gui.colors.text)

				local angle = math.rad(
					source["end"] - math.min(7, (source["end"] - source.start) / 4) + (quarter - 1) * 90
				)

				slot.dot.Position =
					UDim2.fromOffset(g.cx + math.sin(angle) * 110, g.cy - math.cos(angle) * 110)

				slot.dot.BackgroundColor3 =
					palette.resolve(if state.outer == index then "onaccent" else "sel", Gui.colors.accent)
			end
		end

		full.Text, full.TextColor3 =
			state.caption,
			palette.resolve(
				if quarter > 0 and not state.available[quarter] then "muted" else "text",
				Gui.colors.text
			)

		center.TextColor3 = palette.resolve("muted", Gui.colors.muted)

		for index, dot in pageDots do
			dot.Visible = state.pages > 1 and index <= state.pages
		end

		if state.pages > 1 then
			for index = 1, state.pages do
				local dot = pageDots[index]
				if not dot then
					local created = Gui.frame(dots, {
						Name = "Page" .. index,
						AnchorPoint = Vector2.new(0.5, 0.5),
						Size = UDim2.fromOffset(5.2, 5.2),
						ZIndex = 80,
						Interactable = false,
					})
					Gui.corner(created, 2.6)
					Gui.stroke(created, Gui.colors.muted, 1)

					pageDots[index], dot = created, created
				end

				dot.Visible, dot.Position =
					true, UDim2.fromOffset(g.cx - (state.pages - 1) * 4.5 + (index - 1) * 9, 270)
				dot.BackgroundTransparency = if index == state.page then 0 else 1
				dot.BackgroundColor3 = palette.resolve("text", Gui.colors.text)
				local stroke = dot:FindFirstChildOfClass("UIStroke") :: UIStroke
				stroke.Enabled, stroke.Color = index ~= state.page, palette.resolve("muted", Gui.colors.muted)
			end
		end

		local height = if state.pages > 1 then 273 else 262
		root.Size = UDim2.fromOffset(g.size, height)
		return height
	end

	local connection = Theme.observe(root, function()
		if not scope.destroyed and current then
			innerKey, fanKey = "", ""
			paint(current)
		end
	end)
	if connection then
		scope:track(connection)
	end

	return {
		root = root,
		scale = scale,
		canvas = canvas,
		image = image,
		fanImage = fanImage,
		innerAtlas = innerAtlas,
		fanAtlas = fanAtlas,
		slots = slots,
		structures = structures,
		fullName = full,
		pageDots = pageDots,
		profile = { imageMs = (allocated - began) * 1000, controlsMs = (os.clock() - allocated) * 1000 },
		paint = paint,
		hit = Ring.hit,
	}
end

return Ring
