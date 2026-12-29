--!strict
-- Uploading an image to Roblox and asking for the permission it needs.
local Registry = require(script.Parent.Parent.Parent.editor.CommandRegistry)
local Gui = require(script.Parent.Parent.Gui)
local Import = require(script.Parent.Parent.Parent.studio.TextureImport)
local BatchEdit = require(script.Parent.Parent.Parent.studio.BatchEdit)
local TextureId = require(script.Parent.Parent.Parent.studio.TextureId)
local Flipbook = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Context = require(script.Parent.Context)

local Upload = {}

-- Remembers which emitter an upload belongs to.
function Upload.create(editor: Context.Context)
	local acknowledgeRecent = editor.acknowledgeRecent
	local contextIsCurrent = editor.contextIsCurrent
	local syncGrid = editor.syncGrid

	editor.captureUpload = function(): Import.UploadDestination?
		local context = editor.captureContext()
		local target = context.target
		if not target or not contextIsCurrent(context) then
			return nil
		end

		local originals: { TextureId.Snapshot } = {}
		local sources: { Instance } = context.members or { target }
		for _, object in ipairs(sources) do
			local source = Flipbook.source(object)
			if source then
				table.insert(originals, TextureId.snapshot(source))
			end
		end

		return function(id, patch, ownsUpload)
			local function current(): boolean
				return ownsUpload() and contextIsCurrent(context)
			end

			local appliedPatch = if syncGrid() then patch else nil

			for _, before in originals do
				local conflict = TextureId.conflict(before, appliedPatch)
				if conflict then
					return false, conflict
				end
			end

			local plans, issue = TextureId.resolvePlans(context.members or { target }, id, function(requested)
				return requested
			end, current, context.allowed, appliedPatch)
			if not plans then
				return false, issue
			end

			local count, problem = BatchEdit.apply(plans, "Upload texture", current)
			if count ~= nil then
				if acknowledgeRecent then
					acknowledgeRecent(target, id)
				end

				local emitter = Flipbook.source(target)

				-- Acknowledge the owned write before Recent or grid settings can yield.
				if emitter and editor.observedTarget == emitter and TextureId.current(emitter) == id then
					editor.observedContent = emitter.TextureContent
					editor.idNote = ""
				end

				editor.setPreviewPatch(emitter, if syncGrid() then nil else patch)
				editor.clearRecentPreview()
				editor.rememberGrid(id, emitter, patch)

				editor.editRecent(function(latest)
					return TextureId.push(latest, id)
				end)

				return true, nil
			end

			return false, problem
		end
	end
end

-- Creates the card that explains the missing permission.
function Upload.createPermissionCard(editor: Context.Context)
	-- Studio's own setting blocks local-plugin uploads; the plugin cannot
	-- change it, so this card shows the exact path, a copyable name and a retry.
	local permissionCard = Gui.frame(editor.root, {
		Name = "UploadPermissionHelp",
		Position = UDim2.new(0, 12, 1, -134),
		Size = UDim2.new(1, -24, 0, 96),
		BackgroundColor3 = Gui.tint("panel", Gui.colors.panel),
		Visible = false,
		ZIndex = 30,
	})
	editor.permissionCard = permissionCard
	Gui.corner(permissionCard, 7)
	Gui.stroke(permissionCard, Gui.tint("accent", Gui.colors.accent))

	Gui.label(permissionCard, {
		Name = "Title",
		Text = "Fix in Studio Settings",
		Position = UDim2.fromOffset(10, 6),
		Size = UDim2.new(1, -20, 0, 14),
		TextSize = 11,
		Font = Enum.Font.GothamMedium,
		ZIndex = 31,
	})

	Gui.label(permissionCard, {
		Name = "Path",
		Text = "File > Studio Settings (Alt+S) > Advanced, then turn on:",
		Position = UDim2.fromOffset(10, 22),
		Size = UDim2.new(1, -20, 0, 14),
		TextSize = 10,
		TextTruncate = Enum.TextTruncate.AtEnd,
		ZIndex = 31,
	})

	local settingName = Gui.textbox(permissionCard, {
		Name = "SettingName",
		Text = "Allow Local Plugins To Create Assets",
		TextEditable = false,
		Position = UDim2.fromOffset(10, 40),
		Size = UDim2.new(1, -20, 0, 20),
		TextSize = 10,
		Font = Enum.Font.Code,
		TextXAlignment = Enum.TextXAlignment.Center,
		ZIndex = 31,
	})
	settingName:SetAttribute("Hint", "Select and copy, then paste into the Studio Settings search")

	local retryUpload = Gui.button(permissionCard, "Turned on — Retry Upload", {
		Name = "RetryUpload",
		Position = UDim2.fromOffset(10, 66),
		Size = UDim2.new(1, -20, 0, 22),
		TextSize = 11,
		BackgroundColor3 = Gui.tint("accent", Gui.colors.accent),
		TextColor3 = Gui.colors.onAccent,
		Font = Enum.Font.GothamMedium,
		ZIndex = 31,
	})
	editor.retryUpload = retryUpload
	Gui.corner(retryUpload, 5)

	editor.action(retryUpload, editor.imports.upload)

	do
		local registry = Registry.of(retryUpload)
		if registry then
			registry:exclude(retryUpload, "Retry upload", "Helper")
		end
	end
end

return Upload
