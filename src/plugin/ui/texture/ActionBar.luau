--!strict
-- The buttons for the chosen local image: Try on, Upload, Use and Remove.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local PanelScale = require(script.Parent.Parent.PanelScale)
local Gui = require(script.Parent.Parent.Gui)
local TextService = game:GetService("TextService")
local Context = require(script.Parent.Context)

local ActionBar = {}

local function actionWidth(text: string): number
	return math.ceil(TextService:GetTextSize(text, 12, Enum.Font.GothamMedium, Vector2.new(4096, 26)).X) + 24
end

-- Creates the bar and places its buttons.
function ActionBar.create(editor: Context.Context)
	local root = editor.root

	local actionBar = Gui.frame(root, {
		Name = "DiskActions",
		Size = UDim2.new(1, -24, 0, 34),
		BackgroundColor3 = Gui.tint("noticeSurface", Gui.colors.textureNotice),
		-- Even on an extremely narrow panel nothing draws outside the bar.
		ClipsDescendants = true,
		Visible = false,
	})
	editor.actionBar = actionBar
	Gui.corner(actionBar, 7)

	Gui.frame(actionBar, {
		Name = "TemporaryAccent",
		Position = UDim2.fromOffset(1, 3),
		Size = UDim2.new(0, 2, 1, -6),
		BackgroundColor3 = Gui.tint("curve", Gui.colors.curve),
		Interactable = false,
	})

	local banner = Gui.label(actionBar, {
		Name = "TemporaryNotice",
		Text = "",
		Position = UDim2.fromOffset(8, 0),
		Size = UDim2.new(1, -16, 1, 0),
		TextSize = 10,
		TextTruncate = Enum.TextTruncate.AtEnd,
		TextColor3 = Gui.colors.noticeText,
	})
	editor.banner = banner

	local function barButton(name: string, text: string, _width: number, primary: boolean?): TextButton
		local button = Gui.button(actionBar, text, {
			Name = name,
			AnchorPoint = Vector2.new(1, 0.5),
			Size = UDim2.fromOffset(actionWidth(text), 26),
			TextSize = 12,
			BackgroundColor3 = if primary
				then Gui.tint("accent", Gui.colors.accent)
				else Gui.tint("buttonFill", Gui.colors.textureButton),
			TextColor3 = if primary then Gui.colors.onAccent else Gui.colors.text,
			Font = Enum.Font.GothamMedium,
		})
		Gui.corner(button, 5)

		return button
	end

	local tryOn = barButton("TryOnEmitter", "Try on", 58)
	editor.tryOn = tryOn
	tryOn.BackgroundTransparency = 1
	Gui.stroke(tryOn, Gui.tint("border", Gui.colors.border))

	local upload = barButton("UploadTexture", "Upload", 62, true)
	editor.upload = upload
	local use = barButton("UseOnEmitter", "Use on emitter", 100)
	editor.use = use
	local restore = barButton("RestoreTexturePreview", "Stop try-on", 78)
	editor.restore = restore
	restore.BackgroundTransparency = 1
	Gui.stroke(restore, Gui.tint("border", Gui.colors.border))

	local remove = barButton("RemoveSessionImage", "Remove", 62)
	editor.remove = remove
	remove.BackgroundTransparency = 1

	-- Left to right inside the bar; the visible ones are packed to the right.
	local barOrder = { restore, remove, tryOn, upload, use }

	local labels: { [TextButton]: Context.Label } = {
		[tryOn] = {
			full = "Try on",
			wide = actionWidth("Try on"),
			short = "Try on",
			narrow = actionWidth("Try on"),
		},
		[upload] = {
			full = "Upload",
			wide = actionWidth("Upload"),
			short = "Upload",
			narrow = actionWidth("Upload"),
		},
		[use] = {
			full = "Use on emitter",
			wide = actionWidth("Use on emitter"),
			short = "Use",
			narrow = actionWidth("Use"),
		},
		[restore] = {
			full = "Stop try-on",
			wide = actionWidth("Stop try-on"),
			short = "Stop try-on",
			narrow = actionWidth("Stop try-on"),
		},
		[remove] = {
			full = "Remove",
			wide = actionWidth("Remove"),
			short = "Remove",
			narrow = actionWidth("Remove"),
		},
	}

	-- With several images selected the button says how many will go.
	editor.setUploadCount = function(count: number)
		local text = if count > 1 then "Upload " .. count else "Upload"
		local width = actionWidth(text)
		labels[upload] = { full = text, wide = width, short = text, narrow = width }
	end

	-- Right-anchored, so a resize never needs a render. Narrow bars use short
	-- labels, then drop Remove (RMB on the gallery tile still removes).
	local function layoutBar()
		local available = math.max(0, PanelScale.logicalSize(root).X - 24 - 12)
		local wanted: { TextButton } = {}

		for _, button in barOrder do
			if button:GetAttribute("Wanted") then
				table.insert(wanted, button)
			end
		end

		local function total(compact: boolean): number
			local sum = 0

			for _, button in wanted do
				sum += (if compact then labels[button].narrow else labels[button].wide) + 4
			end

			return sum
		end

		local compact = total(false) > available
		if compact and total(true) > available then
			local index = table.find(wanted, remove)
			if index then
				table.remove(wanted, index)
			end
		end

		local right = 4

		for _, button in barOrder do
			button.Visible = table.find(wanted, button) ~= nil
		end

		for index = #wanted, 1, -1 do
			local button = wanted[index]
			local label = labels[button]
			button.Text = if compact then label.short else label.full
			button.Size = UDim2.fromOffset(if compact then label.narrow else label.wide, 26)
			button.Position = UDim2.new(1, -right, 0.5, 0)
			right += button.Size.X.Offset + 4
		end

		banner.Size = UDim2.new(1, -(right + 8), 1, 0)
	end
	editor.layoutBar = layoutBar
