--!strict
local Gui = require(script.Parent.Gui)
local Scope = require(script.Parent.Scope)
local Scale = require(script.Parent.PanelScale)
local Raster = require(script.Parent.ExampleRaster)
local Layout = require(script.Parent.ExampleLayout)
local Help = require(script.Parent.HelpContent)
local Gestures = require(script.Parent.Parent.editor.MouseGestures)
local MasterPalette = require(script.Parent.MasterPalette)
local ColorMath = require(script.Parent.Parent.editor.ColorMath)
local ErrorText = require(script.Parent.Parent.Shared.ErrorText)
local Text = game:GetService("TextService")

local Picture = {}
function Picture.new(parent: Frame, scope: Scope.Scope, card: any, prefs: any, initialItems: { Layout.Item }?)
	local source = require(
		script.Parent.ExampleFrames:FindFirstChild(card.section .. "_" .. card.id) :: ModuleScript
	) :: any

	local palette = MasterPalette.new(parent, prefs)
	local styleName = palette.styleName
	local resolvedColors: { [string]: { [Color3]: Color3 } } = {}
	local function resolve(role: string, original: Color3): Color3
		local paints = resolvedColors[role]
		if not paints then
			paints = {}
			resolvedColors[role] = paints
		end

		local value = paints[original]
		if value then
			return value
		end

		local resolved = palette.resolve(role, original)
		paints[original] = resolved
		return resolved
	end

	local frames, indices, labels, dividers = {}, {}, {}, {}
	for _, item in card.frames do
		if item.kind == "frame" then
			table.insert(frames, item)
			indices[item.id] = #frames
		end
	end

	local function styles()
		local current = {}

		for i, frame in frames do
			local record = source[frame.id]
			local stylesByButton = record.styles

			local gesture = if record.section == "Mouse" and Gestures.byId[record.id]
				then Gestures.parse(Gestures.value(record.id, prefs.mouse))
				else nil

			local base = Gestures.parse(record.factory)
			local family = stylesByButton.Text
				or (gesture and stylesByButton[gesture.button])
				or (base and stylesByButton[base.button])
			current[i] = assert(family, "Example button master missing")[styleName()]
		end

		return current
	end

	local painted: { [number]: boolean }? = nil

	if initialItems then
		local initial: { [number]: boolean } = {}

		for _, item in initialItems do
			if item.id then
				initial[indices[item.id]] = true
			end
		end

		painted = initial
	end

	local atlas = Raster.new(styles(), resolve, painted)
	scope:addCleanup(atlas.close)
	local content = Content.fromObject(atlas.image)

	for i, item in frames do
		local root = Gui.frame(parent, {
			Name = "Frame" .. i,
			BackgroundTransparency = 1,
			Size = UDim2.fromOffset(200, 150),
			ZIndex = 113,
		})
		root:SetAttribute("PFXExampleFrameId", item.id)

		local transform = Instance.new("UIScale")
		transform.Parent = root
		local image = Instance.new("ImageLabel")
		image.Name, image.BackgroundTransparency, image.Size, image.ZIndex =
			"Master", 1, UDim2.fromOffset(200, 120), 114
		image.ImageContent = content
		image.ImageRectOffset, image.ImageRectSize = atlas.offset(i), Vector2.new(400, 240)
		image.Parent = root

		local caption = Gui.label(root, {
			Name = "Caption",
			Text = item.caption,
			TextWrapped = true,
			TextTruncate = Enum.TextTruncate.None,
			Position = UDim2.fromOffset(0, 124),
			Size = UDim2.fromOffset(200, 20),
			TextSize = 10,
			TextXAlignment = Enum.TextXAlignment.Center,
			TextYAlignment = Enum.TextYAlignment.Top,
			ZIndex = 114,
		})
		labels[i] = { root = root, image = image, scale = transform, caption = caption }
	end

	local dynamicLabels: { { TextLabel } } = {}

	local function sourceColor(fill: string): Color3
		local role = fill:match("var%(%-%-([%w%-]+)%)")
		if role then
			local base = require(script.Parent.ExampleTextPalette)[styleName()][role]

			return resolve(role, ColorMath.fromSavedHex(base))
		end

		return ColorMath.fromSavedHex(fill)
	end

	local chips: { [TextLabel]: any } = {}
	local function paintChip(label: TextLabel, item: any, root: Frame, visible: boolean)
		local data = item.chip
		if not data then
			return
		end

		local view = chips[label]
		if visible and not view then
			local frame = Gui.frame(root, { Name = "BindingChip", BackgroundTransparency = 0, ZIndex = 115 })
			frame:SetAttribute("PFXFixedPalette", true)

			local radius =
				assert(tonumber(data.attributes.rx), "ExamplePictureView: tonumber(data.attributes.rx)")
			Gui.corner(frame, radius)

			local stroke = Gui.stroke(frame, Gui.colors.border, tonumber(data.attributes["stroke-width"]))
			stroke.BorderStrokePosition = Enum.BorderStrokePosition.Center
			view = { root = frame, stroke = stroke }

			if data.kind == "hold_at" or data.kind == "hold10" then
				view.plate = Gui.frame(root, {
					Name = "HoldPlate",
					BackgroundTransparency = 1 - assert(
						tonumber(data.plate.opacity),
						"ExamplePictureView: tonumber(data.plate.opacity)"
					),
					ZIndex = 114,
				})
				view.plate:SetAttribute("PFXFixedPalette", true)

				local plateRadius =
					assert(tonumber(data.plate.rx), "ExamplePictureView: tonumber(data.plate.rx)")
				Gui.corner(view.plate, plateRadius)

				view.hold = Gui.label(root, {
					Name = "Hold",
					Text = "hold",
					Font = Enum.Font.SourceSansBold,
					TextSize = 10,
					TextXAlignment = Enum.TextXAlignment.Right,
					ZIndex = 116,
				})
				view.hold:SetAttribute("PFXFixedPalette", true)
			end

			chips[label] = view
		end

		if not view then
			return
		end

		view.root.Visible = visible
		if view.plate then
			view.plate.Visible = visible
			view.hold.Visible = visible
		end

		if not visible then
			return
		end

		local count = utf8.len(label.Text) or #label.Text
		local hold10 = data.kind == "hold10"
		local width = if data.kind == "kb10" or hold10
			then math.round((8 + count * 5.2) * 10) / 10
			elseif data.kind == "kb" then 8 + count * 5
			else 6 + count * 5.4

		local x = if data.kind == "kb" or data.kind == "kb10"
			then math.min(data.preferred, 192 - width)
			else math.max(if hold10 then 32 else 26, data.pointer - width - 6)

		local y, height = tonumber(data.attributes.y) :: number, tonumber(data.attributes.height) :: number
		view.root.Position, view.root.Size = UDim2.fromOffset(x, y), UDim2.fromOffset(width, height)
		view.root.BackgroundColor3 = sourceColor(data.attributes.fill)
		view.stroke.Color = sourceColor(data.attributes.stroke)
		label.ZIndex, label.AnchorPoint = 116, Vector2.new(0.5, 0)
		label.Position, label.Size = UDim2.fromOffset(x + width / 2, y), UDim2.fromOffset(width, height)

		if view.plate then
			if hold10 then
				view.plate.Position, view.plate.Size =
					UDim2.fromOffset(x - 28, y - 2), UDim2.fromOffset(width + 30, 19)
				view.hold.Position, view.hold.Size = UDim2.fromOffset(x - 28, y + 1), UDim2.fromOffset(25, 13)
			else
				view.plate.Position, view.plate.Size =
					UDim2.fromOffset(x - 22, y - 1.5), UDim2.fromOffset(width + 24, 15)

				view.hold.Position, view.hold.Size =
					UDim2.fromOffset(x - 22, y - 0.2), UDim2.fromOffset(20, 12)
			end

			view.plate.BackgroundColor3 = sourceColor(data.plate.fill)
			view.hold.TextColor3 = sourceColor(data.hold.fill)
		end
	end

	local function bindingKey(): string
		local parts = { styleName() }

		if card.section == "Curve" and card.id == "LifeStrip" then
			table.insert(parts, tostring(prefs.lightBrightness))
		end

		for _, frame in frames do
			local binding = source[frame.id]
			if binding then
				table.insert(
					parts,
					Help.bindingKey(binding.section, binding.id, prefs.mouse, prefs.shortcuts)
				)
			end
		end

		table.insert(parts, Help.bindingKey(card.section, card.id, prefs.mouse, prefs.shortcuts))
		return table.concat(parts, "|")
	end

	local function updateLabels(selected: { [number]: boolean }?)
		for i, frame in frames do
			if selected and not selected[i] then
				continue
			end

			local record, view = source[frame.id], labels[i]
			local binding = record
			view.caption.Text = Help.caption(
				if binding then binding.section else card.section,
				if binding then binding.id else card.id,
				frame.caption,
				prefs.mouse,
				prefs.shortcuts
			)

			local visible = true

			if binding then
				local pool = dynamicLabels[i] or {}
				dynamicLabels[i] = pool

				for j, item in binding.texts do
					local label = pool[j]
					if visible and not label then
						local width = if item.anchor == "middle"
							then math.max(1, 2 * math.min(item.x - 4, 196 - item.x))
							elseif item.anchor == "end" then math.max(1, item.x - 4)
							else math.max(1, 196 - item.x)

						label = Gui.label(view.root, {
							Name = "MasterText" .. j,
							BackgroundTransparency = 1,
							ZIndex = 115,
							AnchorPoint = Vector2.new(
								if item.anchor == "middle" then 0.5 elseif item.anchor == "end" then 1 else 0,
								if item.center then 0.5 else 0
							),
							Position = UDim2.fromOffset(
								item.x,
								if item.center
									then math.round(item.y - item.size * 0.35)
									else item.y - item.size * 0.85
							),
							Size = UDim2.fromOffset(
								width,
								if item.center
									then math.ceil(1.3 * item.size)
									else math.max(12, item.size * 1.25)
							),
							TextYAlignment = Enum.TextYAlignment.Center,
							TextSize = if item.center then math.floor(item.size) else math.max(10, item.size),
							TextTruncate = Enum.TextTruncate.None,
							TextXAlignment = if item.anchor == "middle"
								then Enum.TextXAlignment.Center
								elseif item.anchor == "end" then Enum.TextXAlignment.Right
								else Enum.TextXAlignment.Left,
						})

						label:SetAttribute("PFXExampleBindingText", item.chip ~= nil)
						label:SetAttribute("PFXMasterText", true)
						label:SetAttribute("PFXMasterTextSize", item.size)
						label:SetAttribute("PFXFixedPalette", true)

						label.FontFace = Font.new(
							Font.fromEnum(if item.mono then Enum.Font.RobotoMono else Enum.Font.SourceSans).Family,
							if item.weight >= 700
								then Enum.FontWeight.Bold
								elseif item.weight >= 600 then Enum.FontWeight.SemiBold
								else Enum.FontWeight.Regular
						)
						pool[j] = label
					end

					if label then
						label.Visible = visible
						label.Text = Help.caption(
							binding.section,
							binding.id,
							item.value,
							prefs.mouse,
							prefs.shortcuts
						)
						label.TextColor3 = sourceColor(item.fill)
						local drawLabel = visible and label.Text ~= ""
						label.Visible = drawLabel

						paintChip(label, item, view.root, drawLabel)
					end
				end
			end
		end
	end

	updateLabels(painted)
	local lastKey = bindingKey()
	local function refresh(force: boolean?)
		local key = bindingKey()
		if force or key ~= lastKey then
			table.clear(resolvedColors)
			atlas.paint(styles(), resolve, painted)
			updateLabels(painted)
			lastKey = key
		end
	end

	local failedMask = 0
	local function layout(items: { Layout.Item }, width: number)
		refresh()

		if painted then
			local missing: { [number]: boolean } = {}
			local mask = 0

			for _, item in items do
				local index = if item.id then indices[item.id] else nil
				if index and not painted[index] then
					missing[index] = true
					mask = bit32.bor(mask, bit32.lshift(1, index - 1))
				end
			end

			if mask ~= 0 and mask ~= failedMask then
				local ok, reason = pcall(function()
					atlas.paint(styles(), resolve, missing)
					updateLabels(missing)
				end)
				if ok then
					for index in missing do
						painted[index] = true
					end

					failedMask = 0
				else
					failedMask = mask
					warn("[PFX] Example picture unavailable. " .. ErrorText.clean(reason))
				end
			elseif mask == 0 then
				failedMask = 0
			end

			if failedMask ~= 0 then
				items = {}
			end
		end

		local resolved = {}

		for _, item in items do
			table.insert(
				resolved,
				if item.kind == "row"
					then item
					else { kind = "frame", id = item.id, caption = labels[indices[item.id]].caption.Text }
			)
		end

		local factor = Scale.scaleOf(parent)
		local arrangement = Layout.calculate(resolved, width, function(caption, scale)
			local physical = factor * scale

			return math.ceil(
				Text:GetTextSize(
					caption,
					math.ceil(10 * physical),
					Enum.Font.Gotham,
					Vector2.new(200 * physical, 10000)
				).Y / physical
			) + 1
		end)

		for _, view in labels do
			view.root.Visible = false
		end

		for _, slot in arrangement.slots do
			local view = labels[indices[slot.id]]
			view.root.Visible, view.scale.Scale = true, slot.scale
			view.root.Position = UDim2.fromOffset(slot.x, slot.y)
			view.root.Size = UDim2.fromOffset(200, 124 + slot.captionHeight)
			view.caption.Size = UDim2.fromOffset(200, slot.captionHeight)
		end

		for i, y in arrangement.dividers do
			if not dividers[i] then
				dividers[i] = Gui.frame(parent, {
					Name = "RowDivider" .. i,
					BackgroundColor3 = Gui.tint("divider", Gui.colors.border),
					BorderSizePixel = 0,
					ZIndex = 114,
				})
			end

			dividers[i].Visible, dividers[i].Position, dividers[i].Size =
				true, UDim2.fromOffset(0, y), UDim2.fromOffset(width, 1)
		end

		for i = #arrangement.dividers + 1, #dividers do
			dividers[i].Visible = false
		end

		parent.Size = UDim2.fromOffset(width, arrangement.height)
		return arrangement
	end

	return {
		layout = layout,
		frames = labels,
		atlas = atlas,

		repaint = function()
			refresh(true)
		end,
	}
end

return Picture
