--!strict
-- Images opened from this computer.
local Gui = require(script.Parent.Parent.Gui)
local Scope = require(script.Parent.Parent.Scope)
local Import = require(script.Parent.Parent.Parent.studio.TextureImport)
local Action = require(script.Parent.Parent.ActionLease)
local Context = require(script.Parent.Context)

local LocalFiles = {}

-- Connects the page to the images from this computer.
function LocalFiles.create(editor: Context.Context)
	local flipbookOptions = editor.flipbookOptions
	local root = editor.root

	editor.repaint = function() end
	editor.observedTarget = nil
	editor.observedContent = nil
	editor.captureUpload = nil
	local imports = Import.new(
		function()
			editor.repaint()
		end,
		editor.ports,
		nil,
		editor.groupTargets,
		function()
			return if editor.captureUpload then editor.captureUpload() else nil
		end,
		editor.galleryStorage
	)
	editor.imports = imports

	local function removeGalleryEntry(id: string): boolean
		if imports.state().busy then
			return false
		end

		local record = flipbookOptions and flipbookOptions.record
		local entry = imports.findEntry(id)
		if not entry or not imports.remove(id, record ~= nil) then
			return false
		end

		if record then
			record("Remove From Disk image", function()
				return imports.restoreEntry(id)
			end, function()
				return imports.remove(id, true)
			end, function(redo)
				return imports.canReplayRemoval(entry, redo)
			end)
		end

		return true
	end
	editor.removeGalleryEntry = removeGalleryEntry

	editor.contextTarget = nil
	local owner = { closed = false, message = "", emit = function() end }
	editor.owner = owner
	local actions: { [TextButton]: any } = {}
	editor.actions = actions
	local function action(
		button: TextButton,
		run: () -> boolean?,
		right: (() -> boolean?)?,
		ownerScope: Scope.Scope?,
		pressed: ((InputObject) -> ())?
	)
		actions[button] = Action.bind(
			button,
			ownerScope or editor.scope,
			editor.input,
			function()
				return { owner = owner, epoch = imports.generation(), revision = imports.generation() }
			end,
			imports.generation,
			function()
				return root.Visible
			end,
			run,
			right,
			if pressed
				then function(event)
					pressed(event)
					return true
				end
				else nil,
			if right then "galleryRemove" else nil
		)
	end
	editor.action = action

	-- Everything about files from disk lives in one strip and one bar.
	local diskCaption = Gui.button(root, "FROM DISK", {
		Name = "DiskCaption",
		Size = UDim2.fromOffset(110, 20),
		BackgroundTransparency = 1,
		TextSize = 10,
		TextColor3 = Gui.colors.muted,
		TextXAlignment = Enum.TextXAlignment.Left,
		AutoButtonColor = false,
	})
	editor.diskCaption = diskCaption

	Gui.label(diskCaption, {
		Name = "Caption",
		Text = diskCaption.Text,
		TextSize = 12,
		Font = diskCaption.Font,
		Position = UDim2.fromOffset(0, 2),
		Size = UDim2.new(1, 0, 0, 16),
		TextColor3 = diskCaption.TextColor3,
		TextXAlignment = Enum.TextXAlignment.Left,
	})

	diskCaption.Text = ""
	diskCaption:SetAttribute("HintOnly", true)
end

return LocalFiles