end

-- Connects the buttons that open and try images.
function ActionBar.connect(editor: Context.Context)
	local imports = editor.imports
	local action = editor.action
	local open = editor.open

	Registry.tag(open, "Texture.OpenFromDisk")
	action(open, imports.importFiles)
	action(editor.tryOn, imports.tryOn)

	action(editor.restore, function()
		imports.restore()
		return true
	end)

	action(editor.upload, imports.upload)
end

-- Connects Use on emitter and Remove, and adds the tooltips.
function ActionBar.connectUse(editor: Context.Context)
	local hint = editor.hint
	local imports = editor.imports
	local action = editor.action
	local use = editor.use
	local remove = editor.remove

	action(use, function()
		local entry = imports.state().current
		return entry ~= nil
			and entry.assetId ~= nil
			and editor.applyId(entry.assetId :: number, true, nil, entry.flipbook)
	end)

	action(remove, function()
		local entry = imports.state().current
		return entry ~= nil and editor.removeGalleryEntry(entry.id)
	end)

	if hint then
		hint(
			editor.open,
			"Open up to 16 PNG or JPG files totaling 64 MiB. Images over the saved gallery limit stay for this session."
		)

		hint(editor.tryOn, "Try this image on the selected emitters. You can keep editing them in any tab.")
		hint(
			editor.upload,
			"Upload the selected images to Roblox. The last one you selected goes on the emitter."
		)

		hint(remove, "Remove the selected From Disk image. Ctrl+Z restores it.")
		hint(use, "Put the uploaded image on the emitter (one Ctrl+Z).")
		hint(
			editor.diskCaption,
			"Shift+click selects several images, Ctrl+click adds or removes one. "
				.. "The saved gallery holds up to 2 MiB of encoded image data across Studio restarts."
		)
		hint(editor.restore, "Stop trying on. The emitter shows its own texture again.")
	end
end

return ActionBar
