--!strict
-- Writes flipbook settings to the emitter as one Undo step.
local BatchEdit = require(script.Parent.Parent.Parent.studio.BatchEdit)
local TextureId = require(script.Parent.Parent.Parent.studio.TextureId)
local Flipbook = require(script.Parent.Parent.Parent.studio.FlipbookProperties)
local Context = require(script.Parent.Context)

local FlipbookEditing = {}

-- Creates the functions that write flipbook settings.
function FlipbookEditing.create(editor: Context.Context)
	local scope = editor.scope
	local flipbookOptions = editor.flipbookOptions
	local container = editor.container
	local imports = editor.imports
	local previewPatch = editor.previewPatch
	local setPreviewPatch = editor.setPreviewPatch
	local rememberGrid = editor.rememberGrid

	local function authorFlipbook(
		context: Context.TargetContext,
		patch: Flipbook.Patch?,
		current: () -> boolean,
		imageId: Context.TextureRef?,
		label: string?
	): (boolean, string?)
		local plans: { BatchEdit.Plan } = {}
		local sources: { Instance } = context.members or (if context.target then { context.target } else {})
		if #sources == 0 or not current() then
			return false, "Select an emitter first."
		end

		local allowed = context.allowed

		for _, member in ipairs(sources) do
			local plan, issue = TextureId.prepare(member, imageId, patch)
			if not plan then
				return false, issue
			end

			if allowed then
				local guard = plan.guard
				plan.guard = function()
					return guard() and allowed(member)
				end
			end

			table.insert(plans, plan)
		end

		local count, issue = BatchEdit.apply(
			plans,
			label or (if patch and patch.speed ~= nil then "Flipbook speed" else "Flipbook layout"),
			current
		)

		return count ~= nil, issue
	end
	editor.authorFlipbook = authorFlipbook

	local function editFlipbook(patch: Flipbook.Patch, explicit: Context.QuickTarget?): boolean
		local ok, issue = false, nil :: string?
		local entry = if explicit then nil else imports.state().current
		local record = flipbookOptions and flipbookOptions.record
		local actionName = if patch.speed ~= nil then "Flipbook speed" else "Flipbook layout"

		if entry then
			local before = entry.flipbook
			ok, issue = imports.editFlipbook(patch)
			local after = entry.flipbook
			if ok and record and after ~= before then
				record(actionName, function()
					return imports.replaceFlipbook(entry, after, before)
				end, function()
					return imports.replaceFlipbook(entry, before, after)
				end, function(redo)
					return not scope.destroyed
						and imports.canReplayFlipbook(entry, if redo then before else after)
				end)
			end
		elseif not explicit and editor.previewRecentId ~= nil then
			local previewed = editor.previewRecentId
			local emitter = Flipbook.source(editor.contextTarget)
			local before = editor.recentPreviewFlipbook
			local merged = table.clone(before or {} :: Flipbook.Patch)

			for key, value in patch do
				(merged :: any)[key] = value
			end

			local state, problem = Flipbook.read(emitter, merged)
			if state and state.FlipbookLayout == Enum.ParticleFlipbookLayout.None then
				merged.speed = nil
			end

			ok, issue = problem == nil, problem
			if ok then
				editor.recentPreviewFlipbook = merged

				if record then
					local function current(): boolean
						return not scope.destroyed and editor.previewRecentId == previewed
					end

					local function replay(from: Flipbook.Patch?, to: Flipbook.Patch?): boolean
						if not current() or editor.recentPreviewFlipbook ~= from then
							return false
						end

						editor.recentPreviewFlipbook = to

						if container.Visible then
							editor.repaint()
						end

						return true
					end

					record(actionName, function()
						return replay(merged, before)
					end, function()
						return replay(before, merged)
					end, current)
				end
			end
		else
			local context: Context.TargetContext = if explicit
				then { target = explicit.target, members = explicit.members, allowed = explicit.allowed }
				else editor.captureContext()

			local function ownsTarget(): boolean
				return if explicit then explicit.current() else editor.contextIsCurrent(context)
			end

			local emitter = Flipbook.source(context.target)
			local before = previewPatch(emitter)
			local merged = table.clone(before or {} :: Flipbook.Patch)

			for key, value in patch do
				(merged :: any)[key] = value
			end

			if editor.syncGrid() then
				ok, issue = authorFlipbook(context, merged, ownsTarget)
				if ok then
					if before then
						setPreviewPatch(emitter, nil)
					end

					rememberGrid(TextureId.current(emitter), emitter, merged)
				end
			elseif emitter and ownsTarget() then
				local _, problem = Flipbook.read(emitter, merged)
				ok, issue = problem == nil, problem
				if ok then
					setPreviewPatch(emitter, merged)

					if record then
						local texture = emitter.TextureContent
						local function current()
							return ownsTarget() and emitter.TextureContent == texture
						end

						local function replay(from: Flipbook.Patch?, to: Flipbook.Patch?): boolean
							if not current() or previewPatch(emitter) ~= from then
								return false
							end

							setPreviewPatch(emitter, to)

							if container.Visible and editor.contextTarget == emitter then
								editor.repaint()
							end

							return true
						end

						record(actionName, function()
							return replay(merged, before)
						end, function()
							return replay(before, merged)
						end, current)
					end

					if patch.layout then
						rememberGrid(TextureId.current(emitter), emitter, merged)
					end
				end
			end
		end

		editor.idNote = if ok then "" else issue or "The flipbook could not be changed."

		if not explicit or (container.Visible and editor.contextTarget == explicit.target) then
			editor.repaint()
		end

		return ok
	end
	editor.editFlipbook = editFlipbook
end

return FlipbookEditing
