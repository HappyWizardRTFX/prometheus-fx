--!strict
-- Cards of the images opened from this computer.
local Gui = require(script.Parent.Parent.Gui)
local Scope = require(script.Parent.Parent.Scope)
local Import = require(script.Parent.Parent.Parent.studio.TextureImport)
local Context = require(script.Parent.Context)

local ImageGallery = {}

type Outline = "Plain" | "Selected" | "Last"

-- Creates the gallery and the function that fills it.
function ImageGallery.create(editor: Context.Context)
	local root = editor.root
	local imports = editor.imports

	local open = Gui.button(root, "+  Open", {
		Name = "OpenFromDisk",
		Size = UDim2.fromOffset(60, 58),
		TextSize = 10,
		BackgroundTransparency = 1,
		TextColor3 = Gui.colors.muted,
	})
	editor.open = open
	Gui.corner(open, 7)

	require(script.Parent.Parent.ButtonFeedback)
		.attach(open)
		.diskHover(Gui.stroke(open, Gui.colors.textureStroke))
	local gallery = Instance.new("ScrollingFrame")
	editor.gallery = gallery
	gallery.Name, gallery.BackgroundTransparency, gallery.BorderSizePixel = "SessionGallery", 1, 0
	gallery.Position, gallery.Size = UDim2.new(0, 78, 1, -134), UDim2.new(1, -90, 0, 67)
	gallery.ScrollBarThickness, gallery.ScrollingDirection = 3, Enum.ScrollingDirection.X
	gallery.Parent = root

	editor.galleryScope = Scope.new()
	local gallerySignature = ""
	local galleryOutlines: { [string]: UIStroke } = {}
	local outlined: { [string]: Outline } = {}

	local function paintOutline(entry: Import.Entry, look: Outline)
		local outline = galleryOutlines[entry.id]
		if not outline or outlined[entry.id] == look then
			return
		end

		outlined[entry.id] = look
		local selected = look ~= "Plain"

		-- The last selected image is the one on the page and on the emitter.
		outline.Thickness = if look == "Last" then 2 elseif selected then 1.5 else 1
		outline.Transparency = if look == "Selected" then 0.3 else 0
		Gui.paint(
			outline,
			"Color",
			if not selected
				then Gui.tint("border", Gui.colors.border)
				elseif entry.assetId then Gui.tint("accent", Gui.colors.accent, nil, true)
				else Gui.colors.curve
		)
	end

	local function paintSelection(state: any)
		local selected: { [string]: boolean } = {}

		for _, entry in state.selection do
			selected[entry.id] = true
		end

		for _, entry in state.entries do
			paintOutline(
				entry,
				if entry.id == state.selected
					then "Last"
					elseif selected[entry.id] then "Selected"
					else "Plain"
			)
		end
	end

	-- Shift selects a row of cards, Ctrl adds or takes out one. The keys are read when the
	-- button goes down, like every other gesture.
	local function connectCard(button: TextButton, id: string)
		local mode: Import.SelectMode = "Only"

		editor.action(
			button,
			function()
				return imports.select(id, mode)
			end,
			function()
				return editor.removeGalleryEntry(id)
			end,
			editor.galleryScope,
			function(event)
				local gesture = editor.input:snapshot(event, nil, button)
				mode = if gesture.shift then "Range" elseif gesture.ctrl then "Toggle" else "Only"
			end
		)
	end

	-- Selecting an image moves only the outline. The cards, their pictures and
	-- their connections are rebuilt when the list itself changes.
	local function rebuildGallery()
		local state = imports.state()
		local parts: { string } = {}

		for _, entry in state.entries do
			table.insert(parts, entry.id .. "=" .. tostring(entry.assetId))
		end

		local signature = table.concat(parts, ":")
		if signature == gallerySignature then
			paintSelection(state)
			return
		end

		gallerySignature = signature
		table.clear(galleryOutlines)
		table.clear(outlined)
		editor.galleryScope:destroy()
		editor.galleryScope = Scope.new()

		for _, child in gallery:GetChildren() do
			if child:IsA("TextButton") then
				editor.actions[child] = nil
			end

			child:Destroy()
		end

		for index, entry in state.entries do
			local button = Gui.button(gallery, "", {
				Name = "Image_" .. entry.id,
				Position = UDim2.fromOffset(3 + (index - 1) * 66, 3),
				Size = UDim2.fromOffset(60, 58),
				BackgroundColor3 = Gui.tint("canvas", Gui.colors.canvas),
			})

			local thumbnail = Instance.new("ImageLabel")
			thumbnail.BackgroundTransparency, thumbnail.ImageContent, thumbnail.ScaleType =
				1, Import.content(entry), Enum.ScaleType.Fit

			thumbnail.Position, thumbnail.Size, thumbnail.Parent =
				UDim2.fromOffset(2, 2), UDim2.new(1, -4, 1, -18), button

			Gui.label(button, {
				Text = entry.name,
				Position = UDim2.new(0, 2, 1, -16),
				Size = UDim2.new(1, -4, 0, 14),
				TextSize = 10,
				TextTruncate = Enum.TextTruncate.AtEnd,
			})

			Gui.corner(button, 7)
			galleryOutlines[entry.id] = Gui.stroke(button, Gui.tint("border", Gui.colors.border))

			if entry.assetId then
				local tag = Gui.label(button, {
					Name = "Uploaded",
					Text = "ID",
					AnchorPoint = Vector2.new(1, 0),
					Position = UDim2.new(1, -3, 0, 3),
					Size = UDim2.fromOffset(18, 12),
					TextSize = 10,
					Font = Enum.Font.GothamBold,
					TextColor3 = Gui.colors.textureOk,
					BackgroundColor3 = Gui.tint("selection", Gui.colors.textureSelection),
					BackgroundTransparency = 0,
					TextXAlignment = Enum.TextXAlignment.Center,
				})

				Gui.corner(tag, 6)
			end

			connectCard(button, entry.id)
		end

		paintSelection(state)
		gallery.CanvasSize = UDim2.fromOffset(#state.entries * 66, 0)
	end
	editor.rebuildGallery = rebuildGallery
end

return ImageGallery
