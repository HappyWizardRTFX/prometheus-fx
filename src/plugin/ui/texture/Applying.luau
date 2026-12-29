--!strict
-- Writes a texture to the emitter as one Undo step.
local RunService = game:GetService("RunService")
local Platform = require(script.Parent.Parent.Parent.studio.TexturePlatform)
local BatchEdit = require(script.Parent.Parent.Parent.studio.BatchEdit)
local TextureId = require(script.Parent.Parent.Parent.studio.TextureId)
local Flipbook = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Context = require(script.Parent.Context)

local Applying = {}

-- Creates applyId.
function Applying.create(editor: Context.Context)
	local flipbookOptions = editor.flipbookOptions
	local acknowledgeRecent = editor.acknowledgeRecent
	local imports = editor.imports
	local contextIsCurrent = editor.contextIsCurrent
	local syncGrid = editor.syncGrid

	local function applyId(
		id: Context.TextureRef,
		uploaded: boolean?,
		captured: Context.TargetContext?,
		flipbook: Flipbook.Patch?,
		fromRecent: boolean?
	): boolean
		local context = captured or editor.captureContext()
		local target = context.target
		if RunService:IsRunning() or not target or not contextIsCurrent(context) then
			return false
		end

		if editor.pendingLookup and editor.pendingLookup.id == id and editor.pendingLookup.current() then
			return false
		end

		editor.idRequest += 1
		editor.pendingLookup = nil
		local request = editor.idRequest
		local members, allowed = context.members, context.allowed
		local galleryGeneration, gallerySelection = imports.generation(), imports.state().selected
		local previewAtStart = editor.recentPreviewFlipbook

		local function current(): boolean
			return request == editor.idRequest and contextIsCurrent(context)
		end

		local restored = flipbook
		local function resolvePatch(imageId: Context.TextureRef): Flipbook.Patch?
			if fromRecent and flipbookOptions then
				restored = flipbookOptions.memory.read(imageId)
			end

			return if syncGrid() then restored else nil
		end

		local ok, failure, resolvedId

		if uploaded and not members then
			ok, failure = TextureId.apply(target, id, nil, current, resolvePatch(id))
			resolvedId = if ok then id else nil
		else
			local lookup = { id = id, current = current }
			editor.pendingLookup = lookup
			local timeout = task.delay(5, function()
				if editor.pendingLookup == lookup then
					local valid = current()
					editor.idRequest += 1
					editor.pendingLookup = nil

					if valid then
						editor.idNote = "Could not verify this image. Try again."
						editor.repaint()
					end
				end
			end)

			local plans, issue, resolved = TextureId.resolvePlans(
				members or { target },
				id,
				if uploaded
					then function(requested)
						return requested, nil
					end
					else Platform.resolveImage,
				current,
				allowed,
				resolvePatch
			)

			pcall(task.cancel, timeout)

			if plans and current() then
				local changed, problem = BatchEdit.apply(plans, "Set texture", current)
				ok, failure, resolvedId = changed ~= nil, problem, resolved
			else
				ok, failure = false, issue
			end
		end

		if not current() then
			if request == editor.idRequest then
				editor.pendingLookup = nil
			end

			return false
		end

		editor.pendingLookup = nil

		if ok and resolvedId then
			local appliedImageId = resolvedId

			if acknowledgeRecent then
				acknowledgeRecent(target, appliedImageId)
			end

			local emitter = Flipbook.source(target)
			if emitter and TextureId.current(emitter) == appliedImageId then
				if editor.observedTarget == emitter then
					editor.observedContent = emitter.TextureContent
				end

				editor.idNote = ""

				-- Publish before settings I/O can yield to a newer Texture action.
				editor.setPreviewPatch(emitter, if syncGrid() then nil else restored)

				if
					editor.recentPreviewFlipbook == previewAtStart
					or editor.previewRecentId == appliedImageId
				then
					editor.clearRecentPreview()
				end

				if
					imports.generation() == galleryGeneration
					and imports.state().selected == gallerySelection
				then
					imports.deselect()
				end

				editor.repaint()
			end

			if uploaded then
				editor.rememberGrid(appliedImageId, emitter, flipbook)
			end

			editor.editRecent(function(latest)
				return TextureId.push(latest, appliedImageId)
			end)
		else
			editor.idNote = failure or "The texture could not be set."
		end

		editor.rebuildRecent()
		editor.repaint()
		return ok == true
	end
	editor.applyId = applyId
end

return Applying
